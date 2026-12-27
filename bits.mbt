// Copyright 2022 Google LLC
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
//
// Ported and adapted to MoonBit from google/liblc3 (src/bits.c, src/bwdet.c).

///|
/// Dual-end LC3 bitstream reader and 24-bit arithmetic range decoder.
///
/// LC3 packs plain side-information bits backward from the end of the frame
/// buffer while packing arithmetic-coded spectral/TNS symbols forward from the
/// beginning of the buffer.

///|
priv struct BitReader {
  data : Bytes
  start : Int32
  end : Int32
  mut p_fw : Int32
  mut p_bw : Int32
  mut accu_v : UInt32
  mut accu_n : Int32
  mut accu_nover : Int32
  mut ac_low : UInt32
  mut ac_range : UInt32
  mut ac_error : Bool
}

///|
let bit_mask_lut : FixedArray[UInt32] = [
  0x00000000U, 0x00000001U, 0x00000003U, 0x00000007U, 0x0000000FU, 0x0000001FU, 0x0000003FU,
  0x0000007FU, 0x000000FFU, 0x000001FFU, 0x000003FFU, 0x000007FFU, 0x00000FFFU, 0x00001FFFU,
  0x00003FFFU, 0x00007FFFU, 0x0000FFFFU, 0x0001FFFFU, 0x0003FFFFU, 0x0007FFFFU, 0x000FFFFFU,
  0x001FFFFFU, 0x003FFFFFU, 0x007FFFFFU, 0x00FFFFFFU, 0x01FFFFFFU, 0x03FFFFFFU, 0x07FFFFFFU,
  0x0FFFFFFFU, 0x1FFFFFFFU, 0x3FFFFFFFU, 0x7FFFFFFFU, 0xFFFFFFFFU,
]

///|
fn mask_bits(n : Int32) -> UInt32 {
  if n <= 0 {
    0U
  } else if n >= 32 {
    0xFFFFFFFFU
  } else {
    bit_mask_lut[n]
  }
}

///|
fn BitReader::ac_get(self : BitReader) -> UInt32 {
  if self.p_fw < self.end {
    let b = self.data[self.p_fw].to_uint()
    self.p_fw += 1
    b
  } else {
    0U
  }
}

///|
fn BitReader::accu_load(self : BitReader) -> Unit {
  let avail = self.p_bw - self.start
  let want = self.accu_n >> 3
  let mut nbytes = if want < avail { want } else { avail }
  self.accu_n -= 8 * nbytes
  while nbytes > 0 {
    self.p_bw -= 1
    let b = self.data[self.p_bw].to_uint()
    self.accu_v = (self.accu_v >> 8) | (b << 24)
    nbytes -= 1
  }
  if self.accu_n >= 8 {
    let next_over = self.accu_nover + self.accu_n
    self.accu_nover = if next_over < 32 { next_over } else { 32 }
    self.accu_v = self.accu_v >> self.accu_n
    self.accu_n = 0
  }
}

///|
fn BitReader::new(data : Bytes, offset : Int32, len : Int32) -> BitReader {
  let br = {
    data,
    start: offset,
    end: offset + len,
    p_fw: offset,
    p_bw: offset + len,
    accu_v: 0U,
    accu_n: 32,
    accu_nover: 0,
    ac_low: 0U,
    ac_range: 0xFFFFFFU,
    ac_error: false,
  }
  let b0 = br.ac_get()
  let b1 = br.ac_get()
  let b2 = br.ac_get()
  br.ac_low = (b0 << 16) | (b1 << 8) | b2
  br.accu_load()
  br
}

///|
fn BitReader::ac_range_bits(self : BitReader) -> Int32 {
  32 - self.ac_range.clz()
}

///|
fn BitReader::bits_left_signed(self : BitReader) -> Int32 {
  let end_pos = self.p_bw + 4
  let start_pos = self.p_fw - 3
  let n = end_pos - start_pos
  let pending = 26 - self.ac_range_bits()
  8 * n - (self.accu_n + self.accu_nover + pending)
}

///|
fn BitReader::get_bits_left(self : BitReader) -> Int32 {
  let left = self.bits_left_signed()
  if left > 0 {
    left
  } else {
    0
  }
}

///|
fn BitReader::check_bits(self : BitReader) -> Bool {
  self.bits_left_signed() >= 0 && !self.ac_error
}

///|
fn BitReader::get_bits_generic(self : BitReader, n : Int32) -> UInt32 {
  self.accu_load()
  let rem1 = 32 - self.accu_n
  let n1 = if rem1 < n { rem1 } else { n }
  let mut v = (self.accu_v >> self.accu_n) & mask_bits(n1)
  self.accu_n += n1
  let n2 = n - n1
  if n2 > 0 {
    self.accu_load()
    v = v | (((self.accu_v >> self.accu_n) & mask_bits(n2)) << n1)
    self.accu_n += n2
  }
  v
}

///|
fn BitReader::get_bits(self : BitReader, n : Int32) -> UInt32 {
  if self.accu_n + n <= 32 {
    let v = (self.accu_v >> self.accu_n) & mask_bits(n)
    self.accu_n += n
    v
  } else {
    self.get_bits_generic(n)
  }
}

///|
fn BitReader::get_bit(self : BitReader) -> Int32 {
  self.get_bits(1).reinterpret_as_int()
}

///|
fn BitReader::ac_read_renorm(self : BitReader) -> Unit {
  while self.ac_range < 0x10000U {
    self.ac_range = self.ac_range << 8
    self.ac_low = ((self.ac_low << 8) | self.ac_get()) & 0xFFFFFFU
  }
}

///|
fn BitReader::get_symbol(
  self : BitReader,
  lows : FixedArray[Int32],
  ranges : FixedArray[Int32],
  model_idx : Int32,
) -> Int32 {
  let base = model_idx * 17
  let range = (self.ac_range >> 10) & 0xFFFFU
  if self.ac_low >= range << 10 {
    self.ac_error = true
  }
  if self.ac_error {
    self.ac_low = 0U
  }
  let mut s = 16
  if self.ac_low < range * lows[base + s].reinterpret_as_uint() {
    s = s >> 1
    s = s -
      (if self.ac_low < range * lows[base + s].reinterpret_as_uint() {
        4
      } else {
        -4
      })
    s = s -
      (if self.ac_low < range * lows[base + s].reinterpret_as_uint() {
        2
      } else {
        -2
      })
    s = s -
      (if self.ac_low < range * lows[base + s].reinterpret_as_uint() {
        1
      } else {
        -1
      })
    if self.ac_low < range * lows[base + s].reinterpret_as_uint() {
      s = s - 1
    }
  }
  self.ac_low = self.ac_low - range * lows[base + s].reinterpret_as_uint()
  self.ac_range = range * ranges[base + s].reinterpret_as_uint()
  if self.ac_range < 0x10000U {
    self.ac_read_renorm()
  }
  s
}

///|
/// Return the number of bits used to encode the bandwidth field at `sr`.
fn bwdet_get_nbits(sr : SampleRate) -> Int32 {
  let idx = sr.index()
  (if idx > 0 { 1 } else { 0 }) +
  (if idx > 1 { 1 } else { 0 }) +
  (if idx > 3 { 1 } else { 0 })
}

///|
/// Decode frame bandwidth indication from the backward plain-bit stream.
fn bwdet_get_bw(bits : BitReader, sr : SampleRate) -> Bandwidth? {
  let max_bw = sr.index()
  let nbits = bwdet_get_nbits(sr)
  let bw_idx = if nbits <= 0 {
    max_bw
  } else {
    bits.get_bits(nbits).reinterpret_as_int()
  }
  if bw_idx > max_bw {
    None
  } else {
    Some(Bandwidth::from_index(bw_idx))
  }
}
