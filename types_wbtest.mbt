///|
test "bandwidth index roundtrip and pcm saturation" {
  assert_eq(Bandwidth::from_index(0).index(), 0)
  assert_eq(Bandwidth::from_index(4).to_srate(), Sr48k)
  assert_eq(sat16(40000), 32767)
  assert_eq(sat16(-40000), -32768)
  assert_eq(sat24(9000000), 8388607)
  assert_eq(sat24(-9000000), -8388608)
}
