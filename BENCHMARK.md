# Benchmark Report (`0.3.4`)

## Reproduce on the current checkout

Run from the repository root. The first command only needs MoonBit. The last
command also needs Git, GCC with C11 and `clock_gettime`, Node.js, a working
MoonBit native toolchain and network access on first use.

```bash
moon run cmd/bench --release
moon run cmd/bench --release --target wasm-gc -- 2000
moon run tools/reference.mbtx
```

The benchmark prints elapsed milliseconds, RTF, real-time speed and a
checksum for each of six profiles. It warms up with 20 frames, then takes
the median of five encoder times and five decoder times. Each trial uses
fresh codec state and repeats the same input PCM block. The decoder reads
all encoded blocks in order. Timing excludes setup, file I/O and process
startup. The checksum sums the first coded byte and first decoded sample
per block. The default 200-frame run produced `6657522` on Windows.

The [reference script](tools/reference.mbtx) checks out
[google/liblc3 at f9c127f](https://github.com/google/liblc3/tree/f9c127fd35975a0494b9e187589501ee984dc4b6)
(Apache-2.0) in `_build/liblc3`. It verifies the revision and clean tree,
builds `elc3`, `dlc3` and the [standalone C benchmark](tools/bench_liblc3.c),
and uses the native CLI built from this checkout. The codec has no runtime
dependency on those C tools.

The script generates 60 ms of synthetic S16 PCM for each of 20 mono
combinations (8/16/24/32/48 kHz × 2.5/5/7.5/10 ms at 96 kbps) plus 48 kHz
10 ms stereo at 160 kbps. Both encoders produce a file. Both decoders read
each file. The checks require matching WAV headers and lengths, no decoder
errors or unexpected PLC, peak decoder difference ≤ 1 LSB, RMS ≤ 0.1 LSB
and MoonBit round-trip SNR ≥ 10 dB for each stream. A separate damaged
frame verifies CLI concealment counts. Generated inputs and outputs stay
under `_build/reference/`.

The same run compares 500 frames per profile on C `-O2` and `-O3` and all
four MoonBit targets. Inspect `_build/reference/benchmarks.txt` for the
toolchain versions, measurements and any checksum differences. CPU speed,
compiler settings and runtime warmup affect timings. CI checks correctness
without imposing a speed threshold.

## Historical measurements from 0.3.2–0.3.3

The tables below record earlier sessions. The old per-stage benchmark
decoded a repeated final frame, and the end-to-end table includes different
startup costs. Use the current commands above for comparisons on new hardware.
The cache speedups below refer to the specific historical workloads.

## Test Environment

- **CPU**: 13th Gen Intel(R) Core(TM) i7-13650HX (Windows, AC power)
- **MoonBit Toolchain**: `moon 0.1.20261218` / `moonc v1.0.0-rc3+59b6157b9` (`--release`)
- **C Reference Toolchain**: `gcc 16.1.0` (MSYS2, `-DNDEBUG`, scalar portable build without `-march=native` or ARM NEON/MVE)
- **Wasm-GC / JS Runtime**: Node.js `v22.20.0`
- **Artifacts**:
  - `cmd/wasm_demo` (`wasm-gc`, release): `321,722` bytes (`0` host imports, `42` scalar exports)
  - `cmd/wasm_demo` (`js`, release): `679,164` bytes

> Note: RTF (Real-Time Factor) = processing time / audio duration. Values below `1.0` are faster than real time (`Speed = 1 / RTF`).

---

## 1. Algorithmic & Caching Bottlenecks Eliminated in `0.3.2` (`> 100x` Speedups)

Two super-linear / repeated-initialization bottlenecks in multi-frame and real-time chunked workflows were eliminated in `0.3.2`:

| Workload | Input Scope | `0.3.1` / Uncached | `0.3.2` | Speedup | Root Mechanism |
| :--- | :--- | :---: | :---: | :---: | :--- |
| `Lc3Codec.inspectLc3` (`cmd/wasm_demo`) | 500 stereo 48 kHz 160 kbps blocks (`1,001` channel-frames, `101,220` B) | `372.49 ms` | **`1.32 ms`** | **`282.2x`** | Lazy `cached_lc3 : Lc3File?` replaces `O(N^2)` per-call `Bytes` copy + container re-parse with `O(1)` frame lookup |
| Chunked Sinc Resampler (`resample_pcm_f64`, `wasm-gc`) | 690 x 128-sample WebAudio `AudioWorklet` callbacks (`2.00 s` mono `44.1 -> 48 kHz`) | `1077.37 ms` | **`6.20 ms`** (`322.6x RT`) | **`173.7x`** | 8-entry LRU `SincKernel` cache avoids rebuilding 12,288-tap Blackman-Harris trig table per chunk + 4x unrolled FIR |
| Chunked Sinc Resampler (`resample_pcm_f64`, `js`) | 690 x 128-sample WebAudio callbacks (`2.00 s` mono `44.1 -> 48 kHz`) | `700.27 ms` | **`8.12 ms`** (`246.3x RT`) | **`86.2x`** | Same 8-entry LRU `SincKernel` cache + unrolled interior FIR |
| Chunked Sinc Resampler (`resample_pcm_f64`, `wasm-gc`) | 200 x 10 ms stereo blocks (`2.00 s` stereo `44.1 -> 48 kHz`, `192,000` samples) | `268.29 ms` | **`6.78 ms`** (`295.0x RT`) | **`39.6x`** | 8-entry LRU `SincKernel` cache + 2x stereo unrolled interior FIR |

---

## 2. Core Single-Pass LC3 DSP Throughput (`2,000` Frames Steady-State)

In `0.3.2`, core per-frame encoder/decoder paths were optimized without altering any IEEE-754 rounding order (`100%` bit-identical checksums across all 6 profiles):

1. **Zero per-frame heap allocations in steady state**: pre-allocated `MdctScratch`, `SnsEncScratch` / `SnsDecScratch`, `TnsEncScratch` / `tns_rc`, `SpecAnalysis.e_q16`, `LtpfAnalysis` / `LtpfSynthesis` buffers, `eb_buf`, and reusable `BitWriter::reset(nbytes)`.
2. **Precomputed tables & hardware intrinsics**: 320-element `sns_tilt_table` + `sns_floor_min` (removing 65 `@math.pow` calls per encoded frame), transposed `dct16_mt` with unrolled row dot products, `32 - ac_range.clz()` arithmetic coder normalization (`i32.clz` / `Math.clz32`), scalar register promotion + `ord <= 4` fast branch in `tns_synthesize_scratch`, and pre-converted `Double` autocorrelation buffers with 4x unrolled `ltpf_dot_d`.

| Profile | Audio | `0.3.1` `wasm-gc` Enc | `0.3.2` `wasm-gc` Enc | Enc Speedup | `0.3.1` `wasm-gc` Dec | `0.3.2` `wasm-gc` Dec | Dec Speedup | Checksums (Enc / Dec) |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| `sr8k_10m_24k_mono` | 20.0 s | — | **`29.12 ms`** (`686.8x RT`) | — | — | **`10.92 ms`** (`1832.2x RT`) | — | `22000 / 5502412` |
| `sr16k_10m_32k_mono` | 20.0 s | `71.03 ms` | **`35.34 ms`** (`566.0x RT`) | **`2.01x`** | `21.59 ms` | **`15.95 ms`** (`1253.7x RT`) | **`1.35x`** | `411996 / 2890913` |
| `sr16k_7m5_32k_mono` | 15.0 s | — | **`28.94 ms`** (`518.3x RT`) | — | — | **`13.94 ms`** (`1076.4x RT`) | — | `323995 / 31955938` |
| `sr32k_10m_64k_mono` | 20.0 s | — | **`49.70 ms`** (`402.4x RT`) | — | — | **`32.64 ms`** (`612.7x RT`) | — | `318081 / 2881571` |
| `sr48k_10m_96k_mono` | 20.0 s | `83.02 ms` | **`61.06 ms`** (`327.5x RT`) | **`1.36x`** | `35.45 ms` | **`23.36 ms`** (`856.3x RT`) | **`1.52x`** | `318081 / 2450732` |
| `sr48k_10m_160k_stereo` | 20.0 s | `174.51 ms` | **`117.38 ms`** (`170.4x RT`) | **`1.49x`** | `59.86 ms` | **`41.74 ms`** (`479.2x RT`) | **`1.43x`** | `44000 / 20046009` |

*(Cumulative trajectory on `2,000`-frame `sr16k_10m_32k_mono` encode: `0.2.0` JS `3375.42 ms` -> `0.2.2` JS `806.83 ms` -> `0.3.2` JS `137.50 ms` (**`24.5x`** cumulative JS speedup) -> `0.3.2` `wasm-gc` `35.34 ms` (**`95.5x`** cumulative speedup over initial `0.2.0` JS).)*

---

## 3. Same-Session Per-Profile Comparison vs C `google/liblc3` (`500` Frames, `20`-Frame Warmup)

All four backends below were measured back-to-back in one session (`bench_liblc3_O2.exe` / `bench_liblc3_O3.exe`: 7-run median; `wasm-gc` / `js`: 5-run median). All checksums match identically across C `liblc3`, `wasm-gc`, and `js` (`5500/1063050`, `102996/720413`, `80995/7969438`, `79581/718571`, `79581/611732`, `11000/5004009`).

### Encode Time & RTF (`500` Frames)

| Profile | Audio | C `liblc3 -O2` | C `liblc3 -O3` | `wasm-gc` (`0.3.2`) | `js` (`0.3.2`) | `wasm-gc` / C `-O2` | `js` / `wasm-gc` |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| `sr8k_10m_24k_mono` | 5000 ms | 2.37 ms (0.0005) | 3.85 ms (0.0008) | 12.48 ms (0.0025, 400.5x RT) | 39.82 ms (0.0080, 125.6x RT) | 5.27x | 3.19x |
| `sr16k_10m_32k_mono` | 5000 ms | 4.76 ms (0.0010) | 5.26 ms (0.0011) | 12.59 ms (0.0025, 397.0x RT) | 50.29 ms (0.0101, 99.4x RT) | 2.64x | 3.99x |
| `sr16k_7m5_32k_mono` | 3750 ms | 4.18 ms (0.0011) | 3.18 ms (0.0008) | 8.69 ms (0.0023, 431.4x RT) | 33.37 ms (0.0089, 112.4x RT) | 2.08x | 3.84x |
| `sr32k_10m_64k_mono` | 5000 ms | 5.70 ms (0.0011) | 5.94 ms (0.0012) | 12.45 ms (0.0025, 401.5x RT) | 47.51 ms (0.0095, 105.2x RT) | 2.18x | 3.82x |
| `sr48k_10m_96k_mono` | 5000 ms | 5.60 ms (0.0011) | 4.98 ms (0.0010) | 16.56 ms (0.0033, 301.9x RT) | 73.68 ms (0.0147, 67.9x RT) | 2.96x | 4.45x |
| `sr48k_10m_160k_stereo` | 5000 ms | 14.54 ms (0.0029) | 11.20 ms (0.0022) | 37.27 ms (0.0075, 134.1x RT) | 173.64 ms (0.0347, 28.8x RT) | 2.56x | 4.66x |

### Decode Time & RTF (`500` Frames)

| Profile | Audio | C `liblc3 -O2` | C `liblc3 -O3` | `wasm-gc` (`0.3.2`) | `js` (`0.3.2`) | `wasm-gc` / C `-O2` | `js` / `wasm-gc` |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| `sr8k_10m_24k_mono` | 5000 ms | 0.74 ms (0.0001) | 0.95 ms (0.0002) | 4.25 ms (0.0009, 1176.5x RT) | 10.29 ms (0.0021, 485.8x RT) | 5.74x | 2.42x |
| `sr16k_10m_32k_mono` | 5000 ms | 2.06 ms (0.0004) | 1.82 ms (0.0004) | 6.69 ms (0.0013, 747.7x RT) | 19.34 ms (0.0039, 258.5x RT) | 3.25x | 2.89x |
| `sr16k_7m5_32k_mono` | 3750 ms | 2.00 ms (0.0005) | 0.91 ms (0.0002) | 3.33 ms (0.0009, 1127.7x RT) | 8.68 ms (0.0023, 432.2x RT) | 1.67x | 2.61x |
| `sr32k_10m_64k_mono` | 5000 ms | 3.56 ms (0.0007) | 3.14 ms (0.0006) | 7.92 ms (0.0016, 631.1x RT) | 37.47 ms (0.0075, 133.4x RT) | 2.22x | 4.73x |
| `sr48k_10m_96k_mono` | 5000 ms | 3.22 ms (0.0006) | 2.66 ms (0.0005) | 7.62 ms (0.0015, 656.2x RT) | 29.88 ms (0.0060, 167.3x RT) | 2.37x | 3.92x |
| `sr48k_10m_160k_stereo` | 5000 ms | 8.00 ms (0.0016) | 5.03 ms (0.0010) | 15.88 ms (0.0032, 314.8x RT) | 63.77 ms (0.0128, 78.4x RT) | 1.99x | 4.02x |

---

## 4. End-to-End `cmd/bench` Comparison (6 Profiles x 200 Frames = `11.5 s` Audio, Enc + Dec)

| Target | Measurement Scope | `0.3.2` Session Median (RTF, Speed) | `0.2.2` Session Median | `0.2.0` Session Median |
| :--- | :--- | :---: | :---: | :---: |
| `wasm-gc` (Node v22) | `_start()` only (excludes module compile; `total_checksum=6657522`) | **`57.46 ms`** (`0.0050`, **`200.1x RT`**) | `326.03 ms` (`35.3x RT`) | `173.15 ms` (`66.4x RT`) |
| `native` (release `.exe`) | Full subprocess execution (includes OS process spawn) | **`117.10 ms`** (`0.0102`, **`98.2x RT`**) | `401.41 ms` (`28.6x RT`) | `234.52 ms` (`49.0x RT`) |
| `js` (Node v22) | Full `node` subprocess (includes Node startup + JIT) | **`587.01 ms`** (`0.0510`, **`19.6x RT`**) | `2356.60 ms` (`4.9x RT`) | `1972.60 ms` (`5.8x RT`) |

---

## 5. Algorithmic Lower Bounds & Limitations

- **Why `> 100x` speedups apply to `O(N^2)` / repeated-table paths rather than single-frame LC3 DSP**:
  - `inspectLc3` (`282.2x`) and WebAudio 128-sample chunked sinc resampling (`173.7x`) achieved `> 100x` speedups because prior implementations repeated container parsing or 12,288-tap trigonometric kernel synthesis per call.
  - By contrast, single-frame LC3 encoding/decoding in `wasm-gc` (`0.3.2`) already runs within **`1.67x–3.25x`** of `gcc -O2` C `liblc3` on 16–48 kHz profiles (`170x–1,832x` real-time). LC3's 24-bit context-adaptive arithmetic range coder (`spec.mbt`, `bits.mbt`, `bits_enc.mbt`), TNS all-pole lattice filter (`tns.mbt`), and mixed-radix MDCT (`mdct.mbt`) carry strict serial bit-by-bit and bin-by-bin data dependencies, and `liblc3` uses `float32` whereas this library uses IEEE-754 `Double` (`float64`) throughout DSP stages. Consequently, further single-core scalar speedups on single-frame encode/decode are physically bounded by native C performance (~2x ceiling) unless multi-file worker parallelism or SIMD `float32x4` intrinsics are introduced.
- **Clock/scheduling variance**: Laptop dynamic CPU frequency boost shifts absolute sub-50 ms timings across separate power/thermal sessions; always compare ratios measured back-to-back within the same session.
