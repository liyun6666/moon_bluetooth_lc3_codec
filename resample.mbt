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
/// Pure-MoonBit 4-term Blackman-Harris windowed-sinc polyphase audio resampler
/// for arbitrary positive PCM sample rates (e.g. 44.1 kHz, 22.05 kHz, 11.025 kHz,
/// 88.2 kHz, 96 kHz <-> LC3 8/16/24/32/48 kHz), with an internal LRU polyphase
/// filterbank cache eliminating repeated transcendental table construction.

///|
priv struct SincKernel {
  in_rate : Int32
  out_rate : Int32
  half_taps : Int32
  ntaps : Int32
  table : FixedArray[Double]
}

///|
let sinc_kernel_cache : Array[SincKernel] = []

///|
let sinc_nphases : Int32 = 512

///|
fn get_or_build_sinc_kernel(
  in_rate_hz : Int32,
  out_rate_hz : Int32,
) -> SincKernel {
  for i = 0; i < sinc_kernel_cache.length(); i = i + 1 {
    let k = sinc_kernel_cache[i]
    if k.in_rate == in_rate_hz && k.out_rate == out_rate_hz {
      return k
    }
  }
  let ratio = out_rate_hz.to_double() / in_rate_hz.to_double()
  let cutoff = if ratio < 1.0 { ratio * 0.94 } else { 0.94 }
  let base_zeros = 20
  let raw_half = if ratio < 1.0 {
    (base_zeros.to_double() / ratio + 0.5).to_int()
  } else {
    base_zeros
  }
  let half_taps = if raw_half < base_zeros {
    base_zeros
  } else if raw_half > 160 {
    160
  } else {
    raw_half
  }
  let ntaps = 2 * half_taps
  let nphases = sinc_nphases
  let table : FixedArray[Double] = FixedArray::make((nphases + 1) * ntaps, 0.0)
  let pi = 3.14159265358979323846
  let half_f = half_taps.to_double()
  for p = 0; p <= nphases; p = p + 1 {
    let frac = p.to_double() / nphases.to_double()
    let row_off = p * ntaps
    let mut sum = 0.0
    for k = 0; k < ntaps; k = k + 1 {
      let t = k - (half_taps - 1)
      let rel = t.to_double() - frac
      let u = rel / half_f
      let w = if u <= -1.0 || u >= 1.0 {
        0.0
      } else {
        let wt = 0.5 * (u + 1.0)
        0.35875 -
        0.48829 * @math.cos(2.0 * pi * wt) +
        0.14128 * @math.cos(4.0 * pi * wt) -
        0.01168 * @math.cos(6.0 * pi * wt)
      }
      let d = rel * cutoff
      let sinc = if d.abs() < 1.0e-9 {
        1.0
      } else {
        @math.sin(pi * d) / (pi * d)
      }
      let coeff = sinc * w
      table[row_off + k] = coeff
      sum += coeff
    }
    let inv_sum = if sum.abs() > 1.0e-12 { 1.0 / sum } else { 1.0 }
    for k = 0; k < ntaps; k = k + 1 {
      table[row_off + k] = table[row_off + k] * inv_sum
    }
  }
  let entry : SincKernel = {
    in_rate: in_rate_hz,
    out_rate: out_rate_hz,
    half_taps,
    ntaps,
    table,
  }
  if sinc_kernel_cache.length() >= 8 {
    let _ = sinc_kernel_cache.remove(0)
  }
  sinc_kernel_cache.push(entry)
  entry
}

///|
/// Select the lowest normative LC3 `SampleRate` (`8..48 kHz`) that preserves
/// the input signal's Nyquist bandwidth (capping rates above 48 kHz to `Sr48k`).
///
/// # Example
/// ```mbt check
/// test {
///   assert_eq(@moon_bluetooth_lc3_codec.nearest_lc3_sample_rate(44100), Sr48k)
///   assert_eq(@moon_bluetooth_lc3_codec.nearest_lc3_sample_rate(22050), Sr24k)
/// }
/// ```
pub fn nearest_lc3_sample_rate(hz : Int32) -> SampleRate {
  if hz <= 8000 {
    Sr8k
  } else if hz <= 16000 {
    Sr16k
  } else if hz <= 24000 {
    Sr24k
  } else if hz <= 32000 {
    Sr32k
  } else {
    Sr48k
  }
}

///|
fn try_exact_lc3_rate(hz : Int32) -> SampleRate? {
  match hz {
    8000 => Some(Sr8k)
    16000 => Some(Sr16k)
    24000 => Some(Sr24k)
    32000 => Some(Sr32k)
    48000 => Some(Sr48k)
    _ => None
  }
}

///|
/// Resample interleaved floating-point PCM (`channels` in `1..8`) between any
/// two positive sample rates (`in_rate_hz` -> `out_rate_hz`) using a cached
/// 512-phase Blackman-Harris windowed-sinc filterbank.
///
/// # Example
/// ```mbt check
/// test {
///   let in_pcm = FixedArray::make(441, 0.25)
///   let out_pcm = @moon_bluetooth_lc3_codec.resample_pcm_f64(
///     in_pcm, 1, 44100, 48000,
///   )
///   assert_eq(out_pcm.length(), 480)
/// }
/// ```
pub fn resample_pcm_f64(
  pcm : FixedArray[Double],
  channels : Int32,
  in_rate_hz : Int32,
  out_rate_hz : Int32,
) -> FixedArray[Double] raise Lc3Error {
  if channels < 1 || channels > LC3_MAX_CHANNELS {
    raise InvalidChannelCount(channels)
  }
  if in_rate_hz <= 0 {
    raise InvalidSampleRate(in_rate_hz)
  }
  if out_rate_hz <= 0 {
    raise InvalidSampleRate(out_rate_hz)
  }
  if pcm.length() % channels != 0 {
    raise InvalidContainer(
      "resample_pcm_f64: sample count must be divisible by channels",
    )
  }
  if pcm.length() == 0 {
    return FixedArray::make(0, 0.0)
  }
  if in_rate_hz == out_rate_hz {
    return FixedArray::makei(pcm.length(), fn(i) { pcm[i] })
  }
  let in_frames = pcm.length() / channels
  let out_frames_64 = (
      in_frames.to_int64() * out_rate_hz.to_int64() +
      (in_rate_hz / 2).to_int64()
    ) /
    in_rate_hz.to_int64()
  if out_frames_64 < 0L || out_frames_64 * channels.to_int64() > 2147483647L {
    raise InvalidContainer("resample_pcm_f64: output buffer size overflow")
  }
  let out_frames = out_frames_64.to_int()
  if out_frames == 0 {
    return FixedArray::make(0, 0.0)
  }

  let kernel = get_or_build_sinc_kernel(in_rate_hz, out_rate_hz)
  let half_taps = kernel.half_taps
  let ntaps = kernel.ntaps
  let table = kernel.table
  let nphases = sinc_nphases
  let out : FixedArray[Double] = FixedArray::make(out_frames * channels, 0.0)
  let step = in_rate_hz.to_double() / out_rate_hz.to_double()
  let max_in = in_frames - 1

  for j = 0; j < out_frames; j = j + 1 {
    let src_pos = (j.to_double() + 0.5) * step - 0.5
    let center = src_pos.floor().to_int()
    let frac = src_pos - center.to_double()
    let pf = frac * nphases.to_double()
    let p0 = clip_int(pf.to_int(), 0, nphases - 1)
    let alpha = pf - p0.to_double()
    let row0 = p0 * ntaps
    let row1 = row0 + ntaps
    let dst_base = j * channels
    let start_t = center - (half_taps - 1)
    let interior = start_t >= 0 && start_t + ntaps <= in_frames

    if channels == 1 {
      let mut acc = 0.0
      if interior {
        let mut k = 0
        while k + 4 <= ntaps {
          let h0 = table[row0 + k] + alpha * (table[row1 + k] - table[row0 + k])
          let h1 = table[row0 + k + 1] +
            alpha * (table[row1 + k + 1] - table[row0 + k + 1])
          let h2 = table[row0 + k + 2] +
            alpha * (table[row1 + k + 2] - table[row0 + k + 2])
          let h3 = table[row0 + k + 3] +
            alpha * (table[row1 + k + 3] - table[row0 + k + 3])
          acc = acc +
            pcm[start_t + k] * h0 +
            pcm[start_t + k + 1] * h1 +
            pcm[start_t + k + 2] * h2 +
            pcm[start_t + k + 3] * h3
          k += 4
        }
        while k < ntaps {
          let h = table[row0 + k] + alpha * (table[row1 + k] - table[row0 + k])
          acc += pcm[start_t + k] * h
          k += 1
        }
      } else {
        for k = 0; k < ntaps; k = k + 1 {
          let idx = clip_int(start_t + k, 0, max_in)
          let h = table[row0 + k] + alpha * (table[row1 + k] - table[row0 + k])
          acc += pcm[idx] * h
        }
      }
      out[dst_base] = acc
    } else if channels == 2 && interior {
      let mut acc0 = 0.0
      let mut acc1 = 0.0
      let mut k = 0
      while k + 2 <= ntaps {
        let h0 = table[row0 + k] + alpha * (table[row1 + k] - table[row0 + k])
        let h1 = table[row0 + k + 1] +
          alpha * (table[row1 + k + 1] - table[row0 + k + 1])
        let sb0 = (start_t + k) * 2
        let sb1 = sb0 + 2
        acc0 = acc0 + pcm[sb0] * h0 + pcm[sb1] * h1
        acc1 = acc1 + pcm[sb0 + 1] * h0 + pcm[sb1 + 1] * h1
        k += 2
      }
      while k < ntaps {
        let h = table[row0 + k] + alpha * (table[row1 + k] - table[row0 + k])
        let sb = (start_t + k) * 2
        acc0 += pcm[sb] * h
        acc1 += pcm[sb + 1] * h
        k += 1
      }
      out[dst_base] = acc0
      out[dst_base + 1] = acc1
    } else {
      for k = 0; k < ntaps; k = k + 1 {
        let idx = clip_int(start_t + k, 0, max_in)
        let h = table[row0 + k] + alpha * (table[row1 + k] - table[row0 + k])
        let src_base = idx * channels
        for ch = 0; ch < channels; ch = ch + 1 {
          out[dst_base + ch] += pcm[src_base + ch] * h
        }
      }
    }
  }
  out
}

///|
/// Resample interleaved signed 16-bit PCM (`[-32768, 32767]`) between any two
/// positive sample rates.
///
/// # Example
/// ```mbt check
/// test {
///   let s16 = @moon_bluetooth_lc3_codec.resample_pcm_s16(
///     FixedArray::make(441, 1000),
///     1,
///     44100,
///     48000,
///   )
///   assert_eq(s16.length(), 480)
///   let s24 = @moon_bluetooth_lc3_codec.resample_pcm_s24(
///     FixedArray::make(480, 100000),
///     1,
///     48000,
///     44100,
///   )
///   assert_eq(s24.length(), 441)
/// }
/// ```
pub fn resample_pcm_s16(
  pcm : FixedArray[Int32],
  channels : Int32,
  in_rate_hz : Int32,
  out_rate_hz : Int32,
) -> FixedArray[Int32] raise Lc3Error {
  if channels < 1 || channels > LC3_MAX_CHANNELS {
    raise InvalidChannelCount(channels)
  }
  if in_rate_hz <= 0 {
    raise InvalidSampleRate(in_rate_hz)
  }
  if out_rate_hz <= 0 {
    raise InvalidSampleRate(out_rate_hz)
  }
  if pcm.length() % channels != 0 {
    raise InvalidContainer(
      "resample_pcm_s16: sample count must be divisible by channels",
    )
  }
  if in_rate_hz == out_rate_hz {
    return FixedArray::makei(pcm.length(), fn(i) { sat16(pcm[i]) })
  }
  let f_in : FixedArray[Double] = FixedArray::makei(pcm.length(), fn(i) {
    sat16(pcm[i]).to_double()
  })
  let f_out = resample_pcm_f64(f_in, channels, in_rate_hz, out_rate_hz)
  FixedArray::makei(f_out.length(), fn(i) {
    let v = f_out[i]
    let r = if v >= 0.0 { (v + 0.5).to_int() } else { (v - 0.5).to_int() }
    sat16(r)
  })
}

///|
/// Resample interleaved signed 24-bit PCM (`[-8388608, 8388607]`) between any
/// two positive sample rates.
pub fn resample_pcm_s24(
  pcm : FixedArray[Int32],
  channels : Int32,
  in_rate_hz : Int32,
  out_rate_hz : Int32,
) -> FixedArray[Int32] raise Lc3Error {
  if channels < 1 || channels > LC3_MAX_CHANNELS {
    raise InvalidChannelCount(channels)
  }
  if in_rate_hz <= 0 {
    raise InvalidSampleRate(in_rate_hz)
  }
  if out_rate_hz <= 0 {
    raise InvalidSampleRate(out_rate_hz)
  }
  if pcm.length() % channels != 0 {
    raise InvalidContainer(
      "resample_pcm_s24: sample count must be divisible by channels",
    )
  }
  if in_rate_hz == out_rate_hz {
    return FixedArray::makei(pcm.length(), fn(i) { sat24(pcm[i]) })
  }
  let f_in : FixedArray[Double] = FixedArray::makei(pcm.length(), fn(i) {
    sat24(pcm[i]).to_double()
  })
  let f_out = resample_pcm_f64(f_in, channels, in_rate_hz, out_rate_hz)
  FixedArray::makei(f_out.length(), fn(i) {
    let v = f_out[i]
    let r = if v >= 0.0 { (v + 0.5).to_int() } else { (v - 0.5).to_int() }
    sat24(r)
  })
}
