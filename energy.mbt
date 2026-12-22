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
// Ported and adapted to MoonBit from google/liblc3 (src/energy.c).

///|
/// Per-band spectral energy estimation and near-Nyquist energy detection.

///|
/// Compute mean squared MDCT energy per SNS band into `e[0..nb]`.
/// Returns `true` when near-Nyquist energy flag (`nn_flag`) is triggered.
fn energy_compute(
  dt : FrameDuration,
  sr : SampleRate,
  x : FixedArray[Double],
  x_off : Int32,
  e : FixedArray[Double],
) -> Bool {
  let table_idx = dt.index() * 5 + sr.index()
  let nb = num_bands_table[table_idx]
  let lim_off = band_lim_offsets[table_idx]
  let tail_bands = match dt {
    Dt2m5 => 2
    Dt5m => 3
    Dt7m5 => 4
    Dt10m => 2
  }
  let iband_h = nb - tail_bands
  let mut e_low = 0.0
  let mut e_high = 0.0
  let mut i = band_lim_data[lim_off]
  for ib = 0; ib < nb; ib = ib + 1 {
    let ie = band_lim_data[lim_off + ib + 1]
    let n = ie - i
    let mut sx2 = 0.0
    while i < ie {
      let v = x[x_off + i]
      sx2 += v * v
      i += 1
    }
    let eb = sx2 / n.to_double()
    e[ib] = eb
    if ib >= iband_h {
      e_high += eb
    } else {
      e_low += eb
    }
  }
  e_high > 30.0 * e_low
}
