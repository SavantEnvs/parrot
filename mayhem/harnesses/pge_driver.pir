# Fixed PIR driver for the fuzz_pge target (mayhem/harnesses/fuzz_parrot.c, FUZZ_MODE_PGE).
# argv[1] names the fuzz input file (read as UTF-8).  Byte 0 picks the PGE compiler
# (Perl6Regex, P5Regex, Glob); the text up to the first newline is the pattern, the rest
# is the subject.  The pattern is compiled (PGE parses it and generates PIR that IMCC
# compiles), then matched against the subject and the match stringified.
.sub main :main
    .param pmc argv
    .local string path, text, pattern, subject, cname
    .local int n, sel, nl
    load_bytecode 'PGE.pbc'
    load_bytecode 'PGE/Glob.pbc'
    path = argv[1]
    $P0 = new ['FileHandle']
    $P0.'open'(path, 'r')
    $P0.'encoding'('utf8')
    text = $P0.'readall'()
    $P0.'close'()
    n = length text
    if n < 1 goto done
    $S0 = substr text, 0, 1
    sel = ord $S0
    text = substr text, 1
    $P1 = split ' ', 'PGE::Perl6Regex PGE::P5Regex PGE::Glob'
    sel = sel % 3
    cname = $P1[sel]
    nl = index text, "\n"
    if nl >= 0 goto have_nl
    pattern = text
    subject = ''
    goto compile
  have_nl:
    pattern = substr text, 0, nl
    $I0 = nl + 1
    subject = substr text, $I0
  compile:
    $P2 = compreg cname
    $P3 = $P2(pattern)
    $P4 = $P3(subject)
    $S1 = $P4
    $I1 = $P4.'from'()
    $I1 = $P4.'to'()
  done:
.end
