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
/// Arbitrary-chunk streaming push/pull LC3 encoder and decoder with automatic
/// FIFO framing, live adaptive bitrate (ABR) switching, and algorithmic delay
/// compensation for real-time audio callbacks (e.g. 128-sample WebAudio
/// `AudioWorklet` blocks, microphone streams, and VoIP/WebRTC pipelines).

///|
/// Stateful push-based streaming LC3 encoder accepting arbitrary PCM chunk sizes.
struct StreamEncoder {
  menc : MultiChannelEncoder
  mut block_bytes : Int32
  fifo : Array[Int32]
  mut head : Int32
  mut total_in_samples : Int32
  work_frame : FixedArray[Int32]
}

///|
/// Create a new streaming multi-channel LC3 encoder (`1..8` channels).
///
/// `sr_pcm` optionally enables built-in input downsampling (`sr_pcm >= sr`).
///
/// # Example
/// ```mbt check
/// test {
///   let senc = @moon_bluetooth_lc3_codec.StreamEncoder::new(
///     Dt10m,
///     Sr16k,
///     1,
///     32000,
///   )
///   let ready = senc.push_s16(FixedArray::make(128, 0))
///   assert_eq(ready.length(), 0)
///   assert_eq(senc.flush().length(), 2)
/// }
/// ```
pub fn StreamEncoder::new(
  dt : FrameDuration,
  sr : SampleRate,
  channels : Int32,
  bitrate : Int32,
  sr_pcm? : SampleRate,
) -> StreamEncoder raise Lc3Error {
  let menc = match sr_pcm {
    Some(s) => MultiChannelEncoder::new(dt, sr, channels, sr_pcm=s)
    None => MultiChannelEncoder::new(dt, sr, channels)
  }
  let block_bytes = frame_block_bytes(dt, channels, bitrate)
  let frame_len = menc.frame_samples() * channels
  {
    menc,
    block_bytes,
    fifo: [],
    head: 0,
    total_in_samples: 0,
    work_frame: FixedArray::make(frame_len, 0),
  }
}

///|
/// Dynamically update target aggregate bitrate (bps) for subsequent frames
/// (Bluetooth LE Audio / WebRTC live link adaptation).
pub fn StreamEncoder::set_bitrate(
  self : StreamEncoder,
  bitrate : Int32,
) -> Unit {
  self.block_bytes = frame_block_bytes(
    self.menc.frame_duration(),
    self.menc.channels(),
    bitrate,
  )
}

///|
/// Current frame block byte budget determined from the active bitrate.
pub fn StreamEncoder::current_block_bytes(self : StreamEncoder) -> Int32 {
  self.block_bytes
}

///|
/// Number of channels configured for this streaming encoder.
pub fn StreamEncoder::channels(self : StreamEncoder) -> Int32 {
  self.menc.channels()
}

///|
/// Number of input PCM samples per channel in one LC3 frame.
pub fn StreamEncoder::frame_samples(self : StreamEncoder) -> Int32 {
  self.menc.frame_samples()
}

///|
/// Algorithmic lookahead delay in input PCM samples per channel.
pub fn StreamEncoder::delay_samples(self : StreamEncoder) -> Int32 {
  self.menc.delay_samples()
}

///|
/// Number of unencoded input PCM samples per channel currently buffered in the FIFO.
pub fn StreamEncoder::buffered_samples(self : StreamEncoder) -> Int32 {
  (self.fifo.length() - self.head) / self.menc.channels()
}

///|
/// Total input PCM samples per channel pushed into the stream since creation or last `flush()`.
pub fn StreamEncoder::total_input_samples(self : StreamEncoder) -> Int32 {
  self.total_in_samples
}

///|
/// Total coded stream samples per channel corresponding to `total_input_samples()`
/// (scaled by `sr / sr_pcm` when downsampling is active).
pub fn StreamEncoder::total_coded_samples(self : StreamEncoder) -> Int32 {
  let sr = self.menc.sample_rate()
  let in_sr = self.menc.pcm_sample_rate()
  if in_sr == sr {
    self.total_in_samples
  } else {
    (self.total_in_samples.to_int64() *
    sr.to_hz().to_int64() /
    in_sr.to_hz().to_int64()).to_int()
  }
}

///|
/// Build an `Lc3Header` reflecting the current stream configuration and accumulated sample count.
pub fn StreamEncoder::header(self : StreamEncoder) -> Lc3Header {
  let dt = self.menc.frame_duration()
  {
    frame_duration: dt,
    sample_rate: self.menc.sample_rate(),
    bitrate: resolve_bitrate(dt, self.block_bytes),
    channels: self.menc.channels(),
    total_samples: self.total_coded_samples(),
    hrmode: false,
  }
}

///|
fn StreamEncoder::drain_ready_frames(
  self : StreamEncoder,
) -> Array[Bytes] raise Lc3Error {
  let out : Array[Bytes] = []
  let need = self.work_frame.length()
  while self.fifo.length() - self.head >= need {
    for i = 0; i < need; i = i + 1 {
      self.work_frame[i] = self.fifo[self.head + i]
    }
    self.head += need
    out.push(self.menc.encode_block_s24(self.work_frame, self.block_bytes))
  }
  if self.head >= 4096 && self.head * 2 >= self.fifo.length() {
    let rem = self.fifo.length() - self.head
    for i = 0; i < rem; i = i + 1 {
      self.fifo[i] = self.fifo[self.head + i]
    }
    self.fifo.truncate(rem)
    self.head = 0
  } else if self.head == self.fifo.length() {
    self.fifo.clear()
    self.head = 0
  }
  out
}

///|
/// Push an arbitrary-length interleaved S16 PCM chunk (`[-32768, 32767]`) and
/// return all LC3 frame blocks ready so far.
pub fn StreamEncoder::push_s16(
  self : StreamEncoder,
  chunk : FixedArray[Int32],
) -> Array[Bytes] raise Lc3Error {
  let ch = self.menc.channels()
  if chunk.length() % ch != 0 {
    raise InvalidContainer(
      "StreamEncoder::push_s16: chunk length must be divisible by channels",
    )
  }
  for i = 0; i < chunk.length(); i = i + 1 {
    self.fifo.push(sat16(chunk[i]) << 8)
  }
  self.total_in_samples += chunk.length() / ch
  self.drain_ready_frames()
}

///|
/// Push an arbitrary-length interleaved S24 PCM chunk (`[-8388608, 8388607]`) and
/// return all LC3 frame blocks ready so far.
pub fn StreamEncoder::push_s24(
  self : StreamEncoder,
  chunk : FixedArray[Int32],
) -> Array[Bytes] raise Lc3Error {
  let ch = self.menc.channels()
  if chunk.length() % ch != 0 {
    raise InvalidContainer(
      "StreamEncoder::push_s24: chunk length must be divisible by channels",
    )
  }
  for i = 0; i < chunk.length(); i = i + 1 {
    self.fifo.push(sat24(chunk[i]))
  }
  self.total_in_samples += chunk.length() / ch
  self.drain_ready_frames()
}

///|
/// Push an arbitrary-length interleaved normalized float PCM chunk (`[-1.0, 1.0]`)
/// and return all LC3 frame blocks ready so far.
pub fn StreamEncoder::push_f64(
  self : StreamEncoder,
  chunk : FixedArray[Double],
) -> Array[Bytes] raise Lc3Error {
  let ch = self.menc.channels()
  if chunk.length() % ch != 0 {
    raise InvalidContainer(
      "StreamEncoder::push_f64: chunk length must be divisible by channels",
    )
  }
  for i = 0; i < chunk.length(); i = i + 1 {
    let raw = chunk[i]
    let clamped = if raw.is_nan() {
      0.0
    } else if raw < -1.0 {
      -1.0
    } else if raw > 1.0 {
      1.0
    } else {
      raw
    }
    let scaled = clamped * 8388608.0
    let r = if scaled >= 0.0 {
      (scaled + 0.5).to_int()
    } else {
      (scaled - 0.5).to_int()
    }
    self.fifo.push(sat24(r))
  }
  self.total_in_samples += chunk.length() / ch
  self.drain_ready_frames()
}

///|
/// Pad algorithmic lookahead delay (`delay_samples()`) plus any partial trailing
/// frame with zeros, emit final LC3 frame blocks, and reset buffered counters.
pub fn StreamEncoder::flush(
  self : StreamEncoder,
) -> Array[Bytes] raise Lc3Error {
  if self.total_in_samples == 0 && self.fifo.length() == self.head {
    return []
  }
  let ch = self.menc.channels()
  let frame_s = self.menc.frame_samples()
  let delay_s = self.menc.delay_samples()
  let rem_samples = (self.fifo.length() - self.head) / ch + delay_s
  let total_pad_frames = (rem_samples + frame_s - 1) / frame_s
  let target_fifo_elems = total_pad_frames * frame_s * ch
  let cur_elems = self.fifo.length() - self.head
  let zeros_needed = target_fifo_elems - cur_elems
  for _k = 0; _k < zeros_needed; _k = _k + 1 {
    self.fifo.push(0)
  }
  let blocks = self.drain_ready_frames()
  self.fifo.clear()
  self.head = 0
  self.total_in_samples = 0
  blocks
}

///|
/// Stateful streaming LC3 decoder supporting per-frame variable bitrate (ABR),
/// PLC concealment, automatic leading codec-delay stripping, and exact end-of-stream
/// sample trimming.
struct StreamDecoder {
  mdec : MultiChannelDecoder
  mut remaining_delay : Int32
  max_samples : Int32
  mut emitted_samples : Int32
  mut concealed_ch : Int32
  work_i32 : FixedArray[Int32]
  work_f64 : FixedArray[Double]
}

///|
/// Create a new streaming multi-channel LC3 decoder (`1..8` channels).
///
/// - `trim_delay` (default `true`): automatically strips the initial `delay_samples()`
///   algorithmic lookahead samples so decoded PCM aligns sample-for-sample with input.
/// - `total_samples`: optional exact per-channel output sample limit (e.g. from `Lc3Header`).
pub fn StreamDecoder::new(
  dt : FrameDuration,
  sr : SampleRate,
  channels : Int32,
  sr_pcm? : SampleRate,
  trim_delay~ : Bool = true,
  total_samples? : Int32,
) -> StreamDecoder raise Lc3Error {
  let mdec = match sr_pcm {
    Some(s) => MultiChannelDecoder::new(dt, sr, channels, sr_pcm=s)
    None => MultiChannelDecoder::new(dt, sr, channels)
  }
  let max_s = match total_samples {
    Some(ts) => {
      if ts < 0 {
        raise InvalidContainer(
          "StreamDecoder::new: total_samples must be non-negative",
        )
      }
      ts
    }
    None => -1
  }
  let rem_delay = if trim_delay { mdec.delay_samples() } else { 0 }
  let frame_elems = mdec.frame_samples() * channels
  {
    mdec,
    remaining_delay: rem_delay,
    max_samples: max_s,
    emitted_samples: 0,
    concealed_ch: 0,
    work_i32: FixedArray::make(frame_elems, 0),
    work_f64: FixedArray::make(frame_elems, 0.0),
  }
}

///|
/// Number of decoded output PCM samples per channel emitted so far.
pub fn StreamDecoder::decoded_samples(self : StreamDecoder) -> Int32 {
  self.emitted_samples
}

///|
/// Cumulative count of concealed channel-frames synthesized via PLC.
pub fn StreamDecoder::concealed_channels(self : StreamDecoder) -> Int32 {
  self.concealed_ch
}

///|
fn StreamDecoder::slice_i32_output(self : StreamDecoder) -> FixedArray[Int32] {
  let ch = self.mdec.channels()
  let frame_s = self.mdec.frame_samples()
  let skip = if self.remaining_delay >= frame_s {
    frame_s
  } else {
    self.remaining_delay
  }
  self.remaining_delay -= skip
  let avail = frame_s - skip
  let nwrite = if self.max_samples < 0 {
    avail
  } else {
    let rem = self.max_samples - self.emitted_samples
    if rem <= 0 {
      0
    } else if avail < rem {
      avail
    } else {
      rem
    }
  }
  if nwrite <= 0 {
    return FixedArray::make(0, 0)
  }
  self.emitted_samples += nwrite
  let base = skip * ch
  FixedArray::makei(nwrite * ch, fn(i) { self.work_i32[base + i] })
}

///|
fn StreamDecoder::slice_f64_output(self : StreamDecoder) -> FixedArray[Double] {
  let ch = self.mdec.channels()
  let frame_s = self.mdec.frame_samples()
  let skip = if self.remaining_delay >= frame_s {
    frame_s
  } else {
    self.remaining_delay
  }
  self.remaining_delay -= skip
  let avail = frame_s - skip
  let nwrite = if self.max_samples < 0 {
    avail
  } else {
    let rem = self.max_samples - self.emitted_samples
    if rem <= 0 {
      0
    } else if avail < rem {
      avail
    } else {
      rem
    }
  }
  if nwrite <= 0 {
    return FixedArray::make(0, 0.0)
  }
  self.emitted_samples += nwrite
  let base = skip * ch
  FixedArray::makei(nwrite * ch, fn(i) { self.work_f64[base + i] })
}

///|
/// Decode one multi-channel LC3 frame block (supporting variable-bitrate block sizes)
/// into delay-compensated interleaved S16 PCM.
pub fn StreamDecoder::push_frame_s16(
  self : StreamDecoder,
  block : Bytes,
) -> FixedArray[Int32] raise Lc3Error {
  self.concealed_ch += self.mdec.decode_block_s16(block, self.work_i32)
  self.slice_i32_output()
}

///|
/// Decode one multi-channel LC3 frame block into delay-compensated interleaved S24 PCM.
pub fn StreamDecoder::push_frame_s24(
  self : StreamDecoder,
  block : Bytes,
) -> FixedArray[Int32] raise Lc3Error {
  self.concealed_ch += self.mdec.decode_block_s24(block, self.work_i32)
  self.slice_i32_output()
}

///|
/// Decode one multi-channel LC3 frame block into delay-compensated interleaved float PCM.
pub fn StreamDecoder::push_frame_f64(
  self : StreamDecoder,
  block : Bytes,
) -> FixedArray[Double] raise Lc3Error {
  self.concealed_ch += self.mdec.decode_block_f64(block, self.work_f64)
  self.slice_f64_output()
}

///|
/// Synthesize one concealed frame block via PLC into interleaved S16 PCM.
pub fn StreamDecoder::push_plc_s16(
  self : StreamDecoder,
) -> FixedArray[Int32] raise Lc3Error {
  self.concealed_ch += self.mdec.decode_plc_block_s16(self.work_i32)
  self.slice_i32_output()
}

///|
/// Synthesize one concealed frame block via PLC into interleaved S24 PCM.
pub fn StreamDecoder::push_plc_s24(
  self : StreamDecoder,
) -> FixedArray[Int32] raise Lc3Error {
  self.concealed_ch += self.mdec.decode_plc_block_s24(self.work_i32)
  self.slice_i32_output()
}

///|
/// Synthesize one concealed frame block via PLC into interleaved float PCM.
pub fn StreamDecoder::push_plc_f64(
  self : StreamDecoder,
) -> FixedArray[Double] raise Lc3Error {
  self.concealed_ch += self.mdec.decode_plc_block_f64(self.work_f64)
  self.slice_f64_output()
}
