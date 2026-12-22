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
// Ported and adapted to MoonBit from google/liblc3 (src/bwdet.c).

///|
/// Two-stage effective audio bandwidth detector for LC3 encoding.

///|
/// Bandwidth candidate search regions `(is, ie)` flattened as `[dt][bwn-1][bw]`.
let bwdet_regions_2m5 : FixedArray[Int32] = [
  24, 35, 0, 0, 0, 0, 0, 0, 24, 33, 35, 40, 0, 0, 0, 0, 24, 32, 33, 39, 39, 43, 0,
  0, 22, 30, 31, 36, 37, 41, 41, 44,
]

///|
let bwdet_regions_5m : FixedArray[Int32] = [
  39, 50, 0, 0, 0, 0, 0, 0, 35, 45, 47, 52, 0, 0, 0, 0, 34, 43, 44, 50, 50, 54, 0,
  0, 32, 41, 42, 47, 48, 52, 52, 55,
]

///|
let bwdet_regions_7m5 : FixedArray[Int32] = [
  51, 64, 0, 0, 0, 0, 0, 0, 45, 56, 58, 64, 0, 0, 0, 0, 42, 52, 53, 59, 60, 64, 0,
  0, 40, 49, 51, 56, 57, 61, 61, 64,
]

///|
let bwdet_regions_10m : FixedArray[Int32] = [
  53, 64, 0, 0, 0, 0, 0, 0, 47, 57, 59, 64, 0, 0, 0, 0, 44, 53, 54, 60, 60, 64, 0,
  0, 41, 50, 51, 56, 57, 61, 61, 64,
]

///|
let bwdet_l_table : FixedArray[Int32] = [
  4, 4, 3, 1, 4, 4, 3, 1, 4, 4, 3, 2, 4, 4, 3, 1,
]

///|
let bwdet_tc_table : FixedArray[Double] = [
  31.62277660, 199.52623150, 100.0, 100.0,
]

///|
/// Detect the effective coded bandwidth from per-band energies `e`.
fn bwdet_run(
  dt : FrameDuration,
  sr : SampleRate,
  e : FixedArray[Double],
) -> Bandwidth {
  let bwn = sr.index()
  if bwn <= 0 {
    return Nb
  }
  let regions = match dt {
    Dt2m5 => bwdet_regions_2m5
    Dt5m => bwdet_regions_5m
    Dt7m5 => bwdet_regions_7m5
    Dt10m => bwdet_regions_10m
  }
  let row_off = (bwn - 1) * 8
  let mut bw0 = 0
  for bw = 0; bw < bwn; bw = bw + 1 {
    let i_start = regions[row_off + bw * 2]
    let i_end = regions[row_off + bw * 2 + 1]
    let n = i_end - i_start
    let mut se = 0.0
    for i = i_start; i < i_end; i = i + 1 {
      se += e[i]
    }
    let thresh = if bw == 0 { 20.0 } else { 10.0 }
    if se >= thresh * n.to_double() {
      bw0 = bw + 1
    }
  }
  let mut hold = bw0 >= bwn
  if !hold {
    let i0 = regions[row_off + bw0 * 2]
    let l = bwdet_l_table[dt.index() * 4 + bw0]
    let tc = bwdet_tc_table[bw0]
    let mut i = i0 - l + 1
    while !hold && i <= i0 + 1 {
      if e[i - l] > tc * e[i] {
        hold = true
      }
      i += 1
    }
  }
  if hold {
    Bandwidth::from_index(bw0)
  } else {
    Bandwidth::from_index(bwn)
  }
}
