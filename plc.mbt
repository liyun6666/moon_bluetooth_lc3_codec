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
// Ported and adapted to MoonBit from google/liblc3 (src/plc.c).

///|
/// LC3 Packet Loss Concealment (PLC): spectral sign scrambling and progressive
/// frame attenuation across consecutive lost or corrupted frames.

///|
priv struct PlcState {
  mut seed : Int32
  mut count : Int32
  mut alpha : Double
}

///|
fn PlcState::new() -> PlcState {
  { seed: 24607, count: 1, alpha: 1.0, }
}

///|
fn PlcState::suspend(self : PlcState) -> Unit {
  self.count = 1
  self.alpha = 1.0
}

///|
fn PlcState::synthesize(
  self : PlcState,
  dt : FrameDuration,
  sr : SampleRate,
  x : FixedArray[Double],
  x_off : Int32,
  y : FixedArray[Double],
  y_off : Int32,
) -> Unit {
  let ne = encoded_bins(dt, sr)
  let decay = if self.count < 4 {
    1.0
  } else if self.count < 8 {
    0.9
  } else {
    0.85
  }
  let alpha = self.alpha * decay
  let mut seed = self.seed
  for i = 0; i < ne; i = i + 1 {
    seed = (16831 + seed * 12821) & 0xFFFF
    let xi = x[x_off + i]
    y[y_off + i] = alpha * (if (seed & 0x8000) != 0 { -xi } else { xi })
  }
  self.seed = seed
  self.alpha = alpha
  self.count += 1
}
