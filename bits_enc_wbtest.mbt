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
test "BitWriter and BitReader roundtrip plain bits across 32-bit boundaries" {
  let bw = BitWriter::new(40)
  let vals : FixedArray[(UInt32, Int32)] = [
    (0x5U, 3),
    (0x13U, 5),
    (0x1ABCDEFU, 25),
    (0x0U, 1),
    (0x7FFFFFFFU, 31),
    (0x2AU, 6),
    (0xFFU, 8),
    (0x3U, 2),
  ]
  for i = 0; i < vals.length(); i = i + 1 {
    bw.put_bits(vals[i].0, vals[i].1)
  }
  bw.flush()
  let buf = bw.to_bytes()
  let br = BitReader::new(buf, 0, 40)
  for i = 0; i < vals.length(); i = i + 1 {
    assert_eq(br.get_bits(vals[i].1), vals[i].0)
  }
  assert_true(br.check_bits())
}

///|
test "BitWriter and BitReader roundtrip dual-end arithmetic and plain bits" {
  let bw = BitWriter::new(80)
  bwdet_put_bw(bw, Sr48k, Swb)
  let syms : FixedArray[Int32] = [
    0, 1, 2, 3, 4, 5, 6, 7, 15, 16, 0, 12, 8, 9, 16, 3, 1, 2, 14, 15, 16, 0, 0, 1,
    10, 11, 5, 6, 7, 2,
  ]
  let mut side_acc = 0U
  for i = 0; i < syms.length(); i = i + 1 {
    let m = i % 60
    bw.put_symbol(spectrum_models_low, spectrum_models_range, m, syms[i])
    let bit = (i * 7 + 3) & 1
    bw.put_bit(bit)
    side_acc = (side_acc << 1) | bit.reinterpret_as_uint()
  }
  // Exercise TNS order and coefficient arithmetic models as well
  bw.put_symbol(tns_order_models_low, tns_order_models_range, 0, 5)
  bw.put_symbol(tns_coeffs_models_low, tns_coeffs_models_range, 0, 12)
  bw.flush()
  let buf = bw.to_bytes()
  let br = BitReader::new(buf, 0, 80)
  assert_eq(bwdet_get_bw(br, Sr48k), Some(Swb))
  for i = 0; i < syms.length(); i = i + 1 {
    let m = i % 60
    assert_eq(
      br.get_symbol(spectrum_models_low, spectrum_models_range, m),
      syms[i],
    )
    assert_eq(br.get_bit(), (i * 7 + 3) & 1)
  }
  assert_eq(br.get_symbol(tns_order_models_low, tns_order_models_range, 0), 5)
  assert_eq(
    br.get_symbol(tns_coeffs_models_low, tns_coeffs_models_range, 0),
    12,
  )
  assert_true(br.check_bits())
}

///|
test "BitWriter handles arithmetic coder carry propagation across 0xFF runs" {
  // Feed a long sequence of high-index symbols to push ac_low near 0xFFFFFF and force carry handling
  let bw = BitWriter::new(120)
  let seq : Array[Int32] = []
  for i = 0; i < 90; i = i + 1 {
    let s = if i % 5 == 0 { 16 } else { 15 }
    seq.push(s)
    bw.put_symbol(spectrum_models_low, spectrum_models_range, i % 16, s)
  }
  bw.flush()
  let buf = bw.to_bytes()
  let br = BitReader::new(buf, 0, 120)
  for i = 0; i < seq.length(); i = i + 1 {
    assert_eq(
      br.get_symbol(spectrum_models_low, spectrum_models_range, i % 16),
      seq[i],
    )
  }
  assert_true(br.check_bits())
}
