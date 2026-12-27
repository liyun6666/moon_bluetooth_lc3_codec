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
// Ported and adapted to MoonBit from google/liblc3 (src/bits.c, src/bits.h).

///|
/// Dual-end LC3 bitstream writer and 24-bit arithmetic range encoder.
///
/// Matches `BitReader`: plain side-information bits are packed backward from
/// the end of the buffer while arithmetic-coded symbols grow forward from the
/// beginning of the buffer.

///|
priv struct BitWriter {
  data : FixedArray[Byte]
  mut len : Int32
  mut p_fw : Int32
  mut p_bw : Int32
  mut accu_v : UInt32
  mut accu_n : Int32
  mut ac_low : UInt32
  mut ac_range : UInt32
  mut ac_cache : Int32
  mut ac_carry : Int32
  mut ac_carry_count : Int32
}

///|
fn BitWriter::new(nbytes : Int32) -> BitWriter {
  {
    data: FixedArray::make(nbytes, b'\x00'),
    len: nbytes,
    p_fw: 0,
    p_bw: nbytes,
    accu_v: 0U,
    accu_n: 0,
    ac_low: 0U,
    ac_range: 0xFFFFFFU,
    ac_cache: -1,
    ac_carry: 0,
    ac_carry_count: 0,
  }
}

///|
fn BitWriter::reset(self : BitWriter, nbytes : Int32) -> Unit {
  for i = 0; i < nbytes; i = i + 1 {
    self.data[i] = b'\x00'
  }
  self.len = nbytes
  self.p_fw = 0
  self.p_bw = nbytes
  self.accu_v = 0U
  self.accu_n = 0
  self.ac_low = 0U
  self.ac_range = 0xFFFFFFU
  self.ac_cache = -1
  self.ac_carry = 0
  self.ac_carry_count = 0
}

///|
fn BitWriter::ac_range_bits(self : BitWriter) -> Int32 {
  32 - self.ac_range.clz()
}

///|
fn BitWriter::ac_pending_bits(self : BitWriter) -> Int32 {
  let cached = if self.ac_cache >= 0 { 1 } else { 0 }
  26 - self.ac_range_bits() + (cached + self.ac_carry_count) * 8
}

///|
fn BitWriter::bits_left_signed(self : BitWriter) -> Int32 {
  let n = self.p_bw - self.p_fw
  8 * n - (self.accu_n + self.ac_pending_bits())
}

///|
fn BitWriter::get_bits_left(self : BitWriter) -> Int32 {
  let left = self.bits_left_signed()
  if left > 0 {
    left
  } else {
    0
  }
}

///|
fn BitWriter::accu_flush(self : BitWriter) -> Unit {
  let avail = if self.p_bw > self.p_fw { self.p_bw - self.p_fw } else { 0 }
  let want = self.accu_n >> 3
  let mut nbytes = if want < avail { want } else { avail }
  self.accu_n -= 8 * nbytes
  while nbytes > 0 {
    self.p_bw -= 1
    self.data[self.p_bw] = (self.accu_v & 0xFFU).to_byte()
    self.accu_v = self.accu_v >> 8
    nbytes -= 1
  }
  if self.accu_n >= 8 {
    self.accu_n = 0
  }
}

///|
fn BitWriter::put_bits_generic(self : BitWriter, v : UInt32, n : Int32) -> Unit {
  let rem = 32 - self.accu_n
  let n1 = if rem < n { rem } else { n }
  if n1 > 0 {
    if self.accu_n < 32 {
      self.accu_v = self.accu_v | (v << self.accu_n)
    }
    self.accu_n = 32
  }
  self.accu_flush()
  self.accu_v = if n1 >= 32 { 0U } else { v >> n1 }
  self.accu_n = n - n1
}

///|
fn BitWriter::put_bits(self : BitWriter, v : UInt32, n : Int32) -> Unit {
  if n <= 0 {
    return
  }
  let masked = v & mask_bits(n)
  if self.accu_n + n <= 32 {
    if self.accu_n < 32 {
      self.accu_v = self.accu_v | (masked << self.accu_n)
    }
    self.accu_n += n
  } else {
    self.put_bits_generic(masked, n)
  }
}

///|
fn BitWriter::put_bit(self : BitWriter, v : Int32) -> Unit {
  self.put_bits(if v != 0 { 1U } else { 0U }, 1)
}

///|
fn BitWriter::ac_put(self : BitWriter, b : Int32) -> Unit {
  if self.p_fw < self.len {
    self.data[self.p_fw] = (b & 0xFF).to_byte()
    self.p_fw += 1
  }
}

///|
fn BitWriter::ac_shift(self : BitWriter) -> Unit {
  if self.ac_low < 0xFF0000U || self.ac_carry != 0 {
    if self.ac_cache >= 0 {
      self.ac_put(self.ac_cache + self.ac_carry)
    }
    while self.ac_carry_count > 0 {
      self.ac_put(if self.ac_carry != 0 { 0x00 } else { 0xFF })
      self.ac_carry_count -= 1
    }
    self.ac_cache = (self.ac_low >> 16).reinterpret_as_int()
    self.ac_carry = 0
  } else {
    self.ac_carry_count += 1
  }
  self.ac_low = (self.ac_low << 8) & 0xFFFFFFU
}

///|
fn BitWriter::ac_write_renorm(self : BitWriter) -> Unit {
  while self.ac_range < 0x10000U {
    self.ac_shift()
    self.ac_range = self.ac_range << 8
  }
}

///|
fn BitWriter::put_symbol(
  self : BitWriter,
  lows : FixedArray[Int32],
  ranges : FixedArray[Int32],
  model_idx : Int32,
  s : Int32,
) -> Unit {
  let base = model_idx * 17
  let range = self.ac_range >> 10
  self.ac_low = self.ac_low + range * lows[base + s].reinterpret_as_uint()
  self.ac_range = range * ranges[base + s].reinterpret_as_uint()
  self.ac_carry = self.ac_carry | (self.ac_low >> 24).reinterpret_as_int()
  self.ac_low = self.ac_low & 0xFFFFFFU
  if self.ac_range < 0x10000U {
    self.ac_write_renorm()
  }
}

///|
fn BitWriter::ac_terminate(self : BitWriter) -> Unit {
  let mut nbits = 25 - self.ac_range_bits()
  let mut mask = 0xFFFFFFU >> nbits
  let mut val = self.ac_low + mask
  let mut high = self.ac_low + self.ac_range
  let over_val = val >> 24 != 0U
  let over_high = high >> 24 != 0U
  val = val & 0xFFFFFFU & (mask ^ 0xFFFFFFFFU)
  high = high & 0xFFFFFFU
  if over_val == over_high {
    if val + mask >= high {
      nbits += 1
      mask = mask >> 1
      val = (self.ac_low + mask) & 0xFFFFFFU & (mask ^ 0xFFFFFFFFU)
    }
    if val < self.ac_low {
      self.ac_carry = 1
    }
  }
  self.ac_low = val
  while nbits > 8 {
    self.ac_shift()
    nbits -= 8
  }
  self.ac_shift()
  let mut end_val = self.ac_cache >> (8 - nbits)
  if self.ac_carry_count > 0 {
    self.ac_put(self.ac_cache)
    while self.ac_carry_count > 1 {
      self.ac_put(0xFF)
      self.ac_carry_count -= 1
    }
    end_val = if nbits < 8 { 0 } else { 0xFF }
  }
  if self.p_fw < self.len {
    let cur = self.data[self.p_fw].to_int()
    let cleared = cur & (0xFF >> nbits)
    let merged = cleared | ((end_val << (8 - nbits)) & 0xFF)
    self.data[self.p_fw] = merged.to_byte()
  }
}

///|
fn BitWriter::flush(self : BitWriter) -> Unit {
  let nleft = self.p_bw - self.p_fw
  let mut n = 8 * nleft - self.accu_n
  while n > 0 {
    let chunk = if n < 32 { n } else { 32 }
    self.put_bits(0U, chunk)
    n -= 32
  }
  self.accu_flush()
  self.ac_terminate()
}

///|
fn BitWriter::to_bytes(self : BitWriter) -> Bytes {
  Bytes::makei(self.len, fn(i) { self.data[i] })
}

///|
/// Write bandwidth indication into the backward plain-bit stream.
fn bwdet_put_bw(bits : BitWriter, sr : SampleRate, bw : Bandwidth) -> Unit {
  let nbits = bwdet_get_nbits(sr)
  if nbits > 0 {
    bits.put_bits(bw.index().reinterpret_as_uint(), nbits)
  }
}
