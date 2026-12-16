.sub main :main
  $S0 = "scalar boolean"
  $I0 = index $S0, "array"
  say $I0
  $P0 = newclass "Foo"
  say "ok"
.end
