# Fixed PIR driver for the fuzz_json target (mayhem/harnesses/fuzz_parrot.c, FUZZ_MODE_JSON).
# argv[1] names the fuzz input file (read as UTF-8).  The bundled data_json compiler
# (compilers/data_json: a PGE grammar plus TGE tree transform) compiles the text to PIR,
# which IMCC compiles; the result is then run to build the Parrot data structure.
.sub main :main
    .param pmc argv
    .local string path, text
    load_language 'data_json'
    path = argv[1]
    $P0 = new ['FileHandle']
    $P0.'open'(path, 'r')
    $P0.'encoding'('utf8')
    text = $P0.'readall'()
    $P0.'close'()
    $P1 = compreg 'data_json'
    $P2 = $P1.'compile'(text)
    $P3 = $P2()
    $S0 = typeof $P3
.end
