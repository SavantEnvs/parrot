#!/usr/bin/env bash
#
# mayhem/build.sh — build Parrot twice and the fuzz harnesses.
#
#  1. mayhem/build-test/: a copy of the tracked tree built with Parrot's NORMAL flags; its ./parrot
#     runs the functional suite in mayhem/test.sh.
#  2. The tree itself (/mayhem), configured with $SANITIZER_FLAGS + SanCov + DWARF 3 and a static
#     libparrot.a. The build runs the freshly built miniparrot/parrot many times to compile PIR, so
#     these binaries must survive the sanitizers too (see RELAX below).
#  3. One libFuzzer binary (+ -standalone reproducer) per mode of mayhem/harnesses/fuzz_parrot.c,
#     linked against the sanitized blib/lib/libparrot.a.
#
# Idempotent: Configure runs only when its Makefile is missing; `make` is incremental.
set -euo pipefail

[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH

: "${SANITIZER_FLAGS=-fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer}"
: "${DEBUG_FLAGS:=-g -gdwarf-3}"
: "${CC:=clang}" ; : "${CXX:=clang++}" ; : "${LIB_FUZZING_ENGINE:=-fsanitize=fuzzer}"
: "${MAYHEM_JOBS:=$(nproc)}"
: "${COVERAGE_FLAGS=}"
: "${SRC:=/mayhem}"
export SANITIZER_FLAGS DEBUG_FLAGS CC CXX LIB_FUZZING_ENGINE MAYHEM_JOBS COVERAGE_FLAGS

cd "$SRC"
OUT="$SRC/mayhem/out"
TEST_TREE="$SRC/mayhem/build-test"
mkdir -p "$OUT" "$TEST_TREE"

# Optional libraries Parrot can use are left out: the harnesses target the VM, IMCC, the packfile
# reader and the string code, none of which need them.
CONF_COMMON=(--without-icu --without-gmp --without-opengl --without-libffi --without-pcre
             --without-zlib --without-readline --without-threads --without-gettext)

# Parrot's Makefile has occasional races under -j (generated PIR/PBC files consumed before they are
# complete); a failed parallel make is finished by a serial one, which is a no-op for what is done.
# Rules like `$(NQP_RX) --target=pir x.pm > $@` leave an EMPTY target behind when the generator fails
# in the race, and make then treats it as up to date (seen in CI: an empty YAML/Tiny.pir fails
# `parrot -o Tiny.pbc`), so the fallback first deletes empty untracked build outputs.
pmake() {
  make -j"$MAYHEM_JOBS" && return 0
  echo "build.sh: parallel make failed; removing empty generated files, finishing serially" >&2
  # (newer than the Makefile = written by this build, not a tracked source file)
  find . -path ./.git -prune -o -path ./mayhem -prune -o -type f -empty -newer Makefile \
    \( -name '*.pir' -o -name '*.pbc' -o -name '*.pasm' -o -name '*.c' -o -name '*.h' \) \
    -print -exec rm -f {} + >&2
  make
}

# ---- 1) functional-test build (normal flags) -------------------------------------------------------
# Copy the TRACKED files only (so in-tree build products never leak in); tar keeps mtimes, so a
# re-run only rebuilds what changed in the source.
git -c safe.directory='*' -C "$SRC" ls-files -z \
  | grep -zv '^mayhem/' \
  | tar --null -T - -cf - \
  | tar -xf - -C "$TEST_TREE"
(
  cd "$TEST_TREE"
  if [ ! -f Makefile ]; then
    perl Configure.pl --cc="$CC" --link="$CC" --ld="$CC" \
      --ccflags="$COVERAGE_FLAGS" --linkflags="$COVERAGE_FLAGS" --ldflags="$COVERAGE_FLAGS" \
      "${CONF_COMMON[@]}"
  fi
  pmake
)

# ---- 2) sanitized, coverage-instrumented in-tree build -------------------------------------------
# LeakSanitizer is turned off at build time for every binary (mayhem/lsan_off.cc): parrot frees
# little at exit, and leaks are not the bug class fuzzed here.
"$CXX" $SANITIZER_FLAGS $DEBUG_FLAGS -c "$SRC/mayhem/lsan_off.cc" -o "$OUT/lsan_off.o"

# UBSan checks relaxed (ASan and the rest of UBSan stay on and halting) because they fire on every
# interpreter start-up, so no Parrot binary could even finish the build with them:
#   pointer-overflow           src/call/context.c:460 (register-frame pointer arithmetic)
#   returns-nonnull-attribute  src/namespace.c:524 (PARROT_CANNOT_RETURN_NULL function returning NULL)
#   nonnull-attribute          same ARGIN()/nonnull annotations, passed NULL throughout
#   function                   NCI/vtable calls through function pointers of a different type
RELAX=""
COV=""
if [ -n "$SANITIZER_FLAGS" ]; then
  RELAX="-fno-sanitize=pointer-overflow,returns-nonnull-attribute,nonnull-attribute,function"
  COV="-fsanitize=fuzzer-no-link"
fi
SAN="$SANITIZER_FLAGS $RELAX"

if [ ! -f Makefile ]; then
  perl Configure.pl --cc="$CC" --link="$CC" --ld="$CC" \
    --ccflags="$SAN $COV" \
    --debugging="$DEBUG_FLAGS" \
    --linkflags="$SAN $OUT/lsan_off.o" \
    --ldflags="$SAN" \
    --disable-shared \
    "${CONF_COMMON[@]}"
fi
pmake

# ---- 3) harnesses -------------------------------------------------------------------------------
LIBS=(src/parrot_config.o "$OUT/lsan_off.o" blib/lib/libparrot.a -ldl -lm -lpthread -lcrypt -lrt)
# -rdynamic: dynamic extensions (runtime/parrot/dynext/*.so, loaded by `loadlib`) resolve libparrot
# symbols from the executable, as they do from ./parrot.
HFLAGS=($SAN $DEBUG_FLAGS -rdynamic -Iinclude)

for d in string pge json; do
  ./parrot -o "$OUT/${d}_driver.pbc" "mayhem/harnesses/${d}_driver.pir"
done

for mode in PIR PASM PBC PBC_DIS THAW STRING PGE JSON; do
  lc="$(echo "$mode" | tr 'A-Z' 'a-z')"
  name="fuzz_$lc"
  defs=(-DFUZZ_MODE_$mode "-DDRIVER_PBC=\"$OUT/${lc}_driver.pbc\"")
  # shellcheck disable=SC2086
  "$CC" "${HFLAGS[@]}" $LIB_FUZZING_ENGINE "${defs[@]}" mayhem/harnesses/fuzz_parrot.c \
    "${LIBS[@]}" -o "$SRC/$name"
  "$CC" "${HFLAGS[@]}" "${defs[@]}" "$STANDALONE_FUZZ_MAIN" mayhem/harnesses/fuzz_parrot.c \
    "${LIBS[@]}" -o "$SRC/$name-standalone"
done

ls -la "$SRC"/fuzz_* "$SRC/pbc_dump" "$SRC/pbc_merge" "$TEST_TREE/parrot"
