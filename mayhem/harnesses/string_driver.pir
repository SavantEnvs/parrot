# Fixed PIR driver for the fuzz_string target (mayhem/harnesses/fuzz_parrot.c,
# FUZZ_MODE_STRING).  argv[1] names the fuzz input file.  Byte 0 picks an
# encoding, byte 1 picks the needle length; the rest is decoded in that
# encoding (ByteBuffer.get_string validates it) and run through Parrot's core
# string operations: search, case mapping, transcoding, split, join, sprintf.
.include 'cclass.pasm'

.sub main :main
    .param pmc argv
    .local string path, raw, s, needle, enc, t
    .local int n, sel, nlen, i
    path = argv[1]
    $P0 = new ['FileHandle']
    $P0.'open'(path, 'rb')
    $P0.'encoding'('binary')
    raw = $P0.'readall'()
    $P0.'close'()
    n = length raw
    if n < 2 goto done
    $S0 = substr raw, 0, 1
    sel = ord $S0
    $S0 = substr raw, 1, 1
    nlen = ord $S0
    raw = substr raw, 2
    $P1 = split ' ', 'ascii latin1 binary utf8 utf16 ucs2 ucs4 iso-8859-1'
    $I0 = elements $P1
    sel = sel % $I0
    enc = $P1[sel]
    $P2 = new ['ByteBuffer']
    $P2 = raw
    s = $P2.'get_string'(enc)
    n = length s
    if n == 0 goto done
    nlen = nlen % n
    needle = substr s, 0, nlen
    $S1 = substr s, nlen
    i = index s, needle
    i = index $S1, needle, 1
    i = index s, $S1
    i = index s, 'array'
    $I1 = s == needle
    $I1 = cmp s, $S1
    push_eh case_eh
    t = upcase s
    t = downcase s
    t = titlecase s
    pop_eh
    goto case_done
  case_eh:
    .get_results($P9)
    pop_eh
  case_done:
    t = escape s
    t = s . needle
    t = repeat needle, 3
    push_eh trans_eh
    $I2 = find_encoding 'utf8'
    t = trans_encoding s, $I2
    $I2 = find_encoding 'utf16'
    t = trans_encoding s, $I2
    $I2 = find_encoding 'ucs4'
    t = trans_encoding s, $I2
    pop_eh
    goto trans_done
  trans_eh:
    .get_results($P9)
    pop_eh
  trans_done:
    $I3 = find_cclass .CCLASS_WHITESPACE, s, 0, n
    $I3 = find_not_cclass .CCLASS_WORD, s, 0, n
    $I3 = is_cclass .CCLASS_NUMERIC, s, 0
    $I3 = s
    $N0 = s
    if nlen == 0 goto skip_split
    $P3 = split needle, $S1
    t = join needle, $P3
  skip_split:
    $P4 = new ['ResizablePMCArray']
    push $P4, needle
    push $P4, n
    push $P4, 1.5
    t = sprintf s, $P4
  done:
.end
