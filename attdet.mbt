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
// Ported and adapted to MoonBit from google/liblc3 (src/attdet.c).

///|
/// Time-domain transient attack detector used by LC3 SNS smoothing.

///|
priv struct AttDetState {
  mut en1 : Int32
  mut an1 : Int32
  mut p_att : Int32
}

///|
fn AttDetState::new() -> AttDetState {
  { en1: 0, an1: 0, p_att: 0, }
}

///|
/// Run time-domain attack detection on 16-bit PCM samples `x[x_off .. x_off + ns]`.
///
/// Requires 4 prior samples for 32 kHz and 6 prior samples for 48 kHz (`x_off >= 6`).
fn attdet_run(
  dt : FrameDuration,
  sr : SampleRate,
  nbytes : Int32,
  state : AttDetState,
  x : FixedArray[Int32],
  x_off : Int32,
) -> Bool {
  if dt.index() < Dt7m5.index() || sr.index() < Sr32k.index() {
    return false
  }
  let (min_b, max_b) = match (dt, sr) {
    (Dt7m5, Sr32k) => (61, 149)
    (Dt7m5, Sr48k) => (75, 149)
    (Dt10m, Sr32k) => (81, 0x7FFFFFFF)
    (Dt10m, Sr48k) => (100, 0x7FFFFFFF)
    _ => return false
  }
  if nbytes < min_b || nbytes > max_b {
    return false
  }
  let nblk = if dt == Dt7m5 { 3 } else { 4 }
  let e : FixedArray[Int32] = FixedArray::make(4, 0)
  let mut pos = x_off
  for i = 0; i < nblk; i = i + 1 {
    let mut ei = 0
    if sr == Sr32k {
      let mut xn2 = (x[pos - 4] + x[pos - 3]) >> 1
      let mut xn1 = (x[pos - 2] + x[pos - 1]) >> 1
      for _j = 0; _j < 40; _j = _j + 1 {
        let xn = (x[pos] + x[pos + 1]) >> 1
        let xf = (3 * xn - 4 * xn1 + xn2) >> 3
        ei += (xf * xf) >> 5
        xn2 = xn1
        xn1 = xn
        pos += 2
      }
    } else {
      let mut xn2 = (x[pos - 6] + x[pos - 5] + x[pos - 4]) >> 2
      let mut xn1 = (x[pos - 3] + x[pos - 2] + x[pos - 1]) >> 2
      for _j = 0; _j < 40; _j = _j + 1 {
        let xn = (x[pos] + x[pos + 1] + x[pos + 2]) >> 2
        let xf = (3 * xn - 4 * xn1 + xn2) >> 3
        ei += (xf * xf) >> 5
        xn2 = xn1
        xn1 = xn
        pos += 3
      }
    }
    e[i] = ei
  }
  let mut p_att = 0
  for i = 0; i < nblk; i = i + 1 {
    let prev_decay = state.an1 >> 2
    let ai = if prev_decay > state.en1 { prev_decay } else { state.en1 }
    state.en1 = e[i]
    state.an1 = ai
    if e[i] >> 3 > ai + (ai >> 4) {
      p_att = i + 1
    }
  }
  let att = state.p_att >= 1 + (nblk >> 1) || p_att > 0
  state.p_att = p_att
  att
}
