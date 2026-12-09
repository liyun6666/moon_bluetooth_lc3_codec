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
// Ported and adapted to MoonBit from google/liblc3 (src/tns.c).

///|
/// LC3 Temporal Noise Shaping (TNS) bitstream decoding and all-pole lattice
/// synthesis filter.

///|
priv struct TnsData {
  nfilters : Int32
  rc_order : FixedArray[Int32]
  rc : FixedArray[Int32]
}

///|
/// Quantized reflection coefficient reconstruction values: sin(pi * i / 17) in Q15.
let tns_q_inv : FixedArray[Double] = [
  0.0 / 32768.0,
  6021.0 / 32768.0,
  11837.0 / 32768.0,
  17250.0 / 32768.0,
  22076.0 / 32768.0,
  26149.0 / 32768.0,
  29333.0 / 32768.0,
  31517.0 / 32768.0,
  32628.0 / 32768.0,
]

///|
fn tns_resolve_lpc_weighting(dt : FrameDuration, nbytes : Int32) -> Int32 {
  if nbytes * 8 < 120 * (1 + dt.index()) {
    1
  } else {
    0
  }
}

///|
fn tns_nfilters(dt : FrameDuration, bw : Bandwidth) -> Int32 {
  1 + (if dt.index() >= 1 && bw.index() >= 3 { 1 } else { 0 })
}

///|
fn tns_get_data(
  bits : BitReader,
  dt : FrameDuration,
  bw : Bandwidth,
  nbytes : Int32,
) -> TnsData? {
  let nfilters = tns_nfilters(dt, bw)
  let lpc_weighting = tns_resolve_lpc_weighting(dt, nbytes)
  let rc_order : FixedArray[Int32] = FixedArray::make(2, 0)
  let rc : FixedArray[Int32] = FixedArray::make(16, 0)
  for f = 0; f < nfilters; f = f + 1 {
    let active = bits.get_bit()
    if active == 0 {
      rc_order[f] = 0
      continue
    }
    let ord = 1 +
      bits.get_symbol(
        tns_order_models_low, tns_order_models_range, lpc_weighting,
      )
    if dt.index() <= 1 && ord > 4 {
      return None
    }
    rc_order[f] = ord
    for i = 0; i < ord; i = i + 1 {
      rc[f * 8 + i] = bits.get_symbol(
          tns_coeffs_models_low, tns_coeffs_models_range, i,
        ) -
        8
    }
  }
  Some({ nfilters, rc_order, rc, })
}

///|
fn tns_unquantize_rc(
  rc_q : FixedArray[Int32],
  rc_q_off : Int32,
  order : Int32,
  rc : FixedArray[Double],
  rc_off : Int32,
) -> Unit {
  for i = 0; i < order; i = i + 1 {
    let q = rc_q[rc_q_off + i]
    let mag = tns_q_inv[if q < 0 { -q } else { q }]
    rc[rc_off + i] = if q < 0 { -mag } else { mag }
  }
}

///|
fn tns_synthesize(
  dt : FrameDuration,
  bw : Bandwidth,
  data : TnsData,
  x : FixedArray[Double],
  x_off : Int32,
) -> Unit {
  let rc : FixedArray[Double] = FixedArray::make(16, 0.0)
  for f = 0; f < data.nfilters; f = f + 1 {
    if data.rc_order[f] > 0 {
      tns_unquantize_rc(data.rc, f * 8, data.rc_order[f], rc, f * 8)
    }
  }
  let nfilters = tns_nfilters(dt, bw)
  let nf = encoded_bins(dt, bw.to_srate()) >> (nfilters - 1)
  let mut ie = 3 * (1 + dt.index())
  let s : FixedArray[Double] = FixedArray::make(8, 0.0)
  for f = 0; f < nfilters; f = f + 1 {
    let i0 = ie
    ie = nf * (1 + f)
    if data.rc_order[f] == 0 {
      continue
    }
    let fbase = f * 8
    for i = i0; i < ie; i = i + 1 {
      let mut xi = x[x_off + i] - s[7] * rc[fbase + 7]
      for k = 6; k >= 0; k = k - 1 {
        let rck = rc[fbase + k]
        xi -= s[k] * rck
        s[k + 1] = s[k] + rck * xi
      }
      s[0] = xi
      x[x_off + i] = xi
    }
    for k = 7; k >= data.rc_order[f]; k = k - 1 {
      s[k] = 0.0
    }
  }
}
