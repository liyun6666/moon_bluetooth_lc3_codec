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

///|
test "normative band limits are strictly monotonic and end at encoded_bins" {
  let dts : FixedArray[FrameDuration] = [Dt2m5, Dt5m, Dt7m5, Dt10m]
  let srs : FixedArray[SampleRate] = [Sr8k, Sr16k, Sr24k, Sr32k, Sr48k]
  for dt in dts {
    for sr in srs {
      let idx = dt.index() * 5 + sr.index()
      let nb = num_bands_table[idx]
      assert_true(nb > 0 && nb <= LC3_MAX_BANDS)
      let off = band_lim_offsets[idx]
      assert_eq(band_lim_data[off], 0)
      for i = 0; i < nb; i = i + 1 {
        assert_true(band_lim_data[off + i] < band_lim_data[off + i + 1])
      }
      assert_eq(band_lim_data[off + nb], encoded_bins(dt, sr))
    }
  }
}

///|
test "arithmetic coding probability models partition 1024 exactly" {
  // TNS order models (2 models)
  for m = 0; m < 2; m = m + 1 {
    let base = m * 17
    assert_eq(tns_order_models_low[base], 0)
    assert_eq(
      tns_order_models_low[base + 16] + tns_order_models_range[base + 16],
      1024,
    )
  }
  // TNS coeff models (8 models)
  for m = 0; m < 8; m = m + 1 {
    let base = m * 17
    assert_eq(tns_coeffs_models_low[base], 0)
    assert_eq(
      tns_coeffs_models_low[base + 16] + tns_coeffs_models_range[base + 16],
      1024,
    )
  }
  // Spectrum models (64 models)
  for m = 0; m < 64; m = m + 1 {
    let base = m * 17
    assert_eq(spectrum_models_low[base], 0)
    for s = 0; s < 16; s = s + 1 {
      assert_eq(
        spectrum_models_low[base + s] + spectrum_models_range[base + s],
        spectrum_models_low[base + s + 1],
      )
    }
    assert_eq(
      spectrum_models_low[base + 16] + spectrum_models_range[base + 16],
      1024,
    )
  }
}

///|
test "SNS, MDCT, and LTPF table dimensions match specification" {
  assert_eq(sns_lfcb.length(), 256)
  assert_eq(sns_hfcb.length(), 256)
  assert_eq(sns_vq_gain_offsets.length(), 4)
  assert_eq(sns_vq_gains.length(), 18)
  assert_eq(sns_mpvq_offsets.length(), 176)
  assert_eq(spectrum_lookup.length(), 4096)
  assert_eq(fft_bf3_0_re.length(), 30)
  assert_eq(fft_bf3_1_re.length(), 90)
  assert_eq(fft_bf2_n2.length(), 15)
  assert_eq(mdct_rot_n4.length(), 20)
  assert_eq(mdct_win_len.length(), 20)
  assert_eq(ltpf_widths.length(), 5)
  assert_eq(ltpf_cnum_data.length(), 136)
  assert_eq(ltpf_cden_data.length(), 136)
  // Verify MDCT window lengths equal NS + ND
  let dts : FixedArray[FrameDuration] = [Dt2m5, Dt5m, Dt7m5, Dt10m]
  let srs : FixedArray[SampleRate] = [Sr8k, Sr16k, Sr24k, Sr32k, Sr48k]
  for dt in dts {
    for sr in srs {
      let idx = dt.index() * 5 + sr.index()
      assert_eq(
        mdct_win_len[idx],
        frame_samples(dt, sr) + mdct_delay_samples(dt, sr),
      )
      assert_eq(mdct_rot_n4[idx], frame_samples(dt, sr) / 2)
    }
  }
}
