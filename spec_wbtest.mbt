// Copyright 2026 liyun6666
//
// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at
//
//     http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software
// distributed under the License is distributed on an "AS IS" BASIS,
// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
// See the License for the specific language governing permissions and
// limitations under the License.

///|
test "gain offset and unquantize_gain match Bluetooth SIG LC3 formulas" {
  // 10^(0/28) = 1.0, 10^(28/28) = 10.0, 10^(-28/28) = 0.1
  assert_true((unquantize_gain(0) - 1.0).abs() < 1.0e-7)
  assert_true((unquantize_gain(28) - 10.0).abs() < 1.0e-6)
  assert_true((unquantize_gain(-28) - 0.1).abs() < 1.0e-7)
  // Gain offset at 48 kHz (sr_ind=4), nbytes=80 -> g_off = 640/50 = 12 -> 105+25+12 = 142
  assert_eq(resolve_gain_offset(Sr48k, 80), 142)
  // Gain offset at 16 kHz (sr_ind=1), nbytes=40 -> g_off = 320/20 = 16 -> 105+10+16 = 131
  assert_eq(resolve_gain_offset(Sr16k, 40), 131)
}

///|
test "get_nbits_nq and spec_get_side validate nq bounds" {
  assert_eq(get_nbits_nq(Dt10m, Sr8k), 6)
  assert_eq(get_nbits_nq(Dt10m, Sr16k), 7)
  assert_eq(get_nbits_nq(Dt10m, Sr48k), 8)
  // At 8 kHz 10ms (ne=80), nq = (val + 1) * 2; val = 39 -> nq = 80 (valid), val = 40 -> nq = 82 (invalid)
  let ok_buf = Bytes::from_array([b'\x00', b'\x00', b'\x00', b'\x00', b'\x27'])
  let br_ok = BitReader::new(ok_buf, 0, 5)
  let side_ok = spec_get_side(br_ok, Dt10m, Sr8k)
  assert_true(side_ok is Some(_))
  let bad_buf = Bytes::from_array([b'\x00', b'\x00', b'\x00', b'\x00', b'\x28'])
  let br_bad = BitReader::new(bad_buf, 0, 5)
  assert_true(spec_get_side(br_bad, Dt10m, Sr8k) is None)
}

///|
test "fill_noise populates zero runs with deterministic +-s magnitudes" {
  let x : FixedArray[Double] = FixedArray::make(80, 0.0)
  fill_noise(Dt10m, Nb, 3, 1234, 2.0, x, 0, 2)
  // s = 2.0 * (8 - 3) / 16 = 0.625; noise starts at bin 6*(1+3) = 24
  assert_eq(x[23], 0.0)
  assert_true((x[24].abs() - 0.625).abs() < 1.0e-12)
  assert_true((x[79].abs() - 0.625).abs() < 1.0e-12)
}
