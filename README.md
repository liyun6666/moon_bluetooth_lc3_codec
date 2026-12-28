# moon_bluetooth_lc3_codec

[![CI](https://github.com/liyun6666/moon_bluetooth_lc3_codec/actions/workflows/ci.yml/badge.svg)](https://github.com/liyun6666/moon_bluetooth_lc3_codec/actions/workflows/ci.yml)
[![Mooncakes](https://img.shields.io/badge/mooncakes.io-v0.3.4-1d5bbf)](https://mooncakes.io/docs/liyun6666/moon_bluetooth_lc3_codec)
[![Live Wasm-GC Workbench](https://img.shields.io/badge/Live_Demo-Wasm--GC_Workbench-157347)](https://liyun6666.github.io/moon_bluetooth_lc3_codec/)
[![License](https://img.shields.io/badge/License-Apache_2.0-slate)](LICENSE)

Pure-MoonBit implementation of the **Bluetooth LE Audio Low Complexity Communication Codec (LC3)**, conforming to **Bluetooth SIG LC3 Specification v1.0** and **ETSI TS 103 634** (non-HR profile), with zero C/FFI runtime dependencies across `wasm-gc`, `wasm`, `js`, and `native` targets.

- **Live Wasm-GC Audio & Bitstream Workbench**: <https://liyun6666.github.io/moon_bluetooth_lc3_codec/>
- **Mooncakes Package & API Docs**: <https://mooncakes.io/docs/liyun6666/moon_bluetooth_lc3_codec>

## Codec Signal-Processing Architecture

```mermaid
flowchart LR
  subgraph Input["Audio Input / Container"]
    PCMIn["PCM S16 / S24 / Float64<br/>WAV (16 / 24 / 32f / 64f)"]
  end

  subgraph Enc["Pure-MoonBit LC3 Encoder"]
    TD["Time Frontend<br/>AttDet + LTPF Pitch Analysis"]
    MDCT["Forward MDCT<br/>Window + Downsampling"]
    FE["64-Band Energy + BWDet<br/>SNS VQ/MPVQ + TNS LPC"]
    RC["Global Gain Rate Loop<br/>Residual/LSB + Dual-End ArithEnc"]
    TD --> RC
    MDCT --> FE --> RC
  end

  subgraph Stream["Bitstream"]
    LC3["LC3 Frame (20-400 B)<br/>.lc3 Container (0xCC1C)"]
  end

  subgraph Dec["Pure-MoonBit LC3 Decoder & PLC"]
    AD["Dual-End ArithDec<br/>or PLC Concealment (plc.mbt)"]
    SYN["TNS Lattice Synthesis<br/>+ SNS MPVQ/IDCT Shaping"]
    IMDCT["Mixed-Radix FFT / IMDCT<br/>Overlap-Add + Upsampling"]
    LTPF["LTPF Fractional-Delay<br/>Pitch Postfilter"]
    AD --> SYN --> IMDCT --> LTPF
  end

  subgraph Output["Audio Output / Container"]
    PCMOut["PCM S16 / S24 / Float64<br/>WAV (16 / 24 / 32f)"]
  end

  PCMIn --> TD
  PCMIn --> MDCT
  RC --> LC3 --> AD
  LTPF --> PCMOut
```

## Features (`0.3.4`)

- **PLC reporting**. `Lc3File::decode_to_wav_rate_with_plc` returns WAV bytes and the concealed channel-frame count in one pass. The CLI reports this count even without simulated loss.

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
- **Production Streaming, Arbitrary-Rate Resampling, Bitstream Dissection & CLI / JS SDK**:
  - **Streaming Push/Pull Codec (`stream.mbt`)**: `StreamEncoder` & `StreamDecoder` accept arbitrary PCM chunk sizes (e.g. 128-sample WebAudio `AudioWorklet` quanta or OS mic callbacks) with mid-stream Adaptive Bitrate (`set_bitrate`), automatic FIFO framing, and codec delay stripping
  - **Arbitrary-Rate Windowed-Sinc Resampler (`resample.mbt`)**: 512-phase Blackman-Harris polyphase resampler (`resample_pcm_{s16,s24,f64}`, `Lc3File::from_wav_auto`, `Lc3File::decode_to_wav_rate`) supporting `44.1 kHz`, `22.05 kHz`, `11.025 kHz`, `88.2 kHz`, `96 kHz` WAV files (`> 75 dB` SNR)
  - **Zero-Synthesis Frame Dissector (`inspect.mbt`)**: `probe_frame` extracts `Bandwidth`, global gain, TNS orders, SNS codebooks, and voiced LTPF fundamental pitch `F0` (Hz) without IMDCT synthesis
  - **Containers, Filesystem CLI & JS/Wasm SDK**: `.lc3` (`0xCC1C`) & 16/24/32f/64f RIFF/WAVE containers (`lc3bin.mbt`, `wav.mbt`), real file-I/O CLI (`cmd/main`: `encode`, `decode`, `info`, `verify`), zero-dependency Node/Browser ES Module SDK ([docs/lc3.mjs](docs/lc3.mjs)), multi-target benchmark (`cmd/bench`, [BENCHMARK.md](BENCHMARK.md)), and live WebAudio workbench ([docs/index.html](docs/index.html))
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

Encode any WAV buffer (including `44.1 kHz` / `24-bit` / `32-bit float`), stream 128-sample chunks, or probe raw LC3 frames:

```moonbit
// 1. Transcode any WAV sample rate (e.g. 44.1 kHz 24-bit) to .lc3 and back
let lc3 = @moon_bluetooth_lc3_codec.Lc3File::from_wav_auto(wav_in, Dt10m, 64000)
let wav_44k = lc3.decode_to_wav_rate(44100, bit_depth=24)

// 2. Push arbitrary 128-sample chunks (WebAudio / microphone callbacks) with live ABR
let senc = @moon_bluetooth_lc3_codec.StreamEncoder::new(Dt10m, Sr16k, 1, 32000)
let frames = senc.push_s16(FixedArray::make(128, 0))
senc.set_bitrate(48000)

// 3. Dissect frame bandwidth, quantizer gain, and voiced pitch Hz without synthesis
let info = @moon_bluetooth_lc3_codec.probe_frame(lc3.frames[0], lc3.header.frame_duration, lc3.header.sample_rate)
```

### Command-Line File Encoder / Decoder / Dissector (`cmd/main`)

Ready-to-run sample inputs are included under [`examples/`](examples/README.md):

```bash
moon run cmd/main -- info   examples/speech_16k_32kbps.lc3
moon run cmd/main -- verify examples/tone_44k1_24bit.wav -b 64000 -m 10
moon run cmd/main -- encode examples/tone_44k1_24bit.wav output.lc3 -b 64000 -m 10
moon run cmd/main -- decode examples/speech_16k_32kbps.lc3 output_24b.wav -b 24 --drop 3:2
```

### Node.js & Browser ES Module SDK (`docs/lc3.mjs`)

```js
import { Lc3Codec } from "./docs/lc3.mjs";
const codec = await Lc3Codec.load("./docs/wasm_demo.wasm");
const lc3Bytes = codec.encodeWav(wavUint8Array, { frameDurationUs: 10000, bitrate: 64000 });
const telemetry = codec.inspectLc3(lc3Bytes);
const { wavBytes } = codec.decodeLc3ToWav(lc3Bytes, { bitDepth: 24, sampleRateHz: 44100 });
```

## Verification & Runnable Commands

```bash
moon run cmd/main                                    # Built-in 4-stage production self-check
moon run cmd/bench --release                         # 6 profiles, enc/dec ms, RTF and checksum
moon build cmd/main --target native --release        # Standalone native lc3 CLI executable
moon build cmd/wasm_demo --target wasm-gc --release  # 322 KB Wasm-GC, 0 host imports
moon check --deny-warn --target all
moon info
moon test --target wasm-gc --deny-warn
moon test --target wasm --deny-warn
moon test --target js --deny-warn
moon test --target all --release --deny-warn
```

### Verification against `google/liblc3`

The CI workflow runs all four MoonBit targets in debug and release mode on Linux, macOS and Windows. Linux also builds the reference tools and checks 21 freshly generated profiles in both directions. To reproduce that step from a Git checkout, run `moon run tools/reference.mbtx` with Git, GCC, Node.js and the native MoonBit toolchain installed. See [BENCHMARK.md](BENCHMARK.md) for the pinned upstream revision, generated signals and acceptance thresholds.

The regular `moon test` suite uses stored reference vectors. The following results describe those fixtures and the offline liblc3 comparisons performed for v0.3.3.

- **Standard LC3 decoder differential suite (`differential_test.mbt`)**: 11 `7.5/10 ms` streams encoded by `elc3` and decoded by `dlc3` (8-48 kHz, high-rate LSB, stereo, 16->48 kHz upsampling, 2-frame PLC & recovery). All 11 satisfy `Max Abs Diff <= 1 LSB` and `RMS <= 0.05 LSB`.
- **LC3plus non-HR decoder differential suite (`differential_lc3plus_test.mbt`)**: 9 `2.5/5 ms` streams cross-checked against `elc3` / `dlc3` / `lc3_decode` PLC oracle (8-48 kHz, LSB, stereo, 16->48 kHz upsampling, 2-frame PLC & recovery). All 9 satisfy `Max Abs Diff <= 1 LSB` and `RMS <= 0.05 LSB`.
- **Standard LC3 encoder interoperability suite (`interop_test.mbt`)**: 13 `7.5/10 ms` scenarios cross-validated against `elc3` and decoded by `dlc3` (8-48 kHz, LSB mode, stereo, 48->16 kHz downsampling, transient bursts, silence, voiced LTPF). All 13 decode with `0` errors; 11/13 are **100.0% byte-for-byte identical** to `elc3`, and the remaining 2 (`sr48k_7m5_128k_mono`, `sr48k_10m_160k_stereo`) match 97.67% and >99% of bytes respectively with SNR within 0.01 dB of `liblc3`.
- **LC3plus non-HR encoder interoperability suite (`interop_lc3plus_test.mbt`)**: 16 `2.5/5 ms` scenarios cross-validated against `elc3` and `dlc3` (8-48 kHz, stereo, LSB, 48->16 kHz downsampling, transient, voiced LTPF, silence). All 16 decode with `0` errors (`Max Abs Diff <= 1 LSB`, `RMS <= 0.056 LSB`); 11/16 are **100.00% byte-for-byte identical**. On `f0` of 4 cases, `google/liblc3`'s `detect_pitch` (`src/ltpf.c:601`) produces `rm / sqrt(e0 * 0.0) = +inf > 0.6`; this port guards `prod <= 0.0` to avoid the phantom `pitch_present` bit, achieving equal or higher SNR.
- **Production pipeline, container & fuzz testing (`production_test.mbt`, `container_test.mbt`, `edge_cases_test.mbt`)**: `44.1 kHz <-> 48 kHz` windowed-sinc resampler SNR (`> 75 dB`) & anti-alias rejection (`> 60 dB`), 128-sample `StreamEncoder`/`StreamDecoder` bit-exactness & live ABR switching, `probe_frame` pitch/bandwidth telemetry, 16/24-bit PCM & 32/64-bit IEEE float WAV parsing (`WAVE_FORMAT_EXTENSIBLE` included) + 24-bit WAV `elc3` / `dlc3 -b 24` parity, all 20 `(dt, sr)` configs, `offset`/`stride` bounds validation, `mbt check` public API doctests, and 640-frame strided sentinel fuzzing. WAV export regressions also check per-channel PLC counts before and after resampling.

### Engineering & Verification Loop

- **Differential C Oracle Harness**: Automated offline cross-checking against compiled `google/liblc3` (`elc3`/`dlc3`) caught a 48 kHz SNS attack-smoothing off-by-one bug during `0.2.0` development (raising standard `7.5/10 ms` byte-exactness from 9/13 to 11/13) and isolated upstream `liblc3`'s `f0` `0.0`-division `+inf` pitch-detection quirk on `2.5/5 ms` frames.
- **V8 CPU Profiling Loop**: Node.js `--cpu-prof` sampling pinpointed 59.7% of JS encoder time + 12.1% GC overhead to boxed `BigInt` allocations in `ltpf_dot`; proving `|sum| <= 2^41 << 2^53` enabled exact IEEE-754 `Double` integer accumulation (**4.18x** JS encode speedup, zero bit-exactness drift).
- **Fuzz & Bounds Regression Suite**: Malformed container and strided sentinel fuzzing caught and prevented signed 32-bit WAV chunk-size wraparound, `.lc3` negative/upsampled `total_samples` overflow, 1-byte truncated EOF frame headers, and `NaN` float state poisoning.

### Performance Summary (`0.3.3`, Node v22.20.0, i7-13650HX)

See [BENCHMARK.md](BENCHMARK.md) for full methodology, `> 100x` container/resampler caching measurements, zero-allocation DSP analysis, and same-session C `google/liblc3` (`gcc 16.1.0 -O2`/`-O3`) comparison:

| Backend / Workload | Artifact | Measured Throughput / Latency | Comparison / Speedup |
| :--- | :---: | :---: | :---: |
| C `liblc3` (`gcc -O2`, scalar, 500f) | - | Enc `343.9x–2113.6x RT` / Dec `625.0x–6777.8x RT` | `1.0x` reference |
| `wasm-gc` (`0.3.2`, 2000f steady-state) | `321,722` B (`0` imports) | Enc **`170.4x–686.8x RT`** / Dec **`479.2x–1832.2x RT`** | **`1.67x–3.25x`** vs C `-O2` (16–48 kHz, 500f) |
| `js` (`0.3.2`, 2000f steady-state) | `679,164` B | Enc **`28.7x–175.8x RT`** / Dec **`75.4x–601.2x RT`** | **`24.5x`** faster JS enc than `0.2.0` (`sr16k_10m`) |
| `Lc3Codec.inspectLc3` (1,001 ch-frames) | `wasm-gc` SDK | **`1.32 ms`** (down from `372.49 ms` in `0.3.1`) | **`282.2x` speedup** (`O(N^2) -> O(N)` cached container) |
| WebAudio 128-sample `resample_pcm_f64` | `wasm-gc` (`2.0 s` `44.1->48k`) | **`6.20 ms`** (`322.6x RT`, vs `1077.37 ms` uncached) | **`173.7x` speedup** (8-entry LRU `SincKernel` + 4x FIR) |

## Browser Wasm-GC Audio & Bitstream Workbench

- **Live Demo (GitHub Pages)**: <https://liyun6666.github.io/moon_bluetooth_lc3_codec/>
- **Interactive Capabilities**:
  - **One-click Bluetooth LE Audio & LC3plus presets**: 16 kHz LE Audio Voice, 48 kHz Auracast Media, 48 kHz / 2.5 ms LC3plus Gaming, and 6-frame consecutive packet-loss stress test.
  - **Voiced formant speech, musical ADSR arpeggio, local audio upload, and live 2s microphone recording** (`getUserMedia`) encoded/decoded entirely inside client-side Wasm-GC (`0` host imports).
  - **3-way A/B/C listening**: compare *Original PCM*, *LC3 + PLC Concealed*, and *Zero-Fill Dropped Baseline* to hear how `plc.mbt` bridges lost packets without harsh dropouts.
  - **HiDPI waveform & 1024-pt Hann FFT spectrum analyzer**: toggle between full-duration view and `±25 ms` zoomed PLC boundary view with error-residual overlay, plus `dBFS` frequency spectrum showing LC3's normative 20 kHz coded bandwidth cap.
  - **`.lc3` (`0xCC1C`) per-frame hex inspector, 16-bit / 24-bit / 32-bit float `.wav` export, and live in-browser Wasm-GC RTF benchmark**.
- **Local Preview**: Serve `docs/` over HTTP (e.g. `python -m http.server 8765 --directory docs`) in a WebAssembly GC-capable browser (Chrome 119+ / Edge 119+ / Firefox 120+ / Safari 18.2+).

## Scope Boundaries & Release Notes

- **Non-goals**: No BLE HCI/ISO wireless stack, no runtime C/FFI dependencies (`liblc3` is offline reference/benchmark only), and no LC3plus HR high-resolution mode (96 kHz / 48 kHz HR).
- **CI & Package History Notes**:
  - The `v0.3.3` workflow ran the full debug and release matrix on Linux. On macOS and Windows it ran `wasm-gc` and `native` debug tests. The current workflow extends both systems to the full matrix.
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
