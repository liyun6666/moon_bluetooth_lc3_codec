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
// Ported and adapted to MoonBit from google/liblc3 (src/ltpf.c).

///|
/// LC3 Long-Term Postfilter (LTPF) bitstream decoding and fractional-delay
/// zero-pole synthesis filter with smooth frame-boundary cross-fading.

///|
priv struct LtpfData {
  active : Bool
  pitch_index : Int32
}

///|
struct LtpfSynthesis {
  mut active : Bool
  mut pitch : Int32
  c : FixedArray[Double]
  x : FixedArray[Double]
}

///|
fn LtpfSynthesis::new() -> LtpfSynthesis {
  {
    active: false,
    pitch: 0,
    c: FixedArray::make(24, 0.0),
    x: FixedArray::make(12, 0.0),
  }
}

///|
fn ltpf_get_data(bits : BitReader) -> LtpfData {
  let active = bits.get_bit() != 0
  let pitch_index = bits.get_bits(9).reinterpret_as_int()
  { active, pitch_index, }
}

///|
fn ltpf_filter_run(
  buf : FixedArray[Double],
  xh_off : Int32,
  nh : Int32,
  lag_in : Int32,
  x0 : FixedArray[Double],
  x_pos : Int32,
  n : Int32,
  c : FixedArray[Double],
  w : Int32,
  fade : Int32,
) -> Unit {
  let mut g = if fade <= 0 { 1.0 } else { 0.0 }
  let g_incr = ((if fade > 0 { 1 } else { 0 }) - (if fade < 0 { 1 } else { 0 })).to_double() /
    n.to_double()
  let u : FixedArray[Double] = FixedArray::make(12, 0.0)
  let lag = lag_in + (w >> 1)
  let mut y_idx = if x_pos - xh_off < lag {
    x_pos + (nh - lag)
  } else {
    x_pos - lag
  }
  let y_end = xh_off + nh - 1
  for j = 0; j < w - 1; j = j + 1 {
    u[j] = 0.0
    let yi = buf[y_idx]
    let xi = x0[j]
    y_idx = if y_idx < y_end { y_idx + 1 } else { xh_off }
    for k = 0; k <= j; k = k + 1 {
      u[j - k] -= yi * c[k]
    }
    for k = 0; k <= j; k = k + 1 {
      u[j - k] += xi * c[w + k]
    }
  }
  u[w - 1] = 0.0
  let mut cur_x = x_pos
  let mut i = 0
  while i < n {
    for j = 0; j < w; j = j + 1 {
      let yi = buf[y_idx]
      let xi = buf[cur_x]
      y_idx = if y_idx < y_end { y_idx + 1 } else { xh_off }
      for k = 0; k < w; k = k + 1 {
        u[(j + (w - 1) - k) % w] -= yi * c[k]
      }
      for k = 0; k < w; k = k + 1 {
        u[(j + (w - 1) - k) % w] += xi * c[w + k]
      }
      buf[cur_x] = xi - g * u[j]
      cur_x += 1
      u[j] = 0.0
      g += g_incr
    }
    i += w
  }
}

///|
fn ltpf_synthesize(
  dt : FrameDuration,
  sr : SampleRate,
  nbytes : Int32,
  ltpf : LtpfSynthesis,
  data : LtpfData?,
  buf : FixedArray[Double],
  xh_off : Int32,
  x_off : Int32,
) -> Unit {
  let ns = frame_samples(dt, sr)
  let nh = ns + history_samples(dt, sr)
  let p_idx = match data {
    Some(d) => d.pitch_index
    None => 0
  }
  let pitch_raw = if p_idx >= 440 {
    (p_idx - 283) << 2
  } else if p_idx >= 380 {
    (((p_idx >> 1) - 63) << 2) + ((p_idx & 1) << 1)
  } else {
    (((p_idx >> 2) + 32) << 2) + (p_idx & 3)
  }
  let pitch = (pitch_raw * frame_samples(Dt10m, sr) + 64) / 128
  let d_idx = dt.index()
  let mut nbits = nbytes * 8 * 4 / (1 + d_idx)
  if d_idx == 0 {
    nbits = (6 * nbits + 5) / 10
  } else if d_idx == 1 {
    nbits -= 160
  }
  let sr_idx = sr.index()
  let base_sr = 3 + sr_idx
  let div80 = nbits / 80
  let g_idx = (if div80 > base_sr { div80 } else { base_sr }) - base_sr
  let active = match data {
    Some(d) => d.active && g_idx < 4
    None => false
  }
  let w = ltpf_widths[sr_idx]
  let c : FixedArray[Double] = FixedArray::make(24, 0.0)
  let cden_off = ltpf_coeff_offsets[sr_idx * 4 + (pitch & 3)]
  let cnum_idx = if g_idx < 3 { g_idx } else { 3 }
  let cnum_off = ltpf_coeff_offsets[sr_idx * 4 + cnum_idx]
  let g_val = if active { 0.4 - 0.05 * g_idx.to_double() } else { 0.0 }
  for i = 0; i < w; i = i + 1 {
    c[i] = g_val * ltpf_cden_data[cden_off + (w - 1) - i]
    c[w + i] = 0.85 * g_val * ltpf_cnum_data[cnum_off + (w - 1) - i]
  }
  let nt = ns / (1 + d_idx)
  let x0_0 : FixedArray[Double] = FixedArray::make(12, 0.0)
  let x0_1 : FixedArray[Double] = FixedArray::make(12, 0.0)
  for i = 0; i < w - 1; i = i + 1 {
    x0_0[i] = ltpf.x[i]
    ltpf.x[i] = buf[x_off + ns - (w - 1) + i]
  }
  if active {
    for i = 0; i < w - 1; i = i + 1 {
      x0_1[i] = buf[x_off + nt - (w - 1) + i]
    }
  }
  if !ltpf.active && active {
    ltpf_filter_run(buf, xh_off, nh, pitch / 4, x0_0, x_off, nt, c, w, 1)
  } else if ltpf.active && !active {
    ltpf_filter_run(
      buf,
      xh_off,
      nh,
      ltpf.pitch / 4,
      x0_0,
      x_off,
      nt,
      ltpf.c,
      w,
      -1,
    )
  } else if ltpf.active && active && ltpf.pitch == pitch {
    ltpf_filter_run(buf, xh_off, nh, pitch / 4, x0_0, x_off, nt, c, w, 0)
  } else if ltpf.active && active {
    ltpf_filter_run(
      buf,
      xh_off,
      nh,
      ltpf.pitch / 4,
      x0_0,
      x_off,
      nt,
      ltpf.c,
      w,
      -1,
    )
    let x0_prev : FixedArray[Double] = FixedArray::make(12, 0.0)
    let base_prev = (if x_off <= xh_off { x_off + nh } else { x_off }) - (w - 1)
    for i = 0; i < w - 1; i = i + 1 {
      x0_prev[i] = buf[base_prev + i]
    }
    ltpf_filter_run(buf, xh_off, nh, pitch / 4, x0_prev, x_off, nt, c, w, 1)
  }
  if active && ns > nt {
    ltpf_filter_run(
      buf,
      xh_off,
      nh,
      pitch / 4,
      x0_1,
      x_off + nt,
      ns - nt,
      c,
      w,
      0,
    )
  }
  ltpf.active = active
  ltpf.pitch = pitch
  for i = 0; i < 2 * w; i = i + 1 {
    ltpf.c[i] = c[i]
  }
}
