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
test "BitReader reads backward plain bits across byte and 32-bit boundaries" {
  // Buffer of 8 bytes; backward reading starts at last byte (index 7) LSB first.
  let buf = Bytes::from_array([
    b'\x00', b'\x00', b'\x00', b'\x11', b'\x22', b'\x33', b'\x44', b'\xA5',
  ])
  let br = BitReader::new(buf, 0, 8)
  // Byte 7 is 0xA5 = 0b1010_0101 -> low 4 bits = 0x5, high 4 bits = 0xA
  assert_eq(br.get_bits(4), 0x5U)
  assert_eq(br.get_bits(4), 0xAU)
  // Byte 6 is 0x44, Byte 5 is 0x33 -> next 16 bits = 0x3344
  assert_eq(br.get_bits(16), 0x3344U)
  // Cross 32-bit boundary: Byte 4 is 0x22, Byte 3 is 0x11 -> next 16 bits = 0x1122
  assert_eq(br.get_bits(16), 0x1122U)
  assert_true(br.check_bits())
}

///|
test "BitReader detects buffer crossing overflow" {
  let buf = Bytes::from_array([b'\x00', b'\x00', b'\x00', b'\xFF'])
  let br = BitReader::new(buf, 0, 4)
  // Consume all 32 bits plus more to cross the forward AC pointer
  let _ = br.get_bits(24)
  let _ = br.get_bits(16)
  assert_false(br.check_bits())
  assert_eq(br.get_bits_left(), 0)
}

///|
test "bwdet_get_nbits and bwdet_get_bw enforce max bandwidth" {
  assert_eq(bwdet_get_nbits(Sr8k), 0)
  assert_eq(bwdet_get_nbits(Sr16k), 1)
  assert_eq(bwdet_get_nbits(Sr24k), 2)
  assert_eq(bwdet_get_nbits(Sr32k), 2)
  assert_eq(bwdet_get_nbits(Sr48k), 3)
  // Valid FB (4) at 48 kHz: last byte = 0x04
  let ok_buf = Bytes::from_array([b'\x00', b'\x00', b'\x00', b'\x04'])
  let br_ok = BitReader::new(ok_buf, 0, 4)
  assert_eq(bwdet_get_bw(br_ok, Sr48k), Some(Fb))
  // Invalid bandwidth 5 at 48 kHz: last byte = 0x05
  let bad_buf = Bytes::from_array([b'\x00', b'\x00', b'\x00', b'\x05'])
  let br_bad = BitReader::new(bad_buf, 0, 4)
  assert_eq(bwdet_get_bw(br_bad, Sr48k), None)
}

///|
test "BitReader decodes arithmetic symbol with valid range" {
  let buf = Bytes::make(20, b'\x00')
  let br = BitReader::new(buf, 0, 20)
  // With all-zero AC bytes, ac_low = 0 -> must decode symbol 0 for any model
  let s = br.get_symbol(spectrum_models_low, spectrum_models_range, 0)
  assert_eq(s, 0)
  assert_true(br.check_bits())
}
