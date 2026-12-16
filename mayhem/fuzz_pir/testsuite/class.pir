.sub main :main
    $P0 = newclass 'Foo'
    addattribute $P0, 'bar'
    $P1 = new 'Foo'
    $P2 = box 5
    setattribute $P1, 'bar', $P2
    $P3 = getattribute $P1, 'bar'
    say $P3
    $P4 = subclass 'Foo', 'Baz'
    push_eh oops
    $P5 = newclass 'Integer'
    pop_eh
  oops:
    $S0 = "scalar boolean"
    $I0 = index $S0, "array", 3
    say $I0
.end
