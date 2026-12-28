# Changelog

All notable changes to `liyun6666/moon_bluetooth_lc3_codec` are documented in this file.

## `0.3.4` - 2026-12-28

- Fixed CLI PLC counts for damaged frames and added `Lc3File::decode_to_wav_rate_with_plc`. The existing WAV API retains its return type.
- Added per-profile encoder and decoder timings, RTF, real-time speed and an optional frame count to `cmd/bench`.
- Added `tools/reference.mbtx` to generate 21 bidirectional interoperability cases and compare all four MoonBit backends with pinned Google liblc3 builds at `-O2` and `-O3`.
- Expanded macOS and Windows CI to all four backends in debug and release. Linux also runs the external reference checks.

## `0.3.3` - 2026-12-27

### Changed & Improved
- **MoonBit 1.0 RC3 Trait & `.mbti` Idioms (`types.mbt`, `lc3bin.mbt`, `inspect.mbt`, `wav.mbt`, `moon.pkg`)**:
  - Migrated `FrameDuration`, `SampleRate`, `Bandwidth`, `DecodeStatus`, `Lc3Error`, and `Lc3Header` from legacy `pub extend` boilerplate to modern `#derive(Debug, Eq)`, added `#derive(Debug, Eq)` to `FrameSideInfo`, `Lc3File`, `WavS16`, `WavS24`, and `WavF64`, implemented `pub impl Show for Lc3Error` for human-readable `\{err}` diagnostics, and removed the unused `"moonbitlang/core/debug"` import from `moon.pkg`.
  - Completed `100%` `///` docstring coverage across all public constants, types, and methods (`LC3_FILE_MAGIC`, `LC3_MAX_FRAME_BYTES`, `Bandwidth::{from_index, index, to_srate}`).
- **Out-of-the-Box CLI Example Fixtures (`examples/`), Package Hygiene (`.moonignore`) & Release CI**:
  - Added ready-to-run audio fixtures (`examples/tone_44k1_24bit.wav` and `examples/speech_16k_32kbps.lc3`) so every CLI command in `README.md` runs immediately after `git clone`, plus `-V` / `--version` CLI flag support.
  - Added `.moonignore` excluding `docs/`, `.github/`, and binary `examples/*.{wav,lc3}` from `mooncakes.io` source archives, added `?v=0.3.3` cache busting to `docs/index.html`, and added `moon test --target all --release --deny-warn` + `examples/` CLI verification to `.github/workflows/ci.yml` (**121/121** tests passing across all 4 targets in debug and `--release`).

## `0.3.2` - 2026-12-27

### Performance
- **Eliminated `O(N^2)` Container Re-Parsing & Repeated Sinc Kernel Rebuilds (`> 100x` Speedups)**:
  - `cmd/wasm_demo/main.mbt` & `docs/index.html`: Cached parsed `Lc3File` across consecutive `lc3_demo_probe_frame` / `lc3_demo_decode_with_plc` calls and added packed `s16x2` / `u32` bulk Wasm bridge transfers, accelerating `Lc3Codec.inspectLc3` on 500 stereo 48 kHz blocks (`1,001` channel-frames) from `372.49 ms` to **`1.32 ms`** (**`282.2x` speedup**).
  - `resample.mbt`: Added an 8-entry LRU `SincKernel` cache and 4x mono / 2x stereo unrolled interior FIR loops to `resample_pcm_f64`, accelerating 690 x 128-sample WebAudio `AudioWorklet` callbacks (`2.0 s` mono `44.1 -> 48 kHz`) on `wasm-gc` from `1077.37 ms` (uncached table rebuilds) to **`6.20 ms`** (**`173.7x` speedup**, `322.6x` real-time) and 200 x 10 ms stereo blocks from `268.29 ms` to **`6.78 ms`** (**`39.6x` speedup**).
- **Zero Per-Frame Heap Allocations & Core LC3 DSP Hot-Loop Optimizations (`100%` Bit-Exact)**:
  - Pre-allocated `MdctScratch`, `SnsEncScratch` / `SnsDecScratch`, `TnsEncScratch` / `tns_rc`, `SpecAnalysis.e_q16`, `LtpfAnalysis` / `LtpfSynthesis` buffers, `Encoder.eb_buf`, and reusable `BitWriter::reset(nbytes)` so steady-state `Encoder` and `Decoder` perform zero per-frame scratch allocations.
  - Precomputed 320-element `sns_tilt_table` + `sns_floor_min` (eliminating 65 `@math.pow` calls/frame), transposed `dct16_mt` with unrolled row dot products, replaced 24-step arithmetic coder normalization loops with `32 - ac_range.clz()`, added scalar register promotion + `ord <= 4` fast branch in `tns_synthesize_scratch`, and unrolled `ltpf_dot_d` 4x on pre-converted `Double` buffers.
  - Steady-state 2,000-frame `wasm-gc` encode reached **`170.4x–686.8x RT`** (`sr16k_10m_32k_mono`: `71.03 -> 35.34 ms`, **`2.01x` faster**; `sr48k_10m_160k_stereo`: `174.51 -> 117.38 ms`, **`1.49x` faster**) and decode reached **`479.2x–1832.2x RT`** (`1.35x–1.52x` faster), within **`1.67x–3.25x`** of scalar `gcc -O2` C `liblc3` on 16–48 kHz profiles with identical checksums across all 6 profiles.

### Added & Improved
- **Executable API Doctests (`mbt check`) & Coverage Verification**: Added `mbt check` docstring examples across `types.mbt`, `encoder.mbt`, `decoder.mbt`, `stream.mbt`, `inspect.mbt`, `resample.mbt`, and `lc3bin.mbt`, bringing the test suite to **120/120** across `wasm-gc`, `wasm`, `js`, and `native` (`88.2%` root library coverage; `91.7%–99.3%` across core DSP modules `spec`, `sns`, `ltpf`, `tns`, `bits`, `attdet`, `decoder`, `encoder`).
- **Node.js Local Path Support (`docs/lc3.mjs`)**: `Lc3Codec.load("./docs/wasm_demo.wasm")` now transparently loads local filesystem paths and `file:` URLs via `node:fs/promises` in Node.js while keeping `fetch()` in browsers.
- **3-OS Hardened CI (`.github/workflows/ci.yml`)**: Added `permissions: contents: read`, `persist-credentials: false`, `moon check --deny-warn --target all`, and a `cross-os` matrix (`macos-latest`, `windows-latest`) alongside the 4-target `ubuntu-latest` pipeline.

## `0.3.1` - 2026-12-26

### Fixed
- `.github/workflows/ci.yml`: Added `moon update` step before `moon check --deny-warn` on fresh GitHub Actions runners so the `moonbitlang/x` CLI filesystem dependency resolves cleanly in CI. No library API or codec behavior changes from `0.3.0`.

## `0.3.0` - 2026-12-26

### Added
- **Arbitrary-Sample-Rate Windowed-Sinc Polyphase Resampler (`resample.mbt`, `lc3bin.mbt`)**:
  - Added 512-phase 4-term Blackman-Harris windowed-sinc polyphase resamplers (`resample_pcm_f64`, `resample_pcm_s16`, `resample_pcm_s24`, `nearest_lc3_sample_rate`) achieving `> 75 dB` passband SNR on `44.1 kHz <-> 48 kHz` stereo and `> 60 dB` anti-alias stopband rejection.
  - Added `Lc3File::from_wav_auto` and `Lc3File::decode_to_wav_rate` so standard consumer/CD-rate WAV files (`44.1 kHz`, `22.05 kHz`, `11.025 kHz`, `88.2 kHz`, `96 kHz`) transcode directly to and from `.lc3` across 16-bit PCM, 24-bit PCM, and 32-bit IEEE float.
- **Arbitrary-Chunk Streaming Push/Pull Codec (`stream.mbt`)**:
  - Added opaque `StreamEncoder` (`push_s16`, `push_s24`, `push_f64`, `flush`, `set_bitrate` live ABR switching) and `StreamDecoder` (`push_frame_*`, `push_plc_*`, automatic leading `delay_samples()` stripping and exact `total_samples` trimming) for 128-sample WebAudio `AudioWorklet` blocks, microphone callbacks, and VoIP/WebRTC packet streams (verified bit-identical to `Lc3File`).
- **Zero-Synthesis Bitstream Frame Dissector (`inspect.mbt`)**:
  - Added `FrameSideInfo` and `probe_frame` to extract signalled bandwidth (`NB..FB`), Nyquist Hz, global gain index, LSB mode, last non-zero MDCT tuple, TNS filter orders, SNS codebook indices, and LTPF voiced pitch frequency in Hz (`51200 / pitch_raw`) directly from raw LC3 frames without running IMDCT/LTPF synthesis.
- **Production Filesystem CLI Toolkit (`cmd/main`) & Reusable JS/Wasm SDK (`docs/lc3.mjs`)**:
  - Upgraded `cmd/main` into a full file-I/O CLI tool (`encode`, `decode`, `info`, `verify`, `demo`) reading/writing real `.wav` and `.lc3` files on disk (cross-verified on disk with C `google/liblc3` `dlc3 -b 24`; root codec package remains zero-dependency pure `moonbitlang/core`).
  - Added zero-dependency Node.js & browser ES Module SDK `docs/lc3.mjs` (`Lc3Codec.{load, encodeWav, decodeLc3ToWav, inspectLc3}`) with 32-bit bulk byte transfer, plus per-frame side-info display in `docs/index.html` (**111/111** tests passing across `wasm-gc`, `wasm`, `js`, and `native`).

## `0.2.8` - 2026-12-26

### Added & Improved
- **Interactive Wasm-GC Audio & Bitstream Workbench (`docs/index.html`, `cmd/wasm_demo/main.mbt`)**:
  - Added `#export_name("lc3_demo_build_wav_s24")` and `#export_name("lc3_demo_build_wav_f32")` to `cmd/wasm_demo` (20 scalar exports, `0` host imports) for browser-side 16-bit PCM, 24-bit `S24_3LE`, and 32-bit IEEE float `.wav` export.
  - Upgraded `docs/index.html` with one-click LE Audio / Auracast / LC3plus presets, voiced formant speech & ADSR musical arpeggio synthesis, live 2-second microphone recording (`getUserMedia`), 3-way A/B/C playback (*Original* vs *LC3 + PLC* vs *Zero-Fill Dropped Baseline*), HiDPI PLC-zoomed waveform (`±25 ms`) with error-residual overlay, 1024-point Hann FFT power spectrum (`dBFS`, showing normative 20 kHz LC3 bandwidth cap), interactive `0xCC1C` `.lc3` per-frame hex inspector, and in-browser Wasm-GC RTF benchmark table.
- **CLI & Documentation Presentation (`cmd/main/main.mbt`, `README.md`)**:
  - Polished `moon run cmd/main` tabular summary formatting and added CI/Mooncakes/Live-Demo status badges plus a Mermaid signal-processing pipeline diagram to `README.md`.

## `0.2.7` - 2026-12-26

### Added
- **24-bit PCM & 32/64-bit IEEE Float WAV + `Lc3File` Container Support (`wav.mbt`, `lc3bin.mbt`)**:
  - Added `WavS24`, `WavF64`, `encode_wav_s24` (packed 3-byte `S24_3LE`, matching `google/liblc3` `elc3` / `dlc3 -b 24`), `parse_wav_s24` (`S24_3LE`, 4-byte container, and `WAVE_FORMAT_EXTENSIBLE` `0xFFFE` 24-in-32), `encode_wav_f32` (32-bit IEEE float `0x0003` with `NaN`/range clamping), and `parse_wav_f64` (32-bit and 64-bit IEEE float `0x0003` and `WAVE_FORMAT_EXTENSIBLE`).
  - Added `Lc3File::{from_pcm_s24, from_pcm_f64, decode_pcm_s24, decode_pcm_f64, decode_to_wav_s24, decode_to_wav_f32}` and upgraded `Lc3File::from_wav` to auto-detect 16-bit PCM, 24-bit PCM, and 32/64-bit IEEE float WAVs at native bit-depth precision.
  - Added 4 container/oracle tests in `container_test.mbt`, including byte-identical `.lc3` verification against `google/liblc3` `elc3` on 24-bit WAV and sample-accurate verification against `dlc3 -b 24` (**106/106** tests total).

### Changed
- **MoonBit `moonc v1.0.0-rc3` Toolchain & 4-Target CI**:
  - Verified zero warnings and zero errors under `moon 0.1.20261218` / `moonc v1.0.0-rc3+59b6157b9 (2026-12-22)` across all 4 targets (`wasm-gc`, `wasm`, `js`, `native`), and added `moon test --target wasm --deny-warn` to `.github/workflows/ci.yml`.
  - Rebuilt `docs/wasm_demo.wasm` (`291,799` bytes, `0` host imports, `18` exports) with `moonc v1.0.0-rc3`.
  - Officially deprecated historical pre-rename Mooncakes entries `liyun6666/moon_lc3` and `liyun6666/bluetooth_lc3_codec` pointing to `liyun6666/moon_bluetooth_lc3_codec`.

## `0.2.6` - 2026-12-25

### Fixed
- `.github/workflows/ci.yml`: Filtered the `^// Generated ` header comment line in `git diff -I '^// Generated '` during `moon info` verification so cross-version MoonBit toolchains (`// Generated using 'moon info'` vs `// Generated file`) compare actual `.mbti` interface declarations cleanly. No library API or codec behavior changes from `0.2.5`.

## `0.2.5` - 2026-12-25

### Added
- **Symmetric Container, Multi-Channel & PLC APIs**:
  - `Lc3File::from_wav`: direct 16-bit PCM WAV -> `.lc3` transcoding (with optional `sr` downsampling), symmetric with `Lc3File::decode_to_wav`.
  - `Decoder::decode_plc_s24` and `Decoder::{decode_s24_slice, decode_f64_slice}`: full S16/S24/Float64 parity on slice decoding and PLC; `decode_plc_s16`, `decode_plc_s24`, and `decode_plc_f64` now perform `check_pcm_bounds` validation (`raise Lc3Error`) before state mutation.
  - `MultiChannelEncoder::{encode_block_s24, encode_block_f64, sample_rate, pcm_sample_rate, frame_duration}` and `MultiChannelDecoder::{decode_block_s24, decode_block_f64, decode_plc_block_s16, decode_plc_block_s24, decode_plc_block_f64, sample_rate, pcm_sample_rate, frame_duration}`: complete 1-8 channel format parity and block-level PLC concealment (now used directly by `cmd/wasm_demo` and `cmd/main`).
- **Golden LC3plus non-HR Decoder Differential Suite (`differential_lc3plus_test.mbt`)**:
  - 9 golden `elc3 -> dlc3 / plc_oracle` sample-accurate tests for `2.5 ms` and `5 ms` frames across 8-48 kHz, LSB mode, stereo, 16->48 kHz upsampling, and 2-frame PLC recovery (`Max Abs Diff <= 1 LSB`, `RMS <= 0.05 LSB`), bringing the full suite to **102/102** tests across `wasm-gc`, `js`, and `native`.
- **Subpackage Documentation**: Added `README.md` to `cmd/main`, `cmd/bench`, and `cmd/wasm_demo` for Mooncakes package indexing.

### Changed & Fixed
- **API Encapsulation**: Made `Encoder`, `Decoder`, `MultiChannelEncoder`, and `MultiChannelDecoder` opaque public types (`type ...`) and marked internal DSP state structs (`AttDetState`, `LtpfAnalysis`, `LtpfSynthesis`, `PlcState`, `SpecAnalysis`) `priv`, removing internal working-buffer leaks from `pkg.generated.mbti` and Mooncakes API docs.
- **Container EOF Guard (`lc3bin.mbt`)**: `Lc3File::parse` now rejects a trailing 1-byte truncated frame length prefix at EOF (`pos != data.length()`).
- **CI & License Uniformity**: Added `moon info` interface drift verification, `--deny-warn` on all three `moon test` targets, and `cmd/main` native release build to `.github/workflows/ci.yml`; added explicit Apache-2.0 headers to all remaining `*_test.mbt` / `*_wbtest.mbt` files (100% `.mbt` coverage).

## `0.2.4` - 2026-12-23

### Added
- **LC3plus non-HR (2.5 ms / 5 ms) interoperability suite (`interop_lc3plus_test.mbt`)**: 16 scenarios cross-validated against compiled `google/liblc3` (`elc3`/`dlc3`) across 8–48 kHz, stereo, high-rate LSB, 48→16 kHz downsampling, transient bursts, voiced LTPF, and silence. All 16 decode in `dlc3` with `0` errors (`M->M vs M->C` `Max Abs Diff <= 1 LSB`, `RMS <= 0.056 LSB`); 11/16 are **100.00% byte-for-byte identical** to `elc3`. On `f0` (zero history) of 4 cases, upstream `liblc3`'s `detect_pitch` (`src/ltpf.c:601`) divides by `0.0` yielding `+inf > 0.6` (phantom `pitch_present = 1`); this port's `prod <= 0.0` guard returns `0.0`, saving 10 bits and matching or exceeding reference SNR.
- **PCM `offset`/`stride` validation (`types.mbt`, `encoder.mbt`, `decoder.mbt`)**: Added overflow-safe `check_pcm_bounds` before state mutation on `Encoder::{encode_s16, encode_s24, encode_f64}`, `Decoder::{decode_s16, decode_s16_slice, decode_s24, decode_f64}`, `MultiChannelEncoder::encode_block_s16`, and `MultiChannelDecoder::decode_block_s16` (reusing `InvalidContainer` to preserve `0.2.x` `Lc3Error` compatibility; `decode_plc_s16`/`decode_plc_f64` keep non-raising signatures). Also validates `nbytes` before `load_*` on single-channel `Encoder`.
- **Expanded regression & strided fuzz tests (`edge_cases_test.mbt`)**: Verified invalid `offset`/`stride`/buffer-short calls leave codec state uncorrupted, plus a 640-frame strided (`stride = 1..4`, non-zero offsets, sentinel slots) fuzz suite across `Dt2m5/Sr8k`, `Dt5m/Sr16k`, `Dt7m5/Sr24k`, and `Dt10m/Sr48k` with injected bit flips and recovery (**92/92** tests across `wasm-gc`, `js`, and `native`).

## `0.2.3` - 2026-12-23

### Fixed
- `wav.mbt`: Guarded `parse_wav_s16` against negative signed `Int32` chunk sizes (`>= 0x80000000`, which previously bypassed bounds checks and could loop or panic), odd `data_size`, `channels < 1`, and `sample_rate <= 0`.
- `lc3bin.mbt` & `cmd/wasm_demo/main.mbt`: Rejected negative `total_samples` (bit 31 set) in `Lc3File::parse`, guarded `total_samples * channels` / upsampling / `+ delay_s` overflow in `decode_pcm_s16` and `lc3_demo_decode_with_plc`, and made `drop_start`/`drop_count` comparison overflow-safe.
- `decoder.mbt` & `encoder.mbt`: Fixed `Int32` overflow in `Decoder::decode_core` (`frame_offset > buf.length() - frame_len`), validated `block_bytes` bounds in `MultiChannelEncoder::encode_block_s16` and `MultiChannelDecoder::decode_block_s16` before buffer allocation, and clamped `NaN`/out-of-range inputs in `Encoder::load_f64` to prevent state poisoning.
- `docs/index.html`: Rendered dynamic error messages with `textContent` instead of `innerHTML`, clamped `dropStart`/`dropCount >= 0` and `durMs` in `init()`, capped `OfflineAudioContext` length to 5 seconds, checked `wavLen < 0`, and plotted channel 0 for multi-channel waveforms.
- Added `edge_cases_test.mbt` covering all 20 `(dt, sr)` encode/decode configurations (at 20/80/400 B), full-scale square waves, `NaN`/out-of-range float PCM, 120+ random/malformed frame fuzz checks, and regression tests for all fixes above (74/74 tests across `wasm-gc`, `js`, and `native`).

## `0.2.2` - 2026-12-23

### Changed
- **Performance (`ltpf.mbt`)**: Replaced `Int64` accumulation in `ltpf_dot` with exact IEEE-754 `Double` integer accumulation (`|sum| <= 2^41 << 2^53` for Q15/Q14 `int16` LTPF buffers and `n <= 128`), eliminating per-sample `BigInt` allocations on the JS backend (`sr16k_10m_32k_mono` 2000-frame JS encode: `3375.42 ms` -> `806.83 ms`, **4.18x** speedup; `js / wasm-gc` encode ratio lowered from 8.9x–16.2x to 2.33x–4.09x). `ltpf_filter_hp50` remains `Int64`.
- **Benchmarks (`BENCHMARK.md`)**: Added same-session C `google/liblc3` (`gcc -O2` / `-O3`, 7-run median) vs `wasm-gc` / `js` (5-run median) comparison and V8 `--cpu-prof` analysis.
- **CI (`.github/workflows/ci.yml`)**: Upgraded `actions/checkout` from `v4` (Node 20 deprecation notice) to `v7` (Node 24 runtime).
- **Live Demo & Docs**: Enabled GitHub Pages at <https://liyun6666.github.io/moon_bluetooth_lc3_codec/> serving `/docs` and rebuilt `docs/wasm_demo.wasm` (289,923 bytes, 18 exports, 0 imports).

## `0.2.1` - 2026-12-22

### Fixed
- Migrated `cmd/wasm_demo/moon.pkg` and `cmd/wasm_demo/main.mbt` from deprecated `link.wasm-gc.exports` / `link.js.exports` (without `pkgtype`) to `pkgtype(kind: "foreign_library")` and `#export_name` attributes, fixing `Error: [0027]` under `moon 0.1.20261207+` with `--deny-warn`.
- Rebuilt `docs/wasm_demo.wasm` (289,902 bytes, 18 exports, 0 imports) from the updated manifest. No library API or codec behavior changes from `0.2.0`.

## `0.2.0` - 2026-12-22

> Note: Tag `v0.2.0` CI run `51075444073` failed on `moon 0.1.20261207` (`Error: [0027]` in `cmd/wasm_demo/moon.pkg`); superseded by `v0.2.1` / `v0.2.2`.

### Added
- **Full Pure-MoonBit LC3 Encoder** (zero C/FFI runtime dependencies):
  - `tables_enc.mbt`: Normative encoder arithmetic bit-cost tables (`tns_order_bits`, `tns_coeffs_bits`, `spectrum_bits`).
  - `bits_enc.mbt`: Dual-end `BitWriter` with 24-bit arithmetic range encoding, carry propagation, and standard `ac_terminate` flushing.
  - `attdet.mbt`: Time-domain transient attack detector (32/48 kHz, 7.5/10 ms).
  - `mdct.mbt`: Forward MDCT (`mdct_forward`) with analysis windowing, delay state management, and downsampling scaling.
  - `energy.mbt` & `bwdet.mbt`: 64-band energy estimation, near-Nyquist flag, and two-stage effective bandwidth detector.
  - `sns.mbt`: Scale factor computation, attack smoothing, 32x8 LF/HF codebook search, forward DCT-16, 4-candidate MPVQ pulse search, enumeration, 38-bit packing, and forward spectral shaping.
  - `tns.mbt`: Sub-divided normalized autocorrelation, Levinson-Durbin LPC recursion, low-bitrate weighting, reflection coefficient quantization, and forward lattice filtering.
  - `ltpf.mbt`: 50 Hz high-pass biquad, 12.8/6.4 kHz resampling, pitch correlation search, fractional-delay pitch refinement, and activation hysteresis.
  - `spec.mbt`: 4-bin log-energy global gain estimation, rate-control bit budgeting, gain adjustment, residual/LSB encoding, and noise factor estimation.
  - `encoder.mbt`: Public `Encoder` (S16/S24/Float64, `disable_ltpf`, `sr_pcm >= sr` downsampling) and `MultiChannelEncoder` (1-8 interleaved channels).
  - `lc3bin.mbt`: Standard `0xCC1C` `.lc3` container writing (`Lc3File::from_pcm_s16`, `Lc3File::to_bytes`) with delay-compensation padding.
- **Bidirectional Interoperability Suite (`interop_test.mbt`)**:
  - 13 scenarios cross-validated against compiled `google/liblc3` (`elc3`/`dlc3`) across 8-48 kHz, 7.5/10 ms, high-rate LSB mode, stereo, 48->16 kHz downsampling, transient bursts, silence, and voiced LTPF (0 decode errors; 11/13 byte-for-byte identical, remaining 2 cases 97.67% and 99.72% matching with SNR parity within 0.01 dB).
- **Runnable End-to-End Demo, Benchmarks & Wasm-GC Playground**:
  - Upgraded `cmd/main` to demonstrate `liblc3` stream decoding, pure-MoonBit encode->`.lc3`->decode roundtrip, compression ratio/SNR metrics, and 2-frame PLC simulation.
  - Added `cmd/bench` and `BENCHMARK.md` with measured RTF across `wasm-gc`, `native`, and `js`.
  - Added `cmd/wasm_demo` (289 KB `wasm-gc`, 0 host imports) and client-side WebAudio playground (`docs/index.html`, `docs/wasm_demo.wasm`).

## `0.1.1` - 2026-12-09

### Fixed
- Replaced abridged `LICENSE` with verbatim official Apache License 2.0 text (201 lines / 11,357 bytes) and added Section 4(b)/(c) upstream `Copyright 2022 Google LLC` attribution headers to all ported source files.

## `0.1.0` - 2026-12-09

### Added
- Initial pure-MoonBit LC3 decoder (`Decoder`, `MultiChannelDecoder`), PLC, `.lc3` parser, WAV codec, CLI demo, multi-target CI, and 11 `google/liblc3` differential tests (`Max Abs Diff <= 1 LSB`, `RMS <= 0.05 LSB`).
