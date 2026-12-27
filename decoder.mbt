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
/// Top-level LC3 single-channel and multi-channel decoder contexts.

///|
priv struct SideData {
  bw : Bandwidth
  pitch_present : Bool
  ltpf : LtpfData
  sns : SnsData
  tns : TnsData
}

///|
/// Stateful single-channel LC3 decoder context.
///
/// Retains IMDCT overlap-add memory, LTPF circular pitch history, and PLC state
/// across consecutive frames.
struct Decoder {
  dt : FrameDuration
  sr : SampleRate
  sr_pcm : SampleRate
  ltpf : LtpfSynthesis
  plc : PlcState
  mdct_buf : MdctScratch
  sns_buf : SnsDecScratch
  tns_rc : FixedArray[Double]
  xh_off : Int32
  mut xs_off : Int32
  xd_off : Int32
  xg_off : Int32
  x : FixedArray[Double]
}

///|
/// Create a new single-channel LC3 decoder.
///
/// `sr_pcm` optionally upsamples decoded PCM output to a higher supported rate
/// (`sr_pcm >= sr`).
///
/// # Example
/// ```mbt check
/// test {
///   let dec = @moon_bluetooth_lc3_codec.Decoder::new(Dt10m, Sr16k)
///   let out = FixedArray::make(dec.frame_samples(), 0)
///   assert_eq(dec.decode_plc_s16(out), PlcConcealed)
/// }
/// ```
pub fn Decoder::new(
  dt : FrameDuration,
  sr : SampleRate,
  sr_pcm? : SampleRate,
) -> Decoder raise Lc3Error {
  let out_sr = match sr_pcm {
    Some(s) => s
    None => sr
  }
  if sr.index() > out_sr.index() {
    raise InvalidUpsampleRate(sr.to_hz(), out_sr.to_hz())
  }
  let nh = history_samples(dt, out_sr)
  let ns = frame_samples(dt, out_sr)
  let nd = mdct_delay_samples(dt, out_sr)
  let total = nh + ns + nd + ns
  {
    dt,
    sr,
    sr_pcm: out_sr,
    ltpf: LtpfSynthesis::new(),
    plc: PlcState::new(),
    mdct_buf: MdctScratch::new(ns),
    sns_buf: SnsDecScratch::new(),
    tns_rc: FixedArray::make(16, 0.0),
    xh_off: 0,
    xs_off: nh,
    xd_off: nh + ns,
    xg_off: nh + ns + nd,
    x: FixedArray::make(total, 0.0),
  }
}

///|
/// Number of output PCM samples produced per decoded frame.
pub fn Decoder::frame_samples(self : Decoder) -> Int32 {
  frame_samples(self.dt, self.sr_pcm)
}

///|
/// Algorithmic codec delay in output PCM samples.
pub fn Decoder::delay_samples(self : Decoder) -> Int32 {
  delay_samples(self.dt, self.sr_pcm)
}

///|
/// Coded stream sample rate.
pub fn Decoder::sample_rate(self : Decoder) -> SampleRate {
  self.sr
}

///|
/// Output PCM sample rate (equals `sample_rate()` unless upsampling is active).
pub fn Decoder::pcm_sample_rate(self : Decoder) -> SampleRate {
  self.sr_pcm
}

///|
/// Frame duration configured for this decoder.
pub fn Decoder::frame_duration(self : Decoder) -> FrameDuration {
  self.dt
}

///|
fn Decoder::decode_bitstream(
  self : Decoder,
  data : Bytes,
  offset : Int32,
  nbytes : Int32,
) -> SideData? {
  let bits = BitReader::new(data, offset, nbytes)
  let bw = match bwdet_get_bw(bits, self.sr) {
    Some(b) => b
    None => return None
  }
  let spec = match spec_get_side(bits, self.dt, self.sr) {
    Some(s) => s
    None => return None
  }
  let tns = match tns_get_data(bits, self.dt, bw, nbytes) {
    Some(t) => t
    None => return None
  }
  let pitch_present = bits.get_bit() != 0
  let sns = match sns_get_data(bits) {
    Some(s) => s
    None => return None
  }
  let ltpf : LtpfData = if pitch_present {
    ltpf_get_data(bits)
  } else {
    { active: false, pitch_index: 0, }
  }
  if !spec_decode(bits, self.dt, self.sr, bw, nbytes, spec, self.x, self.xs_off) {
    return None
  }
  let ne = encoded_bins(self.dt, self.sr)
  let ns = frame_samples(self.dt, self.sr_pcm)
  for i = ne; i < ns; i = i + 1 {
    self.x[self.xs_off + i] = 0.0
  }
  if !bits.check_bits() {
    return None
  }
  Some({ bw, pitch_present, ltpf, sns, tns, })
}

///|
fn Decoder::synthesize(
  self : Decoder,
  side : SideData?,
  nbytes : Int32,
) -> Unit {
  let ns = frame_samples(self.dt, self.sr_pcm)
  let ne = encoded_bins(self.dt, self.sr)
  match side {
    Some(s) => {
      self.plc.suspend()
      tns_synthesize_scratch(
        self.dt,
        s.bw,
        s.tns,
        self.x,
        self.xs_off,
        self.tns_rc,
      )
      sns_synthesize_scratch(
        self.dt,
        self.sr,
        s.sns,
        self.x,
        self.xs_off,
        self.x,
        self.xg_off,
        self.sns_buf,
      )
      for i = ne; i < ns; i = i + 1 {
        self.x[self.xg_off + i] = 0.0
      }
      mdct_inverse_scratch(
        self.dt,
        self.sr_pcm,
        self.sr,
        self.x,
        self.xg_off,
        self.x,
        self.xd_off,
        self.x,
        self.xs_off,
        self.mdct_buf,
      )
    }
    None => {
      self.plc.synthesize(
        self.dt,
        self.sr,
        self.x,
        self.xg_off,
        self.x,
        self.xs_off,
      )
      for i = ne; i < ns; i = i + 1 {
        self.x[self.xs_off + i] = 0.0
      }
      mdct_inverse_scratch(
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
    }
  }
  let ltpf_data = match side {
    Some(s) => if s.pitch_present { Some(s.ltpf) } else { None }
    None => None
  }
  ltpf_synthesize(
    self.dt,
    self.sr_pcm,
    nbytes,
    self.ltpf,
    ltpf_data,
    self.x,
    self.xh_off,
    self.xs_off,
  )
}

///|
fn Decoder::complete(self : Decoder) -> Unit {
  let nh = history_samples(self.dt, self.sr_pcm)
  let ns = frame_samples(self.dt, self.sr_pcm)
  if self.xs_off - self.xh_off < nh {
    self.xs_off += ns
  } else {
    self.xs_off = self.xh_off
  }
}

///|
fn Decoder::store_s16(
  self : Decoder,
  out : FixedArray[Int32],
  offset : Int32,
  stride : Int32,
) -> Unit {
  let ns = frame_samples(self.dt, self.sr_pcm)
  let mut pos = offset
  for i = 0; i < ns; i = i + 1 {
    let v = self.x[self.xs_off + i]
    let rounded = if v >= 0.0 { (v + 0.5).to_int() } else { (v - 0.5).to_int() }
    out[pos] = sat16(rounded)
    pos += stride
  }
}

///|
fn Decoder::store_s24(
  self : Decoder,
  out : FixedArray[Int32],
  offset : Int32,
  stride : Int32,
) -> Unit {
  let ns = frame_samples(self.dt, self.sr_pcm)
  let mut pos = offset
  for i = 0; i < ns; i = i + 1 {
    let v = self.x[self.xs_off + i] * 256.0
    let rounded = if v >= 0.0 { (v + 0.5).to_int() } else { (v - 0.5).to_int() }
    out[pos] = sat24(rounded)
    pos += stride
  }
}

///|
fn Decoder::store_f64(
  self : Decoder,
  out : FixedArray[Double],
  offset : Int32,
  stride : Int32,
) -> Unit {
  let ns = frame_samples(self.dt, self.sr_pcm)
  let mut pos = offset
  for i = 0; i < ns; i = i + 1 {
    let s = self.x[self.xs_off + i] / 32768.0
    out[pos] = if s < -1.0 { -1.0 } else if s > 1.0 { 1.0 } else { s }
    pos += stride
  }
}

///|
fn Decoder::decode_core(
  self : Decoder,
  frame : Bytes?,
  frame_offset : Int32,
  frame_len : Int32,
) -> DecodeStatus raise Lc3Error {
  match frame {
    Some(buf) => {
      if frame_len < LC3_MIN_FRAME_BYTES ||
        frame_len > LC3_MAX_FRAME_BYTES ||
        frame_offset < 0 ||
        frame_offset > buf.length() - frame_len {
        raise InvalidFrameBytes(frame_len)
      }
      let side = self.decode_bitstream(buf, frame_offset, frame_len)
      self.synthesize(side, frame_len)
      match side {
        Some(_) => Ok
        None => PlcConcealed
      }
    }
    None => {
      self.synthesize(None, 0)
      PlcConcealed
    }
  }
}

///|
/// Decode a single LC3 frame slice into signed 16-bit PCM samples (`[-32768, 32767]`).
pub fn Decoder::decode_s16_slice(
  self : Decoder,
  frame : Bytes,
  frame_offset : Int32,
  frame_len : Int32,
  out : FixedArray[Int32],
  out_offset~ : Int32 = 0,
  stride~ : Int32 = 1,
) -> DecodeStatus raise Lc3Error {
  check_pcm_bounds(
    out.length(),
    self.frame_samples(),
    out_offset,
    stride,
    "Decoder::decode_s16_slice",
  )
  let status = self.decode_core(Some(frame), frame_offset, frame_len)
  self.store_s16(out, out_offset, stride)
  self.complete()
  status
}

///|
/// Decode a single LC3 frame into signed 16-bit PCM samples (`[-32768, 32767]`).
pub fn Decoder::decode_s16(
  self : Decoder,
  frame : Bytes,
  out : FixedArray[Int32],
  offset~ : Int32 = 0,
  stride~ : Int32 = 1,
) -> DecodeStatus raise Lc3Error {
  self.decode_s16_slice(
    frame,
    0,
    frame.length(),
    out,
    out_offset=offset,
    stride~,
  )
}

///|
/// Decode a single LC3 frame slice into signed 24-bit PCM samples (`[-8388608, 8388607]`).
pub fn Decoder::decode_s24_slice(
  self : Decoder,
  frame : Bytes,
  frame_offset : Int32,
  frame_len : Int32,
  out : FixedArray[Int32],
  out_offset~ : Int32 = 0,
  stride~ : Int32 = 1,
) -> DecodeStatus raise Lc3Error {
  check_pcm_bounds(
    out.length(),
    self.frame_samples(),
    out_offset,
    stride,
    "Decoder::decode_s24_slice",
  )
  let status = self.decode_core(Some(frame), frame_offset, frame_len)
  self.store_s24(out, out_offset, stride)
  self.complete()
  status
}

///|
/// Decode a single LC3 frame into signed 24-bit PCM samples (`[-8388608, 8388607]`).
pub fn Decoder::decode_s24(
  self : Decoder,
  frame : Bytes,
  out : FixedArray[Int32],
  offset~ : Int32 = 0,
  stride~ : Int32 = 1,
) -> DecodeStatus raise Lc3Error {
  self.decode_s24_slice(
    frame,
    0,
    frame.length(),
    out,
    out_offset=offset,
    stride~,
  )
}

///|
/// Decode a single LC3 frame slice into normalized floating-point PCM samples (`[-1.0, 1.0]`).
pub fn Decoder::decode_f64_slice(
  self : Decoder,
  frame : Bytes,
  frame_offset : Int32,
  frame_len : Int32,
  out : FixedArray[Double],
  out_offset~ : Int32 = 0,
  stride~ : Int32 = 1,
) -> DecodeStatus raise Lc3Error {
  check_pcm_bounds(
    out.length(),
    self.frame_samples(),
    out_offset,
    stride,
    "Decoder::decode_f64_slice",
  )
  let status = self.decode_core(Some(frame), frame_offset, frame_len)
  self.store_f64(out, out_offset, stride)
  self.complete()
  status
}

///|
/// Decode a single LC3 frame into normalized floating-point PCM samples (`[-1.0, 1.0]`).
pub fn Decoder::decode_f64(
  self : Decoder,
  frame : Bytes,
  out : FixedArray[Double],
  offset~ : Int32 = 0,
  stride~ : Int32 = 1,
) -> DecodeStatus raise Lc3Error {
  self.decode_f64_slice(
    frame,
    0,
    frame.length(),
    out,
    out_offset=offset,
    stride~,
  )
}

///|
/// Synthesize one concealed frame via LC3 Packet Loss Concealment (S16 output).
pub fn Decoder::decode_plc_s16(
  self : Decoder,
  out : FixedArray[Int32],
  offset~ : Int32 = 0,
  stride~ : Int32 = 1,
) -> DecodeStatus raise Lc3Error {
  check_pcm_bounds(
    out.length(),
    self.frame_samples(),
    offset,
    stride,
    "Decoder::decode_plc_s16",
  )
  self.synthesize(None, 0)
  self.store_s16(out, offset, stride)
  self.complete()
  PlcConcealed
}

///|
/// Synthesize one concealed frame via LC3 Packet Loss Concealment (S24 output).
pub fn Decoder::decode_plc_s24(
  self : Decoder,
  out : FixedArray[Int32],
  offset~ : Int32 = 0,
  stride~ : Int32 = 1,
) -> DecodeStatus raise Lc3Error {
  check_pcm_bounds(
    out.length(),
    self.frame_samples(),
    offset,
    stride,
    "Decoder::decode_plc_s24",
  )
  self.synthesize(None, 0)
  self.store_s24(out, offset, stride)
  self.complete()
  PlcConcealed
}

///|
/// Synthesize one concealed frame via LC3 Packet Loss Concealment (normalized float output).
pub fn Decoder::decode_plc_f64(
  self : Decoder,
  out : FixedArray[Double],
  offset~ : Int32 = 0,
  stride~ : Int32 = 1,
) -> DecodeStatus raise Lc3Error {
  check_pcm_bounds(
    out.length(),
    self.frame_samples(),
    offset,
    stride,
    "Decoder::decode_plc_f64",
  )
  self.synthesize(None, 0)
  self.store_f64(out, offset, stride)
  self.complete()
  PlcConcealed
}

///|
/// Multi-channel interleaved LC3 decoder (1 to 8 channels).
struct MultiChannelDecoder {
  channels : Int32
  decoders : FixedArray[Decoder]
}

///|
/// Create a multi-channel LC3 decoder for 1..8 interleaved channels.
pub fn MultiChannelDecoder::new(
  dt : FrameDuration,
  sr : SampleRate,
  channels : Int32,
  sr_pcm? : SampleRate,
) -> MultiChannelDecoder raise Lc3Error {
  if channels < 1 || channels > LC3_MAX_CHANNELS {
    raise InvalidChannelCount(channels)
  }
  let arr : Array[Decoder] = []
  for _i = 0; _i < channels; _i = _i + 1 {
    match sr_pcm {
      Some(s) => arr.push(Decoder::new(dt, sr, sr_pcm=s))
      None => arr.push(Decoder::new(dt, sr))
    }
  }
  { channels, decoders: FixedArray::from_array(arr), }
}

///|
/// Number of channels managed by this decoder.
pub fn MultiChannelDecoder::channels(self : MultiChannelDecoder) -> Int32 {
  self.channels
}

///|
/// Number of PCM samples per channel in one decoded frame.
pub fn MultiChannelDecoder::frame_samples(self : MultiChannelDecoder) -> Int32 {
  self.decoders[0].frame_samples()
}

///|
/// Algorithmic delay in PCM samples per channel.
pub fn MultiChannelDecoder::delay_samples(self : MultiChannelDecoder) -> Int32 {
  self.decoders[0].delay_samples()
}

///|
/// Coded stream sample rate configured for this multi-channel decoder.
pub fn MultiChannelDecoder::sample_rate(
  self : MultiChannelDecoder,
) -> SampleRate {
  self.decoders[0].sample_rate()
}

///|
/// Output PCM sample rate (equals `sample_rate()` unless upsampling is active).
pub fn MultiChannelDecoder::pcm_sample_rate(
  self : MultiChannelDecoder,
) -> SampleRate {
  self.decoders[0].pcm_sample_rate()
}

///|
/// Frame duration configured for this multi-channel decoder.
pub fn MultiChannelDecoder::frame_duration(
  self : MultiChannelDecoder,
) -> FrameDuration {
  self.decoders[0].frame_duration()
}

///|
/// Decode a concatenated multi-channel frame block into interleaved S16 PCM.
/// Returns the count of channels that fell back to PLC.
pub fn MultiChannelDecoder::decode_block_s16(
  self : MultiChannelDecoder,
  block : Bytes,
  out : FixedArray[Int32],
) -> Int32 raise Lc3Error {
  let block_bytes = block.length()
  if block_bytes < self.channels * LC3_MIN_FRAME_BYTES ||
    block_bytes > self.channels * LC3_MAX_FRAME_BYTES {
    raise InvalidFrameBytes(block_bytes)
  }
  check_pcm_bounds(
    out.length(),
    self.frame_samples(),
    self.channels - 1,
    self.channels,
    "MultiChannelDecoder::decode_block_s16",
  )
  let mut off = 0
  let mut plc_count = 0
  for ich = 0; ich < self.channels; ich = ich + 1 {
    let fbytes = block_bytes / self.channels +
      (if ich < block_bytes % self.channels { 1 } else { 0 })
    let st = self.decoders[ich].decode_s16_slice(
      block,
      off,
      fbytes,
      out,
      out_offset=ich,
      stride=self.channels,
    )
    if st == PlcConcealed {
      plc_count += 1
    }
    off += fbytes
  }
  plc_count
}

///|
/// Decode a concatenated multi-channel frame block into interleaved S24 PCM.
/// Returns the count of channels that fell back to PLC.
pub fn MultiChannelDecoder::decode_block_s24(
  self : MultiChannelDecoder,
  block : Bytes,
  out : FixedArray[Int32],
) -> Int32 raise Lc3Error {
  let block_bytes = block.length()
  if block_bytes < self.channels * LC3_MIN_FRAME_BYTES ||
    block_bytes > self.channels * LC3_MAX_FRAME_BYTES {
    raise InvalidFrameBytes(block_bytes)
  }
  check_pcm_bounds(
    out.length(),
    self.frame_samples(),
    self.channels - 1,
    self.channels,
    "MultiChannelDecoder::decode_block_s24",
  )
  let mut off = 0
  let mut plc_count = 0
  for ich = 0; ich < self.channels; ich = ich + 1 {
    let fbytes = block_bytes / self.channels +
      (if ich < block_bytes % self.channels { 1 } else { 0 })
    let st = self.decoders[ich].decode_s24_slice(
      block,
      off,
      fbytes,
      out,
      out_offset=ich,
      stride=self.channels,
    )
    if st == PlcConcealed {
      plc_count += 1
    }
    off += fbytes
  }
  plc_count
}

///|
/// Decode a concatenated multi-channel frame block into interleaved normalized float PCM.
/// Returns the count of channels that fell back to PLC.
pub fn MultiChannelDecoder::decode_block_f64(
  self : MultiChannelDecoder,
  block : Bytes,
  out : FixedArray[Double],
) -> Int32 raise Lc3Error {
  let block_bytes = block.length()
  if block_bytes < self.channels * LC3_MIN_FRAME_BYTES ||
    block_bytes > self.channels * LC3_MAX_FRAME_BYTES {
    raise InvalidFrameBytes(block_bytes)
  }
  check_pcm_bounds(
    out.length(),
    self.frame_samples(),
    self.channels - 1,
    self.channels,
    "MultiChannelDecoder::decode_block_f64",
  )
  let mut off = 0
  let mut plc_count = 0
  for ich = 0; ich < self.channels; ich = ich + 1 {
    let fbytes = block_bytes / self.channels +
      (if ich < block_bytes % self.channels { 1 } else { 0 })
    let st = self.decoders[ich].decode_f64_slice(
      block,
      off,
      fbytes,
      out,
      out_offset=ich,
      stride=self.channels,
    )
    if st == PlcConcealed {
      plc_count += 1
    }
    off += fbytes
  }
  plc_count
}

///|
/// Synthesize one concealed multi-channel frame block via PLC into interleaved S16 PCM.
/// Returns `channels()` (the number of concealed channels).
pub fn MultiChannelDecoder::decode_plc_block_s16(
  self : MultiChannelDecoder,
  out : FixedArray[Int32],
) -> Int32 raise Lc3Error {
  check_pcm_bounds(
    out.length(),
    self.frame_samples(),
    self.channels - 1,
    self.channels,
    "MultiChannelDecoder::decode_plc_block_s16",
  )
  for ich = 0; ich < self.channels; ich = ich + 1 {
    let _ = self.decoders[ich].decode_plc_s16(
      out,
      offset=ich,
      stride=self.channels,
    )
  }
  self.channels
}

///|
/// Synthesize one concealed multi-channel frame block via PLC into interleaved S24 PCM.
/// Returns `channels()` (the number of concealed channels).
pub fn MultiChannelDecoder::decode_plc_block_s24(
  self : MultiChannelDecoder,
  out : FixedArray[Int32],
) -> Int32 raise Lc3Error {
  check_pcm_bounds(
    out.length(),
    self.frame_samples(),
    self.channels - 1,
    self.channels,
    "MultiChannelDecoder::decode_plc_block_s24",
  )
  for ich = 0; ich < self.channels; ich = ich + 1 {
    let _ = self.decoders[ich].decode_plc_s24(
      out,
      offset=ich,
      stride=self.channels,
    )
  }
  self.channels
}

///|
/// Synthesize one concealed multi-channel frame block via PLC into interleaved normalized float PCM.
/// Returns `channels()` (the number of concealed channels).
pub fn MultiChannelDecoder::decode_plc_block_f64(
  self : MultiChannelDecoder,
  out : FixedArray[Double],
) -> Int32 raise Lc3Error {
  check_pcm_bounds(
    out.length(),
    self.frame_samples(),
    self.channels - 1,
    self.channels,
    "MultiChannelDecoder::decode_plc_block_f64",
  )
  for ich = 0; ich < self.channels; ich = ich + 1 {
    let _ = self.decoders[ich].decode_plc_f64(
      out,
      offset=ich,
      stride=self.channels,
    )
  }
  self.channels
}
