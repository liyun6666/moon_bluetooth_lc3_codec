# moon_bluetooth_lc3_codec

Pure-MoonBit implementation of the **Bluetooth LE Audio Low Complexity Communication Codec (LC3)**, conforming to **Bluetooth SIG LC3 Specification v1.0** and **ETSI TS 103 634** (non-HR profile), with zero C/FFI runtime dependencies across `wasm-gc`, `wasm`, `js`, and `native` targets.

## Features (`0.2.7`)

- **Complete LC3 Encoder Pipeline**:
  - Dual-end bitstream writer & 24-bit arithmetic range encoder with carry propagation and `ac_terminate` (`bits_enc.mbt`)
  - Time-domain transient attack detector (`attdet.mbt`)
  - Forward MDCT with analysis windowing and input downsampling scaling (`mdct.mbt`)
  - 64-band energy estimation, near-Nyquist detection, and two-stage effective bandwidth detector (`energy.mbt`, `bwdet.mbt`)
  - SNS scale factor computation, attack smoothing, 32x8 LF/HF codebook search, forward DCT-16, 4-candidate MPVQ pulse search, enumeration, and 38-bit packing (`sns.mbt`)
  - TNS sub-divided normalized autocorrelation, Levinson-Durbin LPC recursion, low-bitrate weighting, reflection coefficient quantization, and forward lattice filtering (`tns.mbt`)
  - LTPF 50 Hz high-pass biquad, 12.8/6.4 kHz resampling, pitch correlation search, fractional-delay pitch refinement, and activation hysteresis (`ltpf.mbt`)
  - Spectral global gain rate-control loop (`estimate_gain`, `compute_nbits`, `adjust_gain`), residual/LSB encoding, and comfort noise estimation (`spec.mbt`)
  - Single-channel `Encoder` and 1-8 channel `MultiChannelEncoder` (S16/S24/Float64, `disable_ltpf`, `sr_pcm >= sr` downsampling; `encoder.mbt`)
- **Complete LC3 Decoder Pipeline**:
  - Dual-end bitstream reader & 24-bit arithmetic range decoder (`bits.mbt`)
  - Context-adaptive spectral decoding, residual & LSB refinement, and comfort noise filling (`spec.mbt`)
  - TNS all-pole lattice synthesis (`tns.mbt`), SNS MPVQ de-enumeration & inverse DCT-16 shaping (`sns.mbt`)
  - Mixed-radix FFT (`5 * 3^n3 * 2^n2`) & IMDCT overlap-add with upsampling (`mdct.mbt`)
  - LTPF fractional-delay postfilter (`ltpf.mbt`) and PLC packet loss concealment (`plc.mbt`)
  - Single-channel `Decoder` and 1-8 channel `MultiChannelDecoder` (S16/S24/Float64, slice decoding, single-frame & block-level PLC; `decoder.mbt`)
- **Containers, CLI, Benchmarks & Browser Wasm-GC Playground**:
  - Standard `.lc3` (`0xCC1C`) container reader & writer with delay compensation and direct `WAV <-> .lc3` transcoding across S16, S24, and IEEE float (`Lc3File::{from_wav, from_pcm_s16, from_pcm_s24, from_pcm_f64, decode_to_wav, decode_to_wav_s24, decode_to_wav_f32}`; `lc3bin.mbt`)
  - RIFF/WAVE 16-bit PCM, 24-bit PCM (`S24_3LE` & `WAVE_FORMAT_EXTENSIBLE`), and 32/64-bit IEEE float encoders & parsers (`wav.mbt`)
  - End-to-end demo (`cmd/main`), multi-target benchmark (`cmd/bench`, [BENCHMARK.md](BENCHMARK.md)), and client-side Wasm-GC WebAudio playground (`cmd/wasm_demo`, [docs/index.html](docs/index.html))
- **Supported Parameters**: 8/16/24/32/48 kHz (upsampling on decode, downsampling on encode), 7.5/10 ms (LC3) + 2.5/5 ms (LC3plus non-HR), 1-8 interleaved channels, 20-400 bytes/frame.

## Installation

```bash
moon add liyun6666/moon_bluetooth_lc3_codec
```

## Quick Start

```moonbit
let enc = @moon_bluetooth_lc3_codec.Encoder::new(Dt10m, Sr16k)
let dec = @moon_bluetooth_lc3_codec.Decoder::new(Dt10m, Sr16k)
let ns = enc.frame_samples()
let pcm : FixedArray[Int32] = FixedArray::make(ns, 0)
let frame = enc.encode_s16(pcm, 40)
let out : FixedArray[Int32] = FixedArray::make(ns, 0)
let status = dec.decode_s16(frame, out)
```

Encode a WAV buffer (or raw PCM) into a standard `.lc3` binary container and decode back to WAV:

```moonbit
let lc3 = @moon_bluetooth_lc3_codec.Lc3File::from_wav(wav_in, Dt10m, 32000)
let parsed = @moon_bluetooth_lc3_codec.Lc3File::parse(lc3.to_bytes())
let wav_bytes = parsed.decode_to_wav()
```

## Verification & Runnable Commands

```bash
moon run cmd/main                                    # End-to-end encode/decode/PLC/WAV24 demo
moon run cmd/bench --release                         # 6-profile multi-target benchmark
moon build cmd/wasm_demo --target wasm-gc --release  # 291.8 KB Wasm-GC, 0 host imports
moon check --deny-warn
moon info
moon test --target wasm-gc --deny-warn
moon test --target wasm --deny-warn
moon test --target js --deny-warn
moon test --target native --deny-warn
```

### Bidirectional Interoperability Against `google/liblc3` (106 Tests Across 4 Targets)

- **Standard LC3 decoder differential suite (`differential_test.mbt`)**: 11 `7.5/10 ms` streams encoded by `elc3` and decoded by `dlc3` (8-48 kHz, high-rate LSB, stereo, 16->48 kHz upsampling, 2-frame PLC & recovery). All 11 satisfy `Max Abs Diff <= 1 LSB` and `RMS <= 0.05 LSB`.
- **LC3plus non-HR decoder differential suite (`differential_lc3plus_test.mbt`)**: 9 `2.5/5 ms` streams cross-checked against `elc3` / `dlc3` / `lc3_decode` PLC oracle (8-48 kHz, LSB, stereo, 16->48 kHz upsampling, 2-frame PLC & recovery). All 9 satisfy `Max Abs Diff <= 1 LSB` and `RMS <= 0.05 LSB`.
- **Standard LC3 encoder interoperability suite (`interop_test.mbt`)**: 13 `7.5/10 ms` scenarios cross-validated against `elc3` and decoded by `dlc3` (8-48 kHz, LSB mode, stereo, 48->16 kHz downsampling, transient bursts, silence, voiced LTPF). All 13 decode with `0` errors; 11/13 are **100.0% byte-for-byte identical** to `elc3`, and the remaining 2 (`sr48k_7m5_128k_mono`, `sr48k_10m_160k_stereo`) match 97.67% and >99% of bytes respectively with SNR within 0.01 dB of `liblc3`.
- **LC3plus non-HR encoder interoperability suite (`interop_lc3plus_test.mbt`)**: 16 `2.5/5 ms` scenarios cross-validated against `elc3` and `dlc3` (8-48 kHz, stereo, LSB, 48->16 kHz downsampling, transient, voiced LTPF, silence). All 16 decode with `0` errors (`Max Abs Diff <= 1 LSB`, `RMS <= 0.056 LSB`); 11/16 are **100.00% byte-for-byte identical**. On `f0` of 4 cases, `google/liblc3`'s `detect_pitch` (`src/ltpf.c:601`) produces `rm / sqrt(e0 * 0.0) = +inf > 0.6`; this port guards `prod <= 0.0` to avoid the phantom `pitch_present` bit, achieving equal or higher SNR.
- **Container & buffer bounds / fuzz testing (`container_test.mbt`, `edge_cases_test.mbt`)**: 16/24-bit PCM and 32/64-bit IEEE float WAV parsing (including `WAVE_FORMAT_EXTENSIBLE`) + byte-identical 24-bit WAV `elc3` / `dlc3 -b 24` parity, all 20 `(dt, sr)` configs, full-scale square waves, `NaN`/out-of-range floats, container/slice/EOF overflow guards, `offset`/`stride` validation before state mutation across all encode/decode/PLC entry points, 120+ malformed/random frame fuzz cases, and 640-frame strided sentinel fuzzing (**106/106** tests passing on `wasm-gc`, `wasm`, `js`, and `native` under `moonc v1.0.0-rc3`).

### Engineering & Verification Loop

- **Differential C Oracle Harness**: Automated offline cross-checking against compiled `google/liblc3` (`elc3`/`dlc3`) caught a 48 kHz SNS attack-smoothing off-by-one bug during `0.2.0` development (raising standard `7.5/10 ms` byte-exactness from 9/13 to 11/13) and isolated upstream `liblc3`'s `f0` `0.0`-division `+inf` pitch-detection quirk on `2.5/5 ms` frames.
- **V8 CPU Profiling Loop**: Node.js `--cpu-prof` sampling pinpointed 59.7% of JS encoder time + 12.1% GC overhead to boxed `BigInt` allocations in `ltpf_dot`; proving `|sum| <= 2^41 << 2^53` enabled exact IEEE-754 `Double` integer accumulation (**4.18x** JS encode speedup, zero bit-exactness drift).
- **Fuzz & Bounds Regression Suite**: Malformed container and strided sentinel fuzzing caught and prevented signed 32-bit WAV chunk-size wraparound, `.lc3` negative/upsampled `total_samples` overflow, 1-byte truncated EOF frame headers, and `NaN` float state poisoning.

### Performance Summary (Measured at `0.2.2` Baseline, Node v22.20.0, i7-13650HX)

See [BENCHMARK.md](BENCHMARK.md) for full methodology, V8 `--cpu-prof` JS optimization details, and same-session C `google/liblc3` comparison (5-run median for `wasm-gc`/`js`, 7-run median for C `-O2`):

| Backend | Artifact | Encode RTF (Speed) | Decode RTF (Speed) | Ratio vs C `liblc3 -O2` |
| :--- | :---: | :---: | :---: | :---: |
| C `liblc3` (`gcc -O2`, scalar) | - | 0.0024-0.0133 (75.2x-410.8x RT) | 0.0006-0.0053 (190.1x-1587.8x RT) | 1.0x |
| `wasm-gc` (Node v22) | 289,923 B (0 imports) | 0.0133-0.0375 (26.6x-75.4x RT) | 0.0038-0.0131 (76.5x-262.3x RT) | 2.8x-7.2x enc / 2.4x-6.1x dec |
| `js` (Node v22) | 481,876 B | 0.0324-0.1265 (7.9x-30.9x RT) | 0.0068-0.0339 (29.5x-147.4x RT) | 2.3x-4.1x slower than `wasm-gc` enc |

Note: Switching `ltpf_dot` in `ltpf.mbt` from `Int64` to exact IEEE-754 `Double` integer accumulation sped up 2000-frame JS `sr16k_10m_32k_mono` encoding from `3375.42 ms` to `806.83 ms` (**4.18x** speedup) while keeping all 6 checksums identical across C, `wasm-gc`, and `js`.

## Browser Wasm-GC Audio Playground

- **Live Demo (GitHub Pages)**: <https://liyun6666.github.io/moon_bluetooth_lc3_codec/>
- **Local Preview**: Serve `docs/` over HTTP (e.g. `python -m http.server 8765 --directory docs`) in a WebAssembly GC-capable browser (Chrome 119+ / Edge 119+ / Firefox 120+ / Safari 18.2+) to encode/decode test signals, local `.wav`, or external `.lc3` files with adjustable bitrate, frame duration, and simulated PLC packet loss.

## Scope Boundaries & Release Notes

- **Non-goals**: No BLE HCI/ISO wireless stack, no runtime C/FFI dependencies (`liblc3` is offline reference/benchmark only), and no LC3plus HR high-resolution mode (96 kHz / 48 kHz HR).
- **CI & Package History Notes**:
  - Tag `v0.2.0` CI run `51075444073` failed on `moon 0.1.20261207` (`Error: [0027]` in `cmd/wasm_demo/moon.pkg`); fixed in `v0.2.1` and superseded by `v0.2.7` (`106/106` tests across `wasm-gc`/`wasm`/`js`/`native`, `--deny-warn`, `.mbti` check, `actions/checkout@v7`).
  - Earlier Mooncakes entries `liyun6666/moon_lc3@0.1.0` and `liyun6666/bluetooth_lc3_codec@0.1.0` are historical pre-rename snapshots of this single GitHub repository (`liyun6666/moon_bluetooth_lc3_codec`) and have been marked deprecated on Mooncakes.

## Documentation

- [goal.md](goal.md) - `0.1.0` and `0.2.0` engineering milestones and acceptance evidence
- [PROPOSAL.md](PROPOSAL.md) - Hackathon proposal summary
- [BENCHMARK.md](BENCHMARK.md) - Multi-target RTF benchmark report
- [CHANGELOG.md](CHANGELOG.md) - Release history

## References & Attribution

This library implements the Bluetooth SIG LC3 v1.0 / ETSI TS 103 634 standard. Algorithmic structure, normative lookup tables, and bidirectional reference tests are ported/adapted from and cross-checked against:

- **google/liblc3** - https://github.com/google/liblc3 (Copyright 2022 Google LLC, Apache-2.0)

## License

Licensed under the [Apache License, Version 2.0](LICENSE) (verbatim official text). See [NOTICE](NOTICE) and per-file headers for attribution details.
