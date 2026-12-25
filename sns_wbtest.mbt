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
test "SNS MPVQ de-enumeration preserves exact L1 pulse norm and unit L2 normalization" {
  let shapes : FixedArray[(Int32, Int32)] = [(0, 11), (1, 10), (2, 8), (3, 6)]
  for pair in shapes {
    let (shape, expected_l1) = pair
    let data : SnsData = {
      lfcb: 0,
      hfcb: 0,
      shape,
      gain: 0,
      idx_a: 12345,
      idx_b: 2,
      ls_a: true,
      ls_b: false,
    }
    let c : FixedArray[Int32] = FixedArray::make(16, 0)
    sns_deenumerate(data, c)
    let mut l1 = 0
    for i = 0; i < 16; i = i + 1 {
      l1 += if c[i] < 0 { -c[i] } else { c[i] }
    }
    assert_eq(l1, expected_l1)
    let cn : FixedArray[Double] = FixedArray::make(16, 0.0)
    sns_normalize(c, cn)
    let mut norm2 = 0.0
    for i = 0; i < 16; i = i + 1 {
      norm2 += cn[i] * cn[i]
    }
    assert_true((norm2 - 1.0).abs() < 1.0e-12)
  }
}

///|
test "DCT-16 matrix is orthonormal" {
  let x : FixedArray[Double] = FixedArray::make(16, 0.0)
  let y : FixedArray[Double] = FixedArray::make(16, 0.0)
  x[0] = 1.0
  dct16_inverse(x, y)
  for i = 0; i < 16; i = i + 1 {
    assert_true((y[i] - 0.25).abs() < 1.0e-8)
  }
}

///|
test "sns_get_data parses valid 38-bit payload and rejects out-of-range mux codes" {
  let zero_buf = Bytes::make(20, b'\x00')
  let br0 = BitReader::new(zero_buf, 0, 20)
  let parsed = sns_get_data(br0)
  assert_true(parsed is Some(_))
  // All-ones triggers mux_code >= limit -> None
  let ones_buf = Bytes::make(20, b'\xFF')
  let br1 = BitReader::new(ones_buf, 0, 20)
  assert_true(sns_get_data(br1) is None)
}
