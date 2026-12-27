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
test "TNS synthesis inverts all-zero forward lattice filter accurately" {
  // Construct a synthetic 80-bin 8kHz 10ms spectrum, apply forward lattice filter,
  // then verify tns_synthesize recovers the original spectrum to < 1e-12.
  let orig : FixedArray[Double] = FixedArray::make(80, 0.0)
  let work : FixedArray[Double] = FixedArray::make(80, 0.0)
  for i = 0; i < 80; i = i + 1 {
    let v = (i % 11 - 5).to_double() * 1.25
    orig[i] = v
    work[i] = v
  }
  let rc_order : FixedArray[Int32] = [3, 0]
  let rc_q : FixedArray[Int32] = [
    4, -3, 2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  ]
  let rc : FixedArray[Double] = FixedArray::make(8, 0.0)
  tns_unquantize_rc(rc_q, 0, 3, rc, 0)
  // Forward lattice on bins [12..80)
  let st : FixedArray[Double] = FixedArray::make(8, 0.0)
  for i = 12; i < 80; i = i + 1 {
    let mut xi = work[i]
    let mut s1 = xi
    for k = 0; k < 3; k = k + 1 {
      let s0 = st[k]
      st[k] = s1
      s1 = rc[k] * xi + s0
      xi += rc[k] * s0
    }
    work[i] = xi
  }
  let data : TnsData = { nfilters: 1, lpc_weighting: 0, rc_order, rc: rc_q, }
  let rc_buf : FixedArray[Double] = FixedArray::make(16, 0.0)
  tns_synthesize_scratch(Dt10m, Nb, data, work, 0, rc_buf)
  for i = 0; i < 80; i = i + 1 {
    assert_true((work[i] - orig[i]).abs() < 1.0e-12)
  }
}

///|
test "TNS zero-order filter is a no-op and nfilters scales with bandwidth" {
  assert_eq(tns_nfilters(Dt10m, Nb), 1)
  assert_eq(tns_nfilters(Dt10m, Sswb), 1)
  assert_eq(tns_nfilters(Dt10m, Swb), 2)
  assert_eq(tns_nfilters(Dt10m, Fb), 2)
  assert_eq(tns_nfilters(Dt2m5, Fb), 1)
  // Zero bits in backward stream -> 0-order inactive TNS
  let buf = Bytes::make(20, b'\x00')
  let br = BitReader::new(buf, 0, 20)
  let parsed = tns_get_data(br, Dt10m, Fb, 80)
  match parsed {
    None => fail("expected valid inactive TNS")
    Some(d) => {
      assert_eq(d.nfilters, 2)
      assert_eq(d.rc_order[0], 0)
      assert_eq(d.rc_order[1], 0)
    }
  }
}
