# moon_bluetooth_lc3_codec

Pure-MoonBit implementation of the **Bluetooth LE Audio Low Complexity Communication Codec (LC3)**, conforming to **Bluetooth SIG LC3 Specification v1.0** and **ETSI TS 103 634** (non-HR profile), with zero C/FFI runtime dependencies across `wasm-gc`, `js`, and `native` targets.

## Features (`0.1.0`)

- **Complete LC3 Decoder Pipeline**:
  - Dual-end bitstream reader & 24-bit arithmetic range decoder (`bits.mbt`)
  - Coded bandwidth decoding (`NB` / `WB` / `SSWB` / `SWB` / `FB`)
  - Context-adaptive 2-tuple spectral entropy decoding, residual & high-rate LSB refinement, global gain reconstruction ($10^{g/28}$), and comfort noise filling (`spec.mbt`)
  - Temporal Noise Shaping (TNS) arithmetic parameter decoding & all-pole lattice synthesis (`tns.mbt`)
  - Spectral Noise Shaping (SNS) MPVQ de-enumeration, 16-point inverse DCT-II, 16→64 band interpolation, and spectral envelope synthesis (`sns.mbt`)
  - Mixed-radix FFT ($5 \cdot 3^{n_3} \cdot 2^{n_2}$) and Inverse MDCT with synthesis windowing, overlap-add, and optional output upsampling (`mdct.mbt`)
  - Long-Term Postfilter (LTPF) fractional-delay zero-pole synthesis with frame-boundary cross-fading (`ltpf.mbt`)
  - Packet Loss Concealment (PLC) with PRNG spectral sign scrambling and progressive frame attenuation (`plc.mbt`)
- **Supported Stream Parameters**:
  - Sample rates: **8 kHz, 16 kHz, 24 kHz, 32 kHz, 48 kHz** (plus upsampling, e.g. 16 kHz → 48 kHz)
  - Frame durations: **7.5 ms, 10 ms** (standard Bluetooth LE Audio LC3), plus **2.5 ms, 5 ms** (LC3plus non-HR)
  - Channels: **1 to 8 interleaved channels** (`MultiChannelDecoder`)
  - Output PCM formats: **S16**, **S24**, and normalized **Float64** (`[-1.0, 1.0]`)
- **Container & Audio I/O**:
  - Standard `.lc3` binary file container parser (`0xCC1C` header + delay-compensated decoding, `lc3bin.mbt`)
  - Canonical 16-bit PCM RIFF/WAVE encoder and parser (`wav.mbt`)

## Installation

```bash
moon add liyun6666/moon_bluetooth_lc3_codec
```

## Quick Start

```mbt check
///|
test "decode LC3 frame" {
  let dec = @moon_bluetooth_lc3_codec.Decoder::new(Dt10m, Sr16k)
  let pcm = FixedArray::make(dec.frame_samples(), 0)
  // Decode a 40-byte (32 kbps, 10 ms) LC3 frame or invoke PLC on packet loss:
  let status = dec.decode_plc_s16(pcm)
  assert_eq(status, PlcConcealed)
}
```

To decode a complete `.lc3` file buffer into a 16-bit PCM WAV buffer:

```moonbit nocheck
///|
fn decode_lc3_file(
  raw_lc3 : Bytes,
) -> Bytes raise @moon_bluetooth_lc3_codec.Lc3Error {
  let lc3 = @moon_bluetooth_lc3_codec.Lc3File::parse(raw_lc3)
  lc3.decode_to_wav()
}
```

## Runnable Example & Verification

Run the built-in CLI demo (decodes a real `google/liblc3`-encoded 16 kHz / 10 ms / 32 kbps `.lc3` stream and checks PLC concealment):

```bash
moon run cmd/main
```

Run the full test suite (41 unit + whitebox + README doctest + `google/liblc3` differential tests) across all backends:

```bash
moon check --deny-warn
moon test --target wasm-gc
moon test --target js
moon test --target native
```

### Differential Verification Against `google/liblc3`

`differential_test.mbt` cross-validates `moon_bluetooth_lc3_codec` sample-by-sample against bitstreams encoded by `google/liblc3`'s `elc3` and decoded by `dlc3` across 11 scenarios:

| Test Case | Sample Rate | Frame | Bitrate | Ch | Max Abs Diff | RMS Error |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: |
| `sr8k_10m_24k_mono` | 8 kHz | 10 ms | 24 kbps | 1 | ≤ 1 LSB | ≤ 0.05 LSB |
| `sr16k_10m_32k_mono` | 16 kHz | 10 ms | 32 kbps | 1 | ≤ 1 LSB | ≤ 0.05 LSB |
| `sr16k_7m5_32k_mono` | 16 kHz | 7.5 ms | 32 kbps | 1 | ≤ 1 LSB | ≤ 0.05 LSB |
| `sr24k_10m_48k_mono` | 24 kHz | 10 ms | 48 kbps | 1 | ≤ 1 LSB | ≤ 0.05 LSB |
| `sr32k_10m_64k_mono` | 32 kHz | 10 ms | 64 kbps | 1 | ≤ 1 LSB | ≤ 0.05 LSB |
| `sr48k_10m_96k_mono` | 48 kHz | 10 ms | 96 kbps | 1 | ≤ 1 LSB | ≤ 0.05 LSB |
| `sr48k_7m5_128k_mono` | 48 kHz | 7.5 ms | 128 kbps | 1 | ≤ 1 LSB | ≤ 0.05 LSB |
| `sr16k_10m_96k_lsb` (LSB mode) | 16 kHz | 10 ms | 96 kbps | 1 | ≤ 1 LSB | ≤ 0.05 LSB |
| `sr48k_10m_160k_stereo` | 48 kHz | 10 ms | 160 kbps | 2 | ≤ 1 LSB | ≤ 0.05 LSB |
| `sr16k_to_48k_upsample` | 16→48 kHz | 10 ms | 32 kbps | 1 | ≤ 1 LSB | ≤ 0.05 LSB |
| `plc_2_lost_frames_and_recovery` | 16 kHz | 10 ms | 32 kbps | 1 | ≤ 1 LSB | ≤ 0.05 LSB |

## Roadmap

- **`0.1.0` (Current)**: Complete pure-MoonBit LC3 decoder (8–48 kHz, 2.5/5/7.5/10 ms, mono/stereo, upsampling), PLC, `.lc3` & `.wav` container codecs, CLI demo, multi-target CI, and `google/liblc3` differential verification.
- **`0.2.0` (Planned)**: Complete pure-MoonBit LC3 encoder (forward MDCT, attack & bandwidth detectors, SNS VQ/PVQ codebook search, TNS LPC Levinson-Durbin analysis, LTPF pitch analysis, global gain rate loop, and arithmetic encoder), bidirectional `moon_bluetooth_lc3_codec <-> google/liblc3` interop suite, and Wasm browser audio playground.

## References & Attribution

This library implements the Bluetooth SIG LC3 v1.0 / ETSI TS 103 634 standard. Algorithmic structure, normative lookup tables, and golden reference validation are derived from and cross-checked against:

- **google/liblc3** — <https://github.com/google/liblc3> (Copyright 2022 Google LLC, licensed under Apache-2.0)

## License

Licensed under the [Apache License, Version 2.0](LICENSE). See [NOTICE](NOTICE) for attribution details.
