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
// Ported and adapted to MoonBit from google/liblc3 (tools/lc3bin.c).

///|
/// Standard `.lc3` binary bitstream container (Bluetooth SIG / liblc3 `0xCC1C` format).

///|
/// 16-bit little-endian magic identifier (`0xCC1C`) at offset `0` of standard `.lc3` files.
pub const LC3_FILE_MAGIC : Int32 = 0xCC1C

///|
/// Parsed metadata header from a standard `.lc3` binary file.
#derive(Debug, Eq)
pub struct Lc3Header {
  frame_duration : FrameDuration
  sample_rate : SampleRate
  bitrate : Int32
  channels : Int32
  total_samples : Int32
  hrmode : Bool
}

///|
/// Parsed `.lc3` container holding header metadata and concatenated per-frame channel blocks.
#derive(Debug, Eq)
pub struct Lc3File {
  header : Lc3Header
  frames : Array[Bytes]
}

///|
fn read_u16_le(data : Bytes, off : Int32) -> Int32 {
  data[off].to_int() | (data[off + 1].to_int() << 8)
}

///|
/// Parse a standard `.lc3` binary container buffer (`0xCC1C` header + framed blocks).
pub fn Lc3File::parse(data : Bytes) -> Lc3File raise Lc3Error {
  if data.length() < 18 {
    raise InvalidContainer("LC3 file shorter than 18-byte header")
  }
  let file_id = read_u16_le(data, 0)
  if file_id != LC3_FILE_MAGIC {
    raise InvalidContainer("Invalid LC3 magic header (expected 0xCC1C)")
  }
  let header_size = read_u16_le(data, 2)
  if header_size < 18 || header_size > data.length() {
    raise InvalidContainer("Invalid LC3 header size")
  }
  let srate_hz = read_u16_le(data, 4) * 100
  let bitrate = read_u16_le(data, 6) * 100
  let channels = read_u16_le(data, 8)
  let frame_us = read_u16_le(data, 10) * 10
  let epmode = read_u16_le(data, 12)
  let nsamples_lo = read_u16_le(data, 14)
  let nsamples_hi = read_u16_le(data, 16)
  let total_samples = nsamples_lo | (nsamples_hi << 16)
  if epmode != 0 {
    raise InvalidContainer("Error-protected (epmode) LC3 files are unsupported")
  }
  let hrmode = if header_size >= 20 {
    read_u16_le(data, 18) != 0
  } else {
    false
  }
  if hrmode {
    raise InvalidContainer("LC3plus High-Resolution mode is not supported")
  }
  if channels < 1 || channels > LC3_MAX_CHANNELS {
    raise InvalidChannelCount(channels)
  }
  if total_samples < 0 {
    raise InvalidContainer("Invalid LC3 total_samples (negative)")
  }
  let frame_duration = FrameDuration::from_us(frame_us)
  let sample_rate = SampleRate::from_hz(srate_hz)
  let frames : Array[Bytes] = []
  let mut pos = header_size
  let max_block = channels * LC3_MAX_FRAME_BYTES
  while pos + 2 <= data.length() {
    let nbytes = read_u16_le(data, pos)
    pos += 2
    if nbytes > max_block || pos + nbytes > data.length() {
      raise InvalidContainer("Truncated or oversized LC3 frame block")
    }
    let slice = Bytes::makei(nbytes, fn(i) { data[pos + i] })
    frames.push(slice)
    pos += nbytes
  }
  if pos != data.length() {
    raise InvalidContainer("Truncated LC3 frame header at EOF")
  }
  let header : Lc3Header = {
    frame_duration,
    sample_rate,
    bitrate,
    channels,
    total_samples,
    hrmode,
  }
  { header, frames, }
}

///|
/// Encode interleaved S16 PCM samples into an in-memory `.lc3` container.
///
/// Appends codec delay compensation zeros so decoding with `decode_pcm_s16`
/// yields the exact time-aligned original sample count.
pub fn Lc3File::from_pcm_s16(
  dt : FrameDuration,
  sr : SampleRate,
  bitrate : Int32,
  channels : Int32,
  pcm : FixedArray[Int32],
  sr_pcm? : SampleRate,
) -> Lc3File raise Lc3Error {
  if channels < 1 || channels > LC3_MAX_CHANNELS {
    raise InvalidChannelCount(channels)
  }
  if pcm.length() % channels != 0 {
    raise InvalidContainer(
      "PCM sample count must be divisible by channel count",
    )
  }
  let in_sr = match sr_pcm {
    Some(s) => s
    None => sr
  }
  let menc = MultiChannelEncoder::new(dt, sr, channels, sr_pcm=in_sr)
  let frame_s = menc.frame_samples()
  let delay_s = menc.delay_samples()
  let block_bytes = frame_block_bytes(dt, channels, bitrate)
  let total_in_samples = pcm.length() / channels
  let encode_samples = total_in_samples + delay_s
  let frame_pcm : FixedArray[Int32] = FixedArray::make(frame_s * channels, 0)
  let frames : Array[Bytes] = []
  let mut pos = 0
  while pos < encode_samples {
    for k = 0; k < frame_pcm.length(); k = k + 1 {
      frame_pcm[k] = 0
    }
    let avail = total_in_samples - pos
    let ncopy = if avail <= 0 {
      0
    } else if avail < frame_s {
      avail
    } else {
      frame_s
    }
    for s = 0; s < ncopy; s = s + 1 {
      let src_base = (pos + s) * channels
      let dst_base = s * channels
      for ch = 0; ch < channels; ch = ch + 1 {
        frame_pcm[dst_base + ch] = pcm[src_base + ch]
      }
    }
    frames.push(menc.encode_block_s16(frame_pcm, block_bytes))
    pos += frame_s
  }
  let total_coded_samples = if in_sr == sr {
    total_in_samples
  } else {
    (total_in_samples.to_int64() *
    sr.to_hz().to_int64() /
    in_sr.to_hz().to_int64()).to_int()
  }
  let header : Lc3Header = {
    frame_duration: dt,
    sample_rate: sr,
    bitrate: resolve_bitrate(dt, block_bytes),
    channels,
    total_samples: total_coded_samples,
    hrmode: false,
  }
  { header, frames, }
}

///|
/// Encode interleaved S24 PCM samples (`[-8388608, 8388607]`) into an in-memory `.lc3` container.
///
/// Appends codec delay compensation zeros so decoding with `decode_pcm_s24`
/// yields the exact time-aligned original sample count.
pub fn Lc3File::from_pcm_s24(
  dt : FrameDuration,
  sr : SampleRate,
  bitrate : Int32,
  channels : Int32,
  pcm : FixedArray[Int32],
  sr_pcm? : SampleRate,
) -> Lc3File raise Lc3Error {
  if channels < 1 || channels > LC3_MAX_CHANNELS {
    raise InvalidChannelCount(channels)
  }
  if pcm.length() % channels != 0 {
    raise InvalidContainer(
      "PCM sample count must be divisible by channel count",
    )
  }
  let in_sr = match sr_pcm {
    Some(s) => s
    None => sr
  }
  let menc = MultiChannelEncoder::new(dt, sr, channels, sr_pcm=in_sr)
  let frame_s = menc.frame_samples()
  let delay_s = menc.delay_samples()
  let block_bytes = frame_block_bytes(dt, channels, bitrate)
  let total_in_samples = pcm.length() / channels
  let encode_samples = total_in_samples + delay_s
  let frame_pcm : FixedArray[Int32] = FixedArray::make(frame_s * channels, 0)
  let frames : Array[Bytes] = []
  let mut pos = 0
  while pos < encode_samples {
    for k = 0; k < frame_pcm.length(); k = k + 1 {
      frame_pcm[k] = 0
    }
    let avail = total_in_samples - pos
    let ncopy = if avail <= 0 {
      0
    } else if avail < frame_s {
      avail
    } else {
      frame_s
    }
    for s = 0; s < ncopy; s = s + 1 {
      let src_base = (pos + s) * channels
      let dst_base = s * channels
      for ch = 0; ch < channels; ch = ch + 1 {
        frame_pcm[dst_base + ch] = pcm[src_base + ch]
      }
    }
    frames.push(menc.encode_block_s24(frame_pcm, block_bytes))
    pos += frame_s
  }
  let total_coded_samples = if in_sr == sr {
    total_in_samples
  } else {
    (total_in_samples.to_int64() *
    sr.to_hz().to_int64() /
    in_sr.to_hz().to_int64()).to_int()
  }
  let header : Lc3Header = {
    frame_duration: dt,
    sample_rate: sr,
    bitrate: resolve_bitrate(dt, block_bytes),
    channels,
    total_samples: total_coded_samples,
    hrmode: false,
  }
  { header, frames, }
}

///|
/// Encode interleaved normalized floating-point PCM samples (`[-1.0, 1.0]`)
/// into an in-memory `.lc3` container with codec delay compensation.
pub fn Lc3File::from_pcm_f64(
  dt : FrameDuration,
  sr : SampleRate,
  bitrate : Int32,
  channels : Int32,
  pcm : FixedArray[Double],
  sr_pcm? : SampleRate,
) -> Lc3File raise Lc3Error {
  if channels < 1 || channels > LC3_MAX_CHANNELS {
    raise InvalidChannelCount(channels)
  }
  if pcm.length() % channels != 0 {
    raise InvalidContainer(
      "PCM sample count must be divisible by channel count",
    )
  }
  let in_sr = match sr_pcm {
    Some(s) => s
    None => sr
  }
  let menc = MultiChannelEncoder::new(dt, sr, channels, sr_pcm=in_sr)
  let frame_s = menc.frame_samples()
  let delay_s = menc.delay_samples()
  let block_bytes = frame_block_bytes(dt, channels, bitrate)
  let total_in_samples = pcm.length() / channels
  let encode_samples = total_in_samples + delay_s
  let frame_pcm : FixedArray[Double] = FixedArray::make(frame_s * channels, 0.0)
  let frames : Array[Bytes] = []
  let mut pos = 0
  while pos < encode_samples {
    for k = 0; k < frame_pcm.length(); k = k + 1 {
      frame_pcm[k] = 0.0
    }
    let avail = total_in_samples - pos
    let ncopy = if avail <= 0 {
      0
    } else if avail < frame_s {
      avail
    } else {
      frame_s
    }
    for s = 0; s < ncopy; s = s + 1 {
      let src_base = (pos + s) * channels
      let dst_base = s * channels
      for ch = 0; ch < channels; ch = ch + 1 {
        frame_pcm[dst_base + ch] = pcm[src_base + ch]
      }
    }
    frames.push(menc.encode_block_f64(frame_pcm, block_bytes))
    pos += frame_s
  }
  let total_coded_samples = if in_sr == sr {
    total_in_samples
  } else {
    (total_in_samples.to_int64() *
    sr.to_hz().to_int64() /
    in_sr.to_hz().to_int64()).to_int()
  }
  let header : Lc3Header = {
    frame_duration: dt,
    sample_rate: sr,
    bitrate: resolve_bitrate(dt, block_bytes),
    channels,
    total_samples: total_coded_samples,
    hrmode: false,
  }
  { header, frames, }
}

///|
/// Encode a RIFF/WAVE byte buffer (16-bit PCM, 24-bit PCM, or 32/64-bit IEEE float)
/// into an `Lc3File` container at native bit-depth precision.
///
/// `sr` optionally specifies a lower coded sample rate (`sr <= input_wav_sr`)
/// to enable encoder downsampling; when omitted, the WAV sample rate is used directly.
pub fn Lc3File::from_wav(
  wav_bytes : Bytes,
  dt : FrameDuration,
  bitrate : Int32,
  sr? : SampleRate,
) -> Lc3File raise Lc3Error {
  match parse_wav_any(wav_bytes) {
    Pcm16(wav) => {
      let in_sr = SampleRate::from_hz(wav.sample_rate)
      let target_sr = match sr {
        Some(s) => s
        None => in_sr
      }
      Lc3File::from_pcm_s16(
        dt,
        target_sr,
        bitrate,
        wav.channels,
        wav.samples,
        sr_pcm=in_sr,
      )
    }
    Pcm24(wav) => {
      let in_sr = SampleRate::from_hz(wav.sample_rate)
      let target_sr = match sr {
        Some(s) => s
        None => in_sr
      }
      Lc3File::from_pcm_s24(
        dt,
        target_sr,
        bitrate,
        wav.channels,
        wav.samples,
        sr_pcm=in_sr,
      )
    }
    Float(wav) => {
      let in_sr = SampleRate::from_hz(wav.sample_rate)
      let target_sr = match sr {
        Some(s) => s
        None => in_sr
      }
      Lc3File::from_pcm_f64(
        dt,
        target_sr,
        bitrate,
        wav.channels,
        wav.samples,
        sr_pcm=in_sr,
      )
    }
  }
}

///|
/// Encode any RIFF/WAVE buffer (16-bit PCM, 24-bit PCM, or 32/64-bit IEEE float)
/// at **any positive sample rate** (including `44100 Hz`, `22050 Hz`, `11025 Hz`,
/// `88200 Hz`, `96000 Hz`, as well as native LC3 rates) into an `Lc3File`.
///
/// Non-LC3 sample rates (or rates below `sr`) are automatically converted to the
/// target LC3 sample rate via the Blackman-Harris windowed-sinc polyphase resampler.
///
/// # Example
/// ```mbt check
/// test {
///   let wav = @moon_bluetooth_lc3_codec.encode_wav_s16(
///     FixedArray::make(441, 0),
///     44100,
///     1,
///   )
///   let lc3 = @moon_bluetooth_lc3_codec.Lc3File::from_wav_auto(wav, Dt10m, 64000)
///   let raw = lc3.to_bytes()
///   let magic = raw[0].to_int() | (raw[1].to_int() << 8)
///   assert_eq(magic, @moon_bluetooth_lc3_codec.LC3_FILE_MAGIC)
/// }
/// ```
pub fn Lc3File::from_wav_auto(
  wav_bytes : Bytes,
  dt : FrameDuration,
  bitrate : Int32,
  sr? : SampleRate,
) -> Lc3File raise Lc3Error {
  match parse_wav_any(wav_bytes) {
    Pcm16(wav) => {
      let target_sr = match sr {
        Some(s) => s
        None => nearest_lc3_sample_rate(wav.sample_rate)
      }
      match try_exact_lc3_rate(wav.sample_rate) {
        Some(in_sr) if in_sr.index() >= target_sr.index() =>
          Lc3File::from_pcm_s16(
            dt,
            target_sr,
            bitrate,
            wav.channels,
            wav.samples,
            sr_pcm=in_sr,
          )
        _ => {
          let norm : FixedArray[Double] = FixedArray::makei(
            wav.samples.length(),
            fn(i) { wav.samples[i].to_double() / 32768.0 },
          )
          let resampled = resample_pcm_f64(
            norm,
            wav.channels,
            wav.sample_rate,
            target_sr.to_hz(),
          )
          Lc3File::from_pcm_f64(dt, target_sr, bitrate, wav.channels, resampled)
        }
      }
    }
    Pcm24(wav) => {
      let target_sr = match sr {
        Some(s) => s
        None => nearest_lc3_sample_rate(wav.sample_rate)
      }
      match try_exact_lc3_rate(wav.sample_rate) {
        Some(in_sr) if in_sr.index() >= target_sr.index() =>
          Lc3File::from_pcm_s24(
            dt,
            target_sr,
            bitrate,
            wav.channels,
            wav.samples,
            sr_pcm=in_sr,
          )
        _ => {
          let norm : FixedArray[Double] = FixedArray::makei(
            wav.samples.length(),
            fn(i) { wav.samples[i].to_double() / 8388608.0 },
          )
          let resampled = resample_pcm_f64(
            norm,
            wav.channels,
            wav.sample_rate,
            target_sr.to_hz(),
          )
          Lc3File::from_pcm_f64(dt, target_sr, bitrate, wav.channels, resampled)
        }
      }
    }
    Float(wav) => {
      let target_sr = match sr {
        Some(s) => s
        None => nearest_lc3_sample_rate(wav.sample_rate)
      }
      match try_exact_lc3_rate(wav.sample_rate) {
        Some(in_sr) if in_sr.index() >= target_sr.index() =>
          Lc3File::from_pcm_f64(
            dt,
            target_sr,
            bitrate,
            wav.channels,
            wav.samples,
            sr_pcm=in_sr,
          )
        _ => {
          let resampled = resample_pcm_f64(
            wav.samples,
            wav.channels,
            wav.sample_rate,
            target_sr.to_hz(),
          )
          Lc3File::from_pcm_f64(dt, target_sr, bitrate, wav.channels, resampled)
        }
      }
    }
  }
}

///|
/// Serialize this `Lc3File` container to standard `0xCC1C` `.lc3` binary format.
pub fn Lc3File::to_bytes(self : Lc3File) -> Bytes {
  let hdr = self.header
  let mut total_len = 18
  for i = 0; i < self.frames.length(); i = i + 1 {
    total_len += 2 + self.frames[i].length()
  }
  let out : FixedArray[Byte] = FixedArray::make(total_len, b'\x00')
  write_u16_le(out, 0, LC3_FILE_MAGIC)
  write_u16_le(out, 2, 18)
  write_u16_le(out, 4, hdr.sample_rate.to_hz() / 100)
  write_u16_le(out, 6, hdr.bitrate / 100)
  write_u16_le(out, 8, hdr.channels)
  write_u16_le(out, 10, hdr.frame_duration.to_us() / 10)
  write_u16_le(out, 12, 0)
  write_u16_le(out, 14, hdr.total_samples & 0xFFFF)
  write_u16_le(out, 16, (hdr.total_samples >> 16) & 0xFFFF)
  let mut pos = 18
  for i = 0; i < self.frames.length(); i = i + 1 {
    let f = self.frames[i]
    let n = f.length()
    write_u16_le(out, pos, n)
    pos += 2
    for k = 0; k < n; k = k + 1 {
      out[pos + k] = f[k]
    }
    pos += n
  }
  Bytes::makei(total_len, fn(i) { out[i] })
}

///|
/// Decode all frames in this `.lc3` container into delay-compensated interleaved S16 PCM.
///
/// Returns `(pcm_samples, output_sample_rate_hz, plc_channel_count)`.
pub fn Lc3File::decode_pcm_s16(
  self : Lc3File,
  sr_pcm? : SampleRate,
) -> (FixedArray[Int32], Int32, Int32) raise Lc3Error {
  let hdr = self.header
  let out_sr = match sr_pcm {
    Some(s) => s
    None => hdr.sample_rate
  }
  let mdec = MultiChannelDecoder::new(
    hdr.frame_duration,
    hdr.sample_rate,
    hdr.channels,
    sr_pcm=out_sr,
  )
  let frame_s = mdec.frame_samples()
  let delay_s = mdec.delay_samples()
  let pcm_samples_64 = if out_sr == hdr.sample_rate {
    hdr.total_samples.to_int64()
  } else {
    hdr.total_samples.to_int64() *
    out_sr.to_hz().to_int64() /
    hdr.sample_rate.to_hz().to_int64()
  }
  if pcm_samples_64 < 0L ||
    pcm_samples_64 > (2147483647 - delay_s).to_int64() ||
    pcm_samples_64 * hdr.channels.to_int64() > 2147483647L {
    raise InvalidContainer("LC3 total_samples overflows buffer size")
  }
  let pcm_samples = pcm_samples_64.to_int()
  let encode_samples = pcm_samples + delay_s
  let out : FixedArray[Int32] = FixedArray::make(pcm_samples * hdr.channels, 0)
  let frame_pcm : FixedArray[Int32] = FixedArray::make(
    frame_s * hdr.channels,
    0,
  )
  let mut out_written = 0
  let mut plc_total = 0
  let mut i = 0
  while i * frame_s < encode_samples {
    if i < self.frames.length() && self.frames[i].length() > 0 {
      plc_total += mdec.decode_block_s16(self.frames[i], frame_pcm)
    } else {
      for k = 0; k < frame_pcm.length(); k = k + 1 {
        frame_pcm[k] = 0
      }
    }
    let pcm_offset = if i > 0 { 0 } else { encode_samples - pcm_samples }
    let avail = frame_s - pcm_offset
    let remain = encode_samples - i * frame_s - pcm_offset
    let nwrite = if avail < remain { avail } else { remain }
    for s = 0; s < nwrite; s = s + 1 {
      let src_base = (pcm_offset + s) * hdr.channels
      let dst_base = (out_written + s) * hdr.channels
      for ch = 0; ch < hdr.channels; ch = ch + 1 {
        out[dst_base + ch] = frame_pcm[src_base + ch]
      }
    }
    out_written += nwrite
    i += 1
  }
  (out, out_sr.to_hz(), plc_total)
}

///|
/// Decode all frames in this `.lc3` container into delay-compensated interleaved S24 PCM.
///
/// Returns `(pcm_samples, output_sample_rate_hz, plc_channel_count)`.
pub fn Lc3File::decode_pcm_s24(
  self : Lc3File,
  sr_pcm? : SampleRate,
) -> (FixedArray[Int32], Int32, Int32) raise Lc3Error {
  let hdr = self.header
  let out_sr = match sr_pcm {
    Some(s) => s
    None => hdr.sample_rate
  }
  let mdec = MultiChannelDecoder::new(
    hdr.frame_duration,
    hdr.sample_rate,
    hdr.channels,
    sr_pcm=out_sr,
  )
  let frame_s = mdec.frame_samples()
  let delay_s = mdec.delay_samples()
  let pcm_samples_64 = if out_sr == hdr.sample_rate {
    hdr.total_samples.to_int64()
  } else {
    hdr.total_samples.to_int64() *
    out_sr.to_hz().to_int64() /
    hdr.sample_rate.to_hz().to_int64()
  }
  if pcm_samples_64 < 0L ||
    pcm_samples_64 > (2147483647 - delay_s).to_int64() ||
    pcm_samples_64 * hdr.channels.to_int64() > 2147483647L {
    raise InvalidContainer("LC3 total_samples overflows buffer size")
  }
  let pcm_samples = pcm_samples_64.to_int()
  let encode_samples = pcm_samples + delay_s
  let out : FixedArray[Int32] = FixedArray::make(pcm_samples * hdr.channels, 0)
  let frame_pcm : FixedArray[Int32] = FixedArray::make(
    frame_s * hdr.channels,
    0,
  )
  let mut out_written = 0
  let mut plc_total = 0
  let mut i = 0
  while i * frame_s < encode_samples {
    if i < self.frames.length() && self.frames[i].length() > 0 {
      plc_total += mdec.decode_block_s24(self.frames[i], frame_pcm)
    } else {
      for k = 0; k < frame_pcm.length(); k = k + 1 {
        frame_pcm[k] = 0
      }
    }
    let pcm_offset = if i > 0 { 0 } else { encode_samples - pcm_samples }
    let avail = frame_s - pcm_offset
    let remain = encode_samples - i * frame_s - pcm_offset
    let nwrite = if avail < remain { avail } else { remain }
    for s = 0; s < nwrite; s = s + 1 {
      let src_base = (pcm_offset + s) * hdr.channels
      let dst_base = (out_written + s) * hdr.channels
      for ch = 0; ch < hdr.channels; ch = ch + 1 {
        out[dst_base + ch] = frame_pcm[src_base + ch]
      }
    }
    out_written += nwrite
    i += 1
  }
  (out, out_sr.to_hz(), plc_total)
}

///|
/// Decode all frames in this `.lc3` container into delay-compensated interleaved
/// normalized floating-point PCM (`[-1.0, 1.0]`).
///
/// Returns `(pcm_samples, output_sample_rate_hz, plc_channel_count)`.
pub fn Lc3File::decode_pcm_f64(
  self : Lc3File,
  sr_pcm? : SampleRate,
) -> (FixedArray[Double], Int32, Int32) raise Lc3Error {
  let hdr = self.header
  let out_sr = match sr_pcm {
    Some(s) => s
    None => hdr.sample_rate
  }
  let mdec = MultiChannelDecoder::new(
    hdr.frame_duration,
    hdr.sample_rate,
    hdr.channels,
    sr_pcm=out_sr,
  )
  let frame_s = mdec.frame_samples()
  let delay_s = mdec.delay_samples()
  let pcm_samples_64 = if out_sr == hdr.sample_rate {
    hdr.total_samples.to_int64()
  } else {
    hdr.total_samples.to_int64() *
    out_sr.to_hz().to_int64() /
    hdr.sample_rate.to_hz().to_int64()
  }
  if pcm_samples_64 < 0L ||
    pcm_samples_64 > (2147483647 - delay_s).to_int64() ||
    pcm_samples_64 * hdr.channels.to_int64() > 2147483647L {
    raise InvalidContainer("LC3 total_samples overflows buffer size")
  }
  let pcm_samples = pcm_samples_64.to_int()
  let encode_samples = pcm_samples + delay_s
  let out : FixedArray[Double] = FixedArray::make(
    pcm_samples * hdr.channels,
    0.0,
  )
  let frame_pcm : FixedArray[Double] = FixedArray::make(
    frame_s * hdr.channels,
    0.0,
  )
  let mut out_written = 0
  let mut plc_total = 0
  let mut i = 0
  while i * frame_s < encode_samples {
    if i < self.frames.length() && self.frames[i].length() > 0 {
      plc_total += mdec.decode_block_f64(self.frames[i], frame_pcm)
    } else {
      for k = 0; k < frame_pcm.length(); k = k + 1 {
        frame_pcm[k] = 0.0
      }
    }
    let pcm_offset = if i > 0 { 0 } else { encode_samples - pcm_samples }
    let avail = frame_s - pcm_offset
    let remain = encode_samples - i * frame_s - pcm_offset
    let nwrite = if avail < remain { avail } else { remain }
    for s = 0; s < nwrite; s = s + 1 {
      let src_base = (pcm_offset + s) * hdr.channels
      let dst_base = (out_written + s) * hdr.channels
      for ch = 0; ch < hdr.channels; ch = ch + 1 {
        out[dst_base + ch] = frame_pcm[src_base + ch]
      }
    }
    out_written += nwrite
    i += 1
  }
  (out, out_sr.to_hz(), plc_total)
}

///|
/// Decode this `.lc3` file directly into a standard 16-bit PCM RIFF/WAVE byte buffer.
pub fn Lc3File::decode_to_wav(
  self : Lc3File,
  sr_pcm? : SampleRate,
) -> Bytes raise Lc3Error {
  let (pcm, out_hz, _plc) = match sr_pcm {
    Some(s) => self.decode_pcm_s16(sr_pcm=s)
    None => self.decode_pcm_s16()
  }
  encode_wav_s16(pcm, out_hz, self.header.channels)
}

///|
/// Decode this `.lc3` file directly into a packed 24-bit PCM (`S24_3LE`) RIFF/WAVE byte buffer.
pub fn Lc3File::decode_to_wav_s24(
  self : Lc3File,
  sr_pcm? : SampleRate,
) -> Bytes raise Lc3Error {
  let (pcm, out_hz, _plc) = match sr_pcm {
    Some(s) => self.decode_pcm_s24(sr_pcm=s)
    None => self.decode_pcm_s24()
  }
  encode_wav_s24(pcm, out_hz, self.header.channels)
}

///|
/// Decode this `.lc3` file directly into a 32-bit IEEE float (`0x0003`) RIFF/WAVE byte buffer.
pub fn Lc3File::decode_to_wav_f32(
  self : Lc3File,
  sr_pcm? : SampleRate,
) -> Bytes raise Lc3Error {
  let (pcm, out_hz, _plc) = match sr_pcm {
    Some(s) => self.decode_pcm_f64(sr_pcm=s)
    None => self.decode_pcm_f64()
  }
  encode_wav_f32(pcm, out_hz, self.header.channels)
}

///|
/// Decode this `.lc3` file into a RIFF/WAVE buffer at **any positive output sample rate**
/// (e.g. `44100 Hz` or `48000 Hz`) and target `bit_depth` (`16`, `24`, or `32` for IEEE float).
pub fn Lc3File::decode_to_wav_rate(
  self : Lc3File,
  out_rate_hz : Int32,
  bit_depth~ : Int32 = 16,
) -> Bytes raise Lc3Error {
  self.decode_to_wav_rate_with_plc(out_rate_hz, bit_depth~).0
}

///|
/// Decode to WAV and return the number of concealed channel-frames in the
/// same pass. A stereo block with one damaged channel counts as one.
///
/// ```mbt check
/// test {
///   let file = @moon_bluetooth_lc3_codec.Lc3File::from_pcm_s16(
///     Dt10m,
///     Sr16k,
///     32000,
///     1,
///     FixedArray::make(160, 0),
///   )
///   let (_, count) = file.decode_to_wav_rate_with_plc(44100, bit_depth=24)
///   assert_eq(count, 0)
/// }
/// ```
pub fn Lc3File::decode_to_wav_rate_with_plc(
  self : Lc3File,
  out_rate_hz : Int32,
  bit_depth~ : Int32 = 16,
) -> (Bytes, Int32) raise Lc3Error {
  if out_rate_hz <= 0 {
    raise InvalidSampleRate(out_rate_hz)
  }
  if bit_depth != 16 && bit_depth != 24 && bit_depth != 32 {
    raise InvalidContainer(
      "Lc3File::decode_to_wav_rate: bit_depth must be 16, 24, or 32",
    )
  }
  match try_exact_lc3_rate(out_rate_hz) {
    Some(out_sr) if out_sr.index() >= self.header.sample_rate.index() =>
      match bit_depth {
        16 => {
          let (pcm, hz, plc) = self.decode_pcm_s16(sr_pcm=out_sr)
          (encode_wav_s16(pcm, hz, self.header.channels), plc)
        }
        24 => {
          let (pcm, hz, plc) = self.decode_pcm_s24(sr_pcm=out_sr)
          (encode_wav_s24(pcm, hz, self.header.channels), plc)
        }
        _ => {
          let (pcm, hz, plc) = self.decode_pcm_f64(sr_pcm=out_sr)
          (encode_wav_f32(pcm, hz, self.header.channels), plc)
        }
      }
    _ => {
      let (pcm_f, src_hz, plc) = self.decode_pcm_f64()
      let resampled = resample_pcm_f64(
        pcm_f,
        self.header.channels,
        src_hz,
        out_rate_hz,
      )
      let ch = self.header.channels
      let wav = match bit_depth {
        16 => {
          let s16 : FixedArray[Int32] = FixedArray::makei(resampled.length(), fn(
            i,
          ) {
            let v = resampled[i] * 32768.0
            let r = if v >= 0.0 {
              (v + 0.5).to_int()
            } else {
              (v - 0.5).to_int()
            }
            sat16(r)
          })
          encode_wav_s16(s16, out_rate_hz, ch)
        }
        24 => {
          let s24 : FixedArray[Int32] = FixedArray::makei(resampled.length(), fn(
            i,
          ) {
            let v = resampled[i] * 8388608.0
            let r = if v >= 0.0 {
              (v + 0.5).to_int()
            } else {
              (v - 0.5).to_int()
            }
            sat24(r)
          })
          encode_wav_s24(s24, out_rate_hz, ch)
        }
        _ => encode_wav_f32(resampled, out_rate_hz, ch)
      }
      (wav, plc)
    }
  }
}
