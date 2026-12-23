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
/// Minimal RIFF/WAVE 16-bit signed PCM encoder and parser for interoperable
/// audio I/O and differential testing against `google/liblc3`.

///|
/// Decoded 16-bit PCM WAV payload.
pub struct WavS16 {
  sample_rate : Int32
  channels : Int32
  samples : FixedArray[Int32]
}

///|
fn write_u16_le(buf : FixedArray[Byte], off : Int32, v : Int32) -> Unit {
  buf[off] = (v & 0xFF).to_byte()
  buf[off + 1] = ((v >> 8) & 0xFF).to_byte()
}

///|
fn write_u32_le(buf : FixedArray[Byte], off : Int32, v : Int32) -> Unit {
  buf[off] = (v & 0xFF).to_byte()
  buf[off + 1] = ((v >> 8) & 0xFF).to_byte()
  buf[off + 2] = ((v >> 16) & 0xFF).to_byte()
  buf[off + 3] = ((v >> 24) & 0xFF).to_byte()
}

///|
fn read_u32_le(data : Bytes, off : Int32) -> Int32 {
  data[off].to_int() |
  (data[off + 1].to_int() << 8) |
  (data[off + 2].to_int() << 16) |
  (data[off + 3].to_int() << 24)
}

///|
/// Encode interleaved signed 16-bit PCM samples into a canonical 44-byte-header RIFF/WAVE buffer.
pub fn encode_wav_s16(
  samples : FixedArray[Int32],
  sample_rate : Int32,
  channels : Int32,
) -> Bytes {
  let data_bytes = samples.length() * 2
  let total = 44 + data_bytes
  let buf : FixedArray[Byte] = FixedArray::make(total, b'\x00')
  // "RIFF"
  buf[0] = b'R'
  buf[1] = b'I'
  buf[2] = b'F'
  buf[3] = b'F'
  write_u32_le(buf, 4, 36 + data_bytes)
  // "WAVEfmt "
  buf[8] = b'W'
  buf[9] = b'A'
  buf[10] = b'V'
  buf[11] = b'E'
  buf[12] = b'f'
  buf[13] = b'm'
  buf[14] = b't'
  buf[15] = b' '
  write_u32_le(buf, 16, 16)
  write_u16_le(buf, 20, 1) // PCM
  write_u16_le(buf, 22, channels)
  write_u32_le(buf, 24, sample_rate)
  write_u32_le(buf, 28, sample_rate * channels * 2)
  write_u16_le(buf, 32, channels * 2)
  write_u16_le(buf, 34, 16)
  // "data"
  buf[36] = b'd'
  buf[37] = b'a'
  buf[38] = b't'
  buf[39] = b'a'
  write_u32_le(buf, 40, data_bytes)
  for i = 0; i < samples.length(); i = i + 1 {
    let s = sat16(samples[i])
    write_u16_le(buf, 44 + 2 * i, s)
  }
  Bytes::from_array(buf)
}

///|
/// Parse a RIFF/WAVE 16-bit PCM buffer into interleaved signed 16-bit samples.
pub fn parse_wav_s16(data : Bytes) -> WavS16 raise Lc3Error {
  if data.length() < 44 {
    raise InvalidContainer("WAV buffer shorter than 44 bytes")
  }
  if data[0] != b'R' ||
    data[1] != b'I' ||
    data[2] != b'F' ||
    data[3] != b'F' ||
    data[8] != b'W' ||
    data[9] != b'A' ||
    data[10] != b'V' ||
    data[11] != b'E' {
    raise InvalidContainer("Invalid RIFF/WAVE signature")
  }
  let mut pos = 12
  let mut sample_rate = 0
  let mut channels = 0
  let mut audio_format = 0
  let mut bits_per_sample = 0
  let mut data_off = -1
  let mut data_size = 0
  while pos + 8 <= data.length() {
    let c0 = data[pos]
    let c1 = data[pos + 1]
    let c2 = data[pos + 2]
    let c3 = data[pos + 3]
    let csize = read_u32_le(data, pos + 4)
    let body = pos + 8
    if csize < 0 || body > data.length() || csize > data.length() - body {
      break
    }
    if c0 == b'f' && c1 == b'm' && c2 == b't' && c3 == b' ' && csize >= 16 {
      audio_format = read_u16_le(data, body)
      channels = read_u16_le(data, body + 2)
      sample_rate = read_u32_le(data, body + 4)
      bits_per_sample = read_u16_le(data, body + 14)
    } else if c0 == b'd' && c1 == b'a' && c2 == b't' && c3 == b'a' {
      data_off = body
      data_size = csize
      break
    }
    pos = body + csize + (csize & 1)
  }
  if audio_format != 1 ||
    bits_per_sample != 16 ||
    data_off < 0 ||
    channels < 1 ||
    sample_rate <= 0 ||
    (data_size & 1) != 0 {
    raise InvalidContainer(
      "WAV must be valid 16-bit uncompressed PCM with positive channels/sample rate",
    )
  }
  let n = data_size / 2
  let samples : FixedArray[Int32] = FixedArray::make(n, 0)
  for i = 0; i < n; i = i + 1 {
    let raw = read_u16_le(data, data_off + 2 * i)
    samples[i] = if raw >= 32768 { raw - 65536 } else { raw }
  }
  { sample_rate, channels, samples, }
}
