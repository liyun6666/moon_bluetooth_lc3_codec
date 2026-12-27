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
/// RIFF/WAVE 16-bit PCM, 24-bit PCM, and 32/64-bit IEEE floating-point
/// encoders and parsers (including `WAVE_FORMAT_EXTENSIBLE`) for interoperable
/// audio I/O and differential verification against `google/liblc3`.

///|
/// Decoded 16-bit signed PCM WAV payload (`[-32768, 32767]`).
#derive(Debug, Eq)
pub struct WavS16 {
  sample_rate : Int32
  channels : Int32
  samples : FixedArray[Int32]
}

///|
/// Decoded 24-bit signed PCM WAV payload (`[-8388608, 8388607]`).
#derive(Debug, Eq)
pub struct WavS24 {
  sample_rate : Int32
  channels : Int32
  samples : FixedArray[Int32]
}

///|
/// Decoded IEEE floating-point WAV payload (normalized `[-1.0, 1.0]`).
#derive(Debug, Eq)
pub struct WavF64 {
  sample_rate : Int32
  channels : Int32
  samples : FixedArray[Double]
}

///|
priv enum WavAny {
  Pcm16(WavS16)
  Pcm24(WavS24)
  Float(WavF64)
}

///|
priv struct WavHeaderInfo {
  raw_format : Int32
  eff_format : Int32
  channels : Int32
  sample_rate : Int32
  block_align : Int32
  bits_per_sample : Int32
  valid_bits : Int32
  data_off : Int32
  data_size : Int32
}

///|
fn write_u16_le(buf : FixedArray[Byte], off : Int32, v : Int32) -> Unit {
  buf[off] = (v & 0xFF).to_byte()
  buf[off + 1] = ((v >> 8) & 0xFF).to_byte()
}

///|
fn write_u24_le(buf : FixedArray[Byte], off : Int32, v : Int32) -> Unit {
  buf[off] = (v & 0xFF).to_byte()
  buf[off + 1] = ((v >> 8) & 0xFF).to_byte()
  buf[off + 2] = ((v >> 16) & 0xFF).to_byte()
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
fn write_wav_riff_header(
  buf : FixedArray[Byte],
  audio_format : Int32,
  channels : Int32,
  sample_rate : Int32,
  bytes_per_sample : Int32,
  data_bytes : Int32,
) -> Unit {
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
  write_u16_le(buf, 20, audio_format)
  write_u16_le(buf, 22, channels)
  write_u32_le(buf, 24, sample_rate)
  write_u32_le(buf, 28, sample_rate * channels * bytes_per_sample)
  write_u16_le(buf, 32, channels * bytes_per_sample)
  write_u16_le(buf, 34, bytes_per_sample * 8)
  // "data"
  buf[36] = b'd'
  buf[37] = b'a'
  buf[38] = b't'
  buf[39] = b'a'
  write_u32_le(buf, 40, data_bytes)
}

///|
/// Check the trailing 14 bytes of a `KSDATAFORMAT_SUBTYPE_*` GUID in
/// `WAVE_FORMAT_EXTENSIBLE` (`0000XXXX-0000-0010-8000-00aa00389b71`).
fn has_ksdata_guid_tail(data : Bytes, off : Int32) -> Bool {
  data[off] == b'\x00' &&
  data[off + 1] == b'\x00' &&
  data[off + 2] == b'\x00' &&
  data[off + 3] == b'\x00' &&
  data[off + 4] == b'\x10' &&
  data[off + 5] == b'\x00' &&
  data[off + 6] == b'\x80' &&
  data[off + 7] == b'\x00' &&
  data[off + 8] == b'\x00' &&
  data[off + 9] == b'\xAA' &&
  data[off + 10] == b'\x00' &&
  data[off + 11] == b'\x38' &&
  data[off + 12] == b'\x9B' &&
  data[off + 13] == b'\x71'
}

///|
fn parse_wav_header(data : Bytes) -> WavHeaderInfo raise Lc3Error {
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
  let mut raw_format = 0
  let mut eff_format = 0
  let mut channels = 0
  let mut sample_rate = 0
  let mut block_align = 0
  let mut bits_per_sample = 0
  let mut valid_bits = 0
  let mut data_off = -1
  let mut data_size = 0
  while pos <= data.length() - 8 {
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
      raw_format = read_u16_le(data, body)
      channels = read_u16_le(data, body + 2)
      sample_rate = read_u32_le(data, body + 4)
      block_align = read_u16_le(data, body + 12)
      bits_per_sample = read_u16_le(data, body + 14)
      valid_bits = bits_per_sample
      eff_format = raw_format
      if raw_format == 0xFFFE {
        if csize >= 40 && has_ksdata_guid_tail(data, body + 26) {
          let vb = read_u16_le(data, body + 18)
          if vb > 0 {
            valid_bits = vb
          }
          eff_format = read_u16_le(data, body + 24)
        } else {
          eff_format = -1
        }
      }
    } else if c0 == b'd' && c1 == b'a' && c2 == b't' && c3 == b'a' {
      data_off = body
      data_size = csize
      break
    }
    let pad = csize & 1
    if pad != 0 && body + csize >= data.length() {
      break
    }
    pos = body + csize + pad
  }
  if data_off < 0 || channels < 1 || sample_rate <= 0 {
    raise InvalidContainer(
      "WAV missing valid fmt/data chunk or positive channels/sample rate",
    )
  }
  {
    raw_format,
    eff_format,
    channels,
    sample_rate,
    block_align,
    bits_per_sample,
    valid_bits,
    data_off,
    data_size,
  }
}

///|
fn decode_wav_s16_payload(
  data : Bytes,
  hdr : WavHeaderInfo,
) -> WavS16 raise Lc3Error {
  let frame_bytes = hdr.channels.to_int64() * 2L
  if hdr.eff_format != 1 ||
    hdr.bits_per_sample != 16 ||
    hdr.valid_bits != 16 ||
    (hdr.block_align != 0 && hdr.block_align.to_int64() != frame_bytes) ||
    hdr.data_size.to_int64() % frame_bytes != 0L {
    raise InvalidContainer(
      "WAV must be valid 16-bit uncompressed PCM with aligned sample frames",
    )
  }
  let n = hdr.data_size / 2
  let samples : FixedArray[Int32] = FixedArray::make(n, 0)
  for i = 0; i < n; i = i + 1 {
    let raw = read_u16_le(data, hdr.data_off + 2 * i)
    samples[i] = if raw >= 32768 { raw - 65536 } else { raw }
  }
  { sample_rate: hdr.sample_rate, channels: hdr.channels, samples, }
}

///|
fn decode_wav_s24_payload(
  data : Bytes,
  hdr : WavHeaderInfo,
) -> WavS24 raise Lc3Error {
  if hdr.eff_format != 1 {
    raise InvalidContainer("WAV must be uncompressed PCM for 24-bit decoding")
  }
  let ch64 = hdr.channels.to_int64()
  if hdr.bits_per_sample == 24 &&
    (hdr.block_align == 0 || hdr.block_align.to_int64() == ch64 * 3L) {
    let frame_bytes = ch64 * 3L
    if hdr.data_size.to_int64() % frame_bytes != 0L {
      raise InvalidContainer(
        "24-bit packed WAV data size is not aligned to channel frame size",
      )
    }
    let n = hdr.data_size / 3
    let samples : FixedArray[Int32] = FixedArray::make(n, 0)
    for i = 0; i < n; i = i + 1 {
      let off = hdr.data_off + 3 * i
      let raw = data[off].to_int() |
        (data[off + 1].to_int() << 8) |
        (data[off + 2].to_int() << 16)
      samples[i] = if (raw & 0x800000) != 0 { raw - 0x1000000 } else { raw }
    }
    return { sample_rate: hdr.sample_rate, channels: hdr.channels, samples, }
  }
  if hdr.raw_format == 0xFFFE &&
    hdr.bits_per_sample == 32 &&
    hdr.valid_bits == 24 &&
    hdr.block_align.to_int64() == ch64 * 4L {
    let frame_bytes = ch64 * 4L
    if hdr.data_size.to_int64() % frame_bytes != 0L {
      raise InvalidContainer(
        "24-in-32 extensible WAV data size is not aligned to channel frame size",
      )
    }
    let n = hdr.data_size / 4
    let samples : FixedArray[Int32] = FixedArray::make(n, 0)
    for i = 0; i < n; i = i + 1 {
      samples[i] = read_u32_le(data, hdr.data_off + 4 * i) >> 8
    }
    return { sample_rate: hdr.sample_rate, channels: hdr.channels, samples, }
  }
  if hdr.bits_per_sample == 24 && hdr.block_align.to_int64() == ch64 * 4L {
    let frame_bytes = ch64 * 4L
    if hdr.data_size.to_int64() % frame_bytes != 0L {
      raise InvalidContainer(
        "24-bit 4-byte WAV data size is not aligned to channel frame size",
      )
    }
    let n = hdr.data_size / 4
    let samples : FixedArray[Int32] = FixedArray::make(n, 0)
    for i = 0; i < n; i = i + 1 {
      samples[i] = sat24(read_u32_le(data, hdr.data_off + 4 * i))
    }
    return { sample_rate: hdr.sample_rate, channels: hdr.channels, samples, }
  }
  raise InvalidContainer("WAV must be valid 24-bit uncompressed PCM")
}

///|
fn decode_wav_f64_payload(
  data : Bytes,
  hdr : WavHeaderInfo,
) -> WavF64 raise Lc3Error {
  if hdr.eff_format != 3 {
    raise InvalidContainer("WAV must use IEEE floating-point format (0x0003)")
  }
  let ch64 = hdr.channels.to_int64()
  if hdr.bits_per_sample == 32 &&
    (hdr.block_align == 0 || hdr.block_align.to_int64() == ch64 * 4L) {
    let frame_bytes = ch64 * 4L
    if hdr.data_size.to_int64() % frame_bytes != 0L {
      raise InvalidContainer(
        "32-bit IEEE float WAV data size is not aligned to channel frame size",
      )
    }
    let n = hdr.data_size / 4
    let samples : FixedArray[Double] = FixedArray::make(n, 0.0)
    for i = 0; i < n; i = i + 1 {
      let bits32 = read_u32_le(data, hdr.data_off + 4 * i)
      samples[i] = Float::reinterpret_from_int(bits32).to_double()
    }
    return { sample_rate: hdr.sample_rate, channels: hdr.channels, samples, }
  }
  if hdr.bits_per_sample == 64 &&
    (hdr.block_align == 0 || hdr.block_align.to_int64() == ch64 * 8L) {
    let frame_bytes = ch64 * 8L
    if hdr.data_size.to_int64() % frame_bytes != 0L {
      raise InvalidContainer(
        "64-bit IEEE float WAV data size is not aligned to channel frame size",
      )
    }
    let n = hdr.data_size / 8
    let samples : FixedArray[Double] = FixedArray::make(n, 0.0)
    for i = 0; i < n; i = i + 1 {
      let off = hdr.data_off + 8 * i
      let lo = read_u32_le(data, off).to_int64() & 0xFFFFFFFFL
      let hi = read_u32_le(data, off + 4).to_int64() & 0xFFFFFFFFL
      samples[i] = (lo | (hi << 32)).reinterpret_as_double()
    }
    return { sample_rate: hdr.sample_rate, channels: hdr.channels, samples, }
  }
  raise InvalidContainer("WAV must be valid 32-bit or 64-bit IEEE float")
}

///|
fn parse_wav_any(data : Bytes) -> WavAny raise Lc3Error {
  let hdr = parse_wav_header(data)
  if hdr.eff_format == 1 && hdr.bits_per_sample == 16 && hdr.valid_bits == 16 {
    return Pcm16(decode_wav_s16_payload(data, hdr))
  }
  if hdr.eff_format == 1 &&
    (
      hdr.bits_per_sample == 24 ||
      (
        hdr.raw_format == 0xFFFE &&
        hdr.bits_per_sample == 32 &&
        hdr.valid_bits == 24
      )
    ) {
    return Pcm24(decode_wav_s24_payload(data, hdr))
  }
  if hdr.eff_format == 3 &&
    (hdr.bits_per_sample == 32 || hdr.bits_per_sample == 64) {
    return Float(decode_wav_f64_payload(data, hdr))
  }
  raise InvalidContainer(
    "Unsupported WAV format (expected 16/24-bit PCM or 32/64-bit IEEE float)",
  )
}

///|
/// Encode interleaved signed 16-bit PCM samples (`[-32768, 32767]`) into a
/// canonical 44-byte-header RIFF/WAVE buffer.
pub fn encode_wav_s16(
  samples : FixedArray[Int32],
  sample_rate : Int32,
  channels : Int32,
) -> Bytes {
  let data_bytes = samples.length() * 2
  let buf : FixedArray[Byte] = FixedArray::make(44 + data_bytes, b'\x00')
  write_wav_riff_header(buf, 1, channels, sample_rate, 2, data_bytes)
  for i = 0; i < samples.length(); i = i + 1 {
    write_u16_le(buf, 44 + 2 * i, sat16(samples[i]))
  }
  Bytes::from_array(buf)
}

///|
/// Encode interleaved signed 24-bit PCM samples (`[-8388608, 8388607]`) into a
/// packed 3-byte little-endian (`S24_3LE`) 44-byte-header RIFF/WAVE buffer
/// compatible with `google/liblc3` (`elc3` / `dlc3 -b 24`).
pub fn encode_wav_s24(
  samples : FixedArray[Int32],
  sample_rate : Int32,
  channels : Int32,
) -> Bytes {
  let data_bytes = samples.length() * 3
  let buf : FixedArray[Byte] = FixedArray::make(44 + data_bytes, b'\x00')
  write_wav_riff_header(buf, 1, channels, sample_rate, 3, data_bytes)
  for i = 0; i < samples.length(); i = i + 1 {
    write_u24_le(buf, 44 + 3 * i, sat24(samples[i]))
  }
  Bytes::from_array(buf)
}

///|
/// Encode interleaved normalized floating-point PCM samples (`[-1.0, 1.0]`)
/// into a canonical 32-bit IEEE float (`0x0003`) 44-byte-header RIFF/WAVE buffer.
pub fn encode_wav_f32(
  samples : FixedArray[Double],
  sample_rate : Int32,
  channels : Int32,
) -> Bytes {
  let data_bytes = samples.length() * 4
  let buf : FixedArray[Byte] = FixedArray::make(44 + data_bytes, b'\x00')
  write_wav_riff_header(buf, 3, channels, sample_rate, 4, data_bytes)
  for i = 0; i < samples.length(); i = i + 1 {
    let raw = samples[i]
    let clamped = if raw.is_nan() {
      0.0
    } else if raw < -1.0 {
      -1.0
    } else if raw > 1.0 {
      1.0
    } else {
      raw
    }
    let bits = Float::from_double(clamped).reinterpret_as_int()
    write_u32_le(buf, 44 + 4 * i, bits)
  }
  Bytes::from_array(buf)
}

///|
/// Parse a RIFF/WAVE 16-bit PCM buffer (including `WAVE_FORMAT_EXTENSIBLE`)
/// into interleaved signed 16-bit samples (`[-32768, 32767]`).
pub fn parse_wav_s16(data : Bytes) -> WavS16 raise Lc3Error {
  let hdr = parse_wav_header(data)
  decode_wav_s16_payload(data, hdr)
}

///|
/// Parse a RIFF/WAVE 24-bit PCM buffer (packed 3-byte `S24_3LE`, 4-byte container,
/// or `WAVE_FORMAT_EXTENSIBLE` 24-in-32) into interleaved signed 24-bit samples
/// (`[-8388608, 8388607]`).
pub fn parse_wav_s24(data : Bytes) -> WavS24 raise Lc3Error {
  let hdr = parse_wav_header(data)
  decode_wav_s24_payload(data, hdr)
}

///|
/// Parse a RIFF/WAVE 32-bit or 64-bit IEEE float buffer (including
/// `WAVE_FORMAT_EXTENSIBLE`) into interleaved `Double` samples.
pub fn parse_wav_f64(data : Bytes) -> WavF64 raise Lc3Error {
  let hdr = parse_wav_header(data)
  decode_wav_f64_payload(data, hdr)
}
