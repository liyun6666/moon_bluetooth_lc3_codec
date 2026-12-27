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
// Ported and adapted to MoonBit from google/liblc3 (src/lc3.c).

///|
/// Top-level LC3 single-channel and multi-channel encoder contexts.

///|
fn temporal_history_samples(sr : SampleRate) -> Int32 {
  ns_2m5_table[sr.index()] >> 1
}

///|
/// Stateful single-channel LC3 encoder context.
///
/// Retains attack detection state, LTPF pitch analysis buffers, spectral bit
/// reservoir smoothing, temporal lookback samples, and MDCT window delay state
/// across consecutive frames.
struct Encoder {
  dt : FrameDuration
  sr : SampleRate
  sr_pcm : SampleRate
  mut ltpf_bypass : Bool
  attdet : AttDetState
  ltpf : LtpfAnalysis
  spec : SpecAnalysis
  mdct_buf : MdctScratch
  sns_buf : SnsEncScratch
  tns_buf : TnsEncScratch
  eb_buf : FixedArray[Double]
  bits_buf : BitWriter
  xt_off : Int32
  xs_off : Int32
  xd_off : Int32
  xt : FixedArray[Int32]
  x : FixedArray[Double]
}

///|
/// Create a new single-channel LC3 encoder.
///
/// `sr_pcm` optionally enables input downsampling from a higher supported PCM
/// rate (`sr_pcm >= sr`).
///
/// # Example
/// ```mbt check
/// test {
///   let enc = @moon_bluetooth_lc3_codec.Encoder::new(Dt10m, Sr16k)
///   let pcm = FixedArray::make(enc.frame_samples(), 0)
///   let frame = enc.encode_s16(pcm, 40)
///   assert_eq(frame.length(), 40)
/// }
/// ```
pub fn Encoder::new(
  dt : FrameDuration,
  sr : SampleRate,
  sr_pcm? : SampleRate,
) -> Encoder raise Lc3Error {
  let in_sr = match sr_pcm {
    Some(s) => s
    None => sr
  }
  if sr.index() > in_sr.index() {
    raise InvalidUpsampleRate(sr.to_hz(), in_sr.to_hz())
  }
  let ns = frame_samples(dt, in_sr)
  let nt = temporal_history_samples(in_sr)
  let nd = mdct_delay_samples(dt, in_sr)
  {
    dt,
    sr,
    sr_pcm: in_sr,
    ltpf_bypass: false,
    attdet: AttDetState::new(),
    ltpf: LtpfAnalysis::new(),
    spec: SpecAnalysis::new(),
    mdct_buf: MdctScratch::new(ns),
    sns_buf: SnsEncScratch::new(),
    tns_buf: TnsEncScratch::new(),
    eb_buf: FixedArray::make(LC3_MAX_BANDS, 0.0),
    bits_buf: BitWriter::new(LC3_MAX_FRAME_BYTES),
    xt_off: nt,
    xs_off: 0,
    xd_off: ns,
    xt: FixedArray::make(nt + ns, 0),
    x: FixedArray::make(ns + nd, 0.0),
  }
}

///|
/// Disable Long-Term Postfilter (LTPF) signalling in encoded frames.
pub fn Encoder::disable_ltpf(self : Encoder) -> Unit {
  self.ltpf_bypass = true
}

///|
/// Number of input PCM samples consumed per encoded frame.
pub fn Encoder::frame_samples(self : Encoder) -> Int32 {
  frame_samples(self.dt, self.sr_pcm)
}

///|
/// Algorithmic codec delay in input PCM samples.
pub fn Encoder::delay_samples(self : Encoder) -> Int32 {
  delay_samples(self.dt, self.sr_pcm)
}

///|
/// Coded stream sample rate.
pub fn Encoder::sample_rate(self : Encoder) -> SampleRate {
  self.sr
}

///|
/// Input PCM sample rate (equals `sample_rate()` unless downsampling is active).
pub fn Encoder::pcm_sample_rate(self : Encoder) -> SampleRate {
  self.sr_pcm
}

///|
/// Frame duration configured for this encoder.
pub fn Encoder::frame_duration(self : Encoder) -> FrameDuration {
  self.dt
}

///|
fn Encoder::load_s16(
  self : Encoder,
  pcm : FixedArray[Int32],
  offset : Int32,
  stride : Int32,
) -> Unit {
  let ns = frame_samples(self.dt, self.sr_pcm)
  let mut pos = offset
  for i = 0; i < ns; i = i + 1 {
    let s = sat16(pcm[pos])
    self.xt[self.xt_off + i] = s
    self.x[self.xs_off + i] = s.to_double()
    pos += stride
  }
}

///|
fn Encoder::load_s24(
  self : Encoder,
  pcm : FixedArray[Int32],
  offset : Int32,
  stride : Int32,
) -> Unit {
  let ns = frame_samples(self.dt, self.sr_pcm)
  let mut pos = offset
  for i = 0; i < ns; i = i + 1 {
    let s = sat24(pcm[pos])
    self.xt[self.xt_off + i] = s >> 8
    self.x[self.xs_off + i] = s.to_double() / 256.0
    pos += stride
  }
}

///|
fn Encoder::load_f64(
  self : Encoder,
  pcm : FixedArray[Double],
  offset : Int32,
  stride : Int32,
) -> Unit {
  let ns = frame_samples(self.dt, self.sr_pcm)
  let mut pos = offset
  for i = 0; i < ns; i = i + 1 {
    let raw = pcm[pos]
    let clamped = if raw.is_nan() {
      0.0
    } else if raw < -1.0 {
      -1.0
    } else if raw > 1.0 {
      1.0
    } else {
      raw
    }
    let scaled = clamped * 32768.0
    self.x[self.xs_off + i] = if scaled > 32767.0 { 32767.0 } else { scaled }
    self.xt[self.xt_off + i] = sat16(scaled.to_int())
    pos += stride
  }
}

///|
fn Encoder::encode_core(self : Encoder, nbytes : Int32) -> Bytes raise Lc3Error {
  if nbytes < LC3_MIN_FRAME_BYTES || nbytes > LC3_MAX_FRAME_BYTES {
    raise InvalidFrameBytes(nbytes)
  }
  let ns = frame_samples(self.dt, self.sr_pcm)
  let nt = temporal_history_samples(self.sr_pcm)
  // Temporal analysis
  let att = attdet_run(
    self.dt,
    self.sr_pcm,
    nbytes,
    self.attdet,
    self.xt,
    self.xt_off,
  )
  let (pitch_present, ltpf_data) = if self.ltpf_bypass {
    (false, { active: false, pitch_index: 0, })
  } else {
    ltpf_analyze(self.dt, self.sr_pcm, self.ltpf, self.xt, self.xt_off)
  }
  for i = 0; i < nt; i = i + 1 {
    self.xt[i] = self.xt[self.xt_off + ns - nt + i]
  }
  // Spectral analysis
  let eb = self.eb_buf
  for i = 0; i < LC3_MAX_BANDS; i = i + 1 {
    eb[i] = 0.0
  }
  mdct_forward_scratch(
    self.dt,
    self.sr_pcm,
    self.sr,
    self.x,
    self.xs_off,
    self.x,
    self.xd_off,
    self.x,
    self.xs_off,
    self.mdct_buf,
  )
  let nn_flag = energy_compute(self.dt, self.sr, self.x, self.xs_off, eb)
  let ltpf_final : LtpfData = if nn_flag || self.ltpf_bypass {
    { active: false, pitch_index: ltpf_data.pitch_index, }
  } else {
    ltpf_data
  }
  let bw = bwdet_run(self.dt, self.sr, eb)
  let sns = sns_analyze_scratch(
    self.dt,
    self.sr,
    eb,
    att,
    self.x,
    self.xs_off,
    self.x,
    self.xs_off,
    self.sns_buf,
  )
  let tns = tns_analyze_scratch(
    self.dt,
    bw,
    nn_flag,
    nbytes,
    self.x,
    self.xs_off,
    self.tns_buf,
  )
  let spec = spec_analyze(
    self.dt,
    self.sr,
    nbytes,
    pitch_present,
    tns,
    self.spec,
    self.x,
    self.xs_off,
  )
  // Bitstream packing
  let bits = self.bits_buf
  bits.reset(nbytes)
  bwdet_put_bw(bits, self.sr, bw)
  spec_put_side(bits, self.dt, self.sr, spec)
  tns_put_data(bits, tns)
  bits.put_bit(if pitch_present { 1 } else { 0 })
  sns_put_data(bits, sns)
  if pitch_present {
    ltpf_put_data(bits, ltpf_final)
  }
  spec_encode(bits, self.dt, self.sr, bw, nbytes, spec, self.x, self.xs_off)
  bits.flush()
  bits.to_bytes()
}

///|
/// Encode one frame of signed 16-bit PCM samples (`[-32768, 32767]`) into `nbytes` bytes.
pub fn Encoder::encode_s16(
  self : Encoder,
  pcm : FixedArray[Int32],
  nbytes : Int32,
  offset~ : Int32 = 0,
  stride~ : Int32 = 1,
) -> Bytes raise Lc3Error {
  if nbytes < LC3_MIN_FRAME_BYTES || nbytes > LC3_MAX_FRAME_BYTES {
    raise InvalidFrameBytes(nbytes)
  }
  check_pcm_bounds(
    pcm.length(),
    self.frame_samples(),
    offset,
    stride,
    "Encoder::encode_s16",
  )
  self.load_s16(pcm, offset, stride)
  self.encode_core(nbytes)
}

///|
/// Encode one frame of signed 24-bit PCM samples (`[-8388608, 8388607]`) into `nbytes` bytes.
pub fn Encoder::encode_s24(
  self : Encoder,
  pcm : FixedArray[Int32],
  nbytes : Int32,
  offset~ : Int32 = 0,
  stride~ : Int32 = 1,
) -> Bytes raise Lc3Error {
  if nbytes < LC3_MIN_FRAME_BYTES || nbytes > LC3_MAX_FRAME_BYTES {
    raise InvalidFrameBytes(nbytes)
  }
  check_pcm_bounds(
    pcm.length(),
    self.frame_samples(),
    offset,
    stride,
    "Encoder::encode_s24",
  )
  self.load_s24(pcm, offset, stride)
  self.encode_core(nbytes)
}

///|
/// Encode one frame of normalized floating-point PCM samples (`[-1.0, 1.0]`) into `nbytes` bytes.
pub fn Encoder::encode_f64(
  self : Encoder,
  pcm : FixedArray[Double],
  nbytes : Int32,
  offset~ : Int32 = 0,
  stride~ : Int32 = 1,
) -> Bytes raise Lc3Error {
  if nbytes < LC3_MIN_FRAME_BYTES || nbytes > LC3_MAX_FRAME_BYTES {
    raise InvalidFrameBytes(nbytes)
  }
  check_pcm_bounds(
    pcm.length(),
    self.frame_samples(),
    offset,
    stride,
    "Encoder::encode_f64",
  )
  self.load_f64(pcm, offset, stride)
  self.encode_core(nbytes)
}

///|
/// Multi-channel interleaved LC3 encoder (1 to 8 channels).
struct MultiChannelEncoder {
  channels : Int32
  encoders : FixedArray[Encoder]
}

///|
/// Create a multi-channel LC3 encoder for 1..8 interleaved channels.
pub fn MultiChannelEncoder::new(
  dt : FrameDuration,
  sr : SampleRate,
  channels : Int32,
  sr_pcm? : SampleRate,
) -> MultiChannelEncoder raise Lc3Error {
  if channels < 1 || channels > LC3_MAX_CHANNELS {
    raise InvalidChannelCount(channels)
  }
  let arr : Array[Encoder] = []
  for _i = 0; _i < channels; _i = _i + 1 {
    match sr_pcm {
      Some(s) => arr.push(Encoder::new(dt, sr, sr_pcm=s))
      None => arr.push(Encoder::new(dt, sr))
    }
  }
  { channels, encoders: FixedArray::from_array(arr), }
}

///|
/// Disable LTPF signalling on all channels in this multi-channel encoder.
pub fn MultiChannelEncoder::disable_ltpf(self : MultiChannelEncoder) -> Unit {
  for i = 0; i < self.channels; i = i + 1 {
    self.encoders[i].disable_ltpf()
  }
}

///|
/// Number of channels managed by this encoder.
pub fn MultiChannelEncoder::channels(self : MultiChannelEncoder) -> Int32 {
  self.channels
}

///|
/// Number of input PCM samples per channel consumed per frame.
pub fn MultiChannelEncoder::frame_samples(self : MultiChannelEncoder) -> Int32 {
  self.encoders[0].frame_samples()
}

///|
/// Algorithmic delay in input PCM samples per channel.
pub fn MultiChannelEncoder::delay_samples(self : MultiChannelEncoder) -> Int32 {
  self.encoders[0].delay_samples()
}

///|
/// Coded stream sample rate configured for this multi-channel encoder.
pub fn MultiChannelEncoder::sample_rate(
  self : MultiChannelEncoder,
) -> SampleRate {
  self.encoders[0].sample_rate()
}

///|
/// Input PCM sample rate (equals `sample_rate()` unless downsampling is active).
pub fn MultiChannelEncoder::pcm_sample_rate(
  self : MultiChannelEncoder,
) -> SampleRate {
  self.encoders[0].pcm_sample_rate()
}

///|
/// Frame duration configured for this multi-channel encoder.
pub fn MultiChannelEncoder::frame_duration(
  self : MultiChannelEncoder,
) -> FrameDuration {
  self.encoders[0].frame_duration()
}

///|
/// Encode one interleaved S16 PCM frame into a concatenated `block_bytes`-byte frame block.
pub fn MultiChannelEncoder::encode_block_s16(
  self : MultiChannelEncoder,
  pcm : FixedArray[Int32],
  block_bytes : Int32,
) -> Bytes raise Lc3Error {
  if block_bytes < self.channels * LC3_MIN_FRAME_BYTES ||
    block_bytes > self.channels * LC3_MAX_FRAME_BYTES {
    raise InvalidFrameBytes(block_bytes)
  }
  check_pcm_bounds(
    pcm.length(),
    self.frame_samples(),
    self.channels - 1,
    self.channels,
    "MultiChannelEncoder::encode_block_s16",
  )
  let out : FixedArray[Byte] = FixedArray::make(block_bytes, b'\x00')
  let mut off = 0
  for ich = 0; ich < self.channels; ich = ich + 1 {
    let fbytes = block_bytes / self.channels +
      (if ich < block_bytes % self.channels { 1 } else { 0 })
    let frame = self.encoders[ich].encode_s16(
      pcm,
      fbytes,
      offset=ich,
      stride=self.channels,
    )
    for k = 0; k < fbytes; k = k + 1 {
      out[off + k] = frame[k]
    }
    off += fbytes
  }
  Bytes::makei(block_bytes, fn(i) { out[i] })
}

///|
/// Encode one interleaved S24 PCM frame (`[-8388608, 8388607]`) into a concatenated `block_bytes`-byte frame block.
pub fn MultiChannelEncoder::encode_block_s24(
  self : MultiChannelEncoder,
  pcm : FixedArray[Int32],
  block_bytes : Int32,
) -> Bytes raise Lc3Error {
  if block_bytes < self.channels * LC3_MIN_FRAME_BYTES ||
    block_bytes > self.channels * LC3_MAX_FRAME_BYTES {
    raise InvalidFrameBytes(block_bytes)
  }
  check_pcm_bounds(
    pcm.length(),
    self.frame_samples(),
    self.channels - 1,
    self.channels,
    "MultiChannelEncoder::encode_block_s24",
  )
  let out : FixedArray[Byte] = FixedArray::make(block_bytes, b'\x00')
  let mut off = 0
  for ich = 0; ich < self.channels; ich = ich + 1 {
    let fbytes = block_bytes / self.channels +
      (if ich < block_bytes % self.channels { 1 } else { 0 })
    let frame = self.encoders[ich].encode_s24(
      pcm,
      fbytes,
      offset=ich,
      stride=self.channels,
    )
    for k = 0; k < fbytes; k = k + 1 {
      out[off + k] = frame[k]
    }
    off += fbytes
  }
  Bytes::makei(block_bytes, fn(i) { out[i] })
}

///|
/// Encode one interleaved normalized float PCM frame (`[-1.0, 1.0]`) into a concatenated `block_bytes`-byte frame block.
pub fn MultiChannelEncoder::encode_block_f64(
  self : MultiChannelEncoder,
  pcm : FixedArray[Double],
  block_bytes : Int32,
) -> Bytes raise Lc3Error {
  if block_bytes < self.channels * LC3_MIN_FRAME_BYTES ||
    block_bytes > self.channels * LC3_MAX_FRAME_BYTES {
    raise InvalidFrameBytes(block_bytes)
  }
  check_pcm_bounds(
    pcm.length(),
    self.frame_samples(),
    self.channels - 1,
    self.channels,
    "MultiChannelEncoder::encode_block_f64",
  )
  let out : FixedArray[Byte] = FixedArray::make(block_bytes, b'\x00')
  let mut off = 0
  for ich = 0; ich < self.channels; ich = ich + 1 {
    let fbytes = block_bytes / self.channels +
      (if ich < block_bytes % self.channels { 1 } else { 0 })
    let frame = self.encoders[ich].encode_f64(
      pcm,
      fbytes,
      offset=ich,
      stride=self.channels,
    )
    for k = 0; k < fbytes; k = k + 1 {
      out[off + k] = frame[k]
    }
    off += fbytes
  }
  Bytes::makei(block_bytes, fn(i) { out[i] })
}
