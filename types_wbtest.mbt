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
test "bandwidth index roundtrip and pcm saturation" {
  assert_eq(Bandwidth::from_index(0).index(), 0)
  assert_eq(Bandwidth::from_index(4).to_srate(), Sr48k)
  assert_eq(sat16(40000), 32767)
  assert_eq(sat16(-40000), -32768)
  assert_eq(sat24(9000000), 8388607)
  assert_eq(sat24(-9000000), -8388608)
}
