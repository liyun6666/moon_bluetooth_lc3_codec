# Benchmark Report (`0.2.2`)

Reproducible performance measurements for `liyun6666/moon_bluetooth_lc3_codec` (`0.2.2`, zero C/FFI runtime dependencies), compared on the same host against compiled C `google/liblc3`.

## Test Environment

- **CPU**: 13th Gen Intel(R) Core(TM) i7-13650HX (Windows, AC power / `BatteryStatus=2`)
- **MoonBit Toolchain**: `moon 0.1.20261023` (`--release`)
- **C Reference Toolchain**: `gcc 16.1.0` (MSYS2, `-DNDEBUG`, scalar portable build without `-march=native` or ARM NEON/MVE)
- **Wasm-GC / JS Runtime**: Node.js `v22.20.0`
- **Artifacts**:
  - `cmd/wasm_demo` (`wasm-gc`, release): `289,923` bytes (`0` host imports, `18` exports)
  - `cmd/wasm_demo` (`js`, release): `481,876` bytes
  - `cmd/bench` (`native`, release): `1,106,432` bytes

> Note: RTF (Real-Time Factor) = processing time / audio duration. Values below `1.0` are faster than real time.

## Same-Session Per-Profile Comparison (500 frames/profile, 20-frame warmup)

All four rows below were measured back-to-back in one session (`bench_liblc3_O2.exe` / `bench_liblc3_O3.exe`: median of 7 runs; `wasm-gc` / `js`: median of 5 runs). All checksums match identically across C `liblc3`, `wasm-gc`, and `js` (`5500/1063050`, `102996/720413`, `80995/7969438`, `79581/718571`, `79581/611732`, `11000/5004009`).

### Encode Time & RTF (500 frames)

| Profile | Audio | C `liblc3 -O2` | C `liblc3 -O3` | `wasm-gc` | `js` | `wasm-gc` / C `-O2` | `js` / `wasm-gc` |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| `sr8k_10m_24k_mono` | 5000 ms | 13.00 ms (0.0026) | 15.28 ms (0.0031) | 66.30 ms (0.0133, 75.4x RT) | 161.96 ms (0.0324, 30.9x RT) | 5.10x | 2.44x |
| `sr16k_10m_32k_mono` | 5000 ms | 15.05 ms (0.0030) | 20.02 ms (0.0040) | 72.93 ms (0.0146, 68.6x RT) | 170.18 ms (0.0340, 29.4x RT) | 4.85x | 2.33x |
| `sr16k_7m5_32k_mono` | 3750 ms | 9.13 ms (0.0024) | 11.30 ms (0.0030) | 66.05 ms (0.0176, 56.8x RT) | 174.04 ms (0.0464, 21.5x RT) | 7.24x | 2.63x |
| `sr32k_10m_64k_mono` | 5000 ms | 24.56 ms (0.0049) | 40.66 ms (0.0081) | 76.08 ms (0.0152, 65.7x RT) | 254.07 ms (0.0508, 19.7x RT) | 3.10x | 3.34x |
| `sr48k_10m_96k_mono` | 5000 ms | 30.62 ms (0.0061) | 31.10 ms (0.0062) | 89.08 ms (0.0178, 56.1x RT) | 364.33 ms (0.0729, 13.7x RT) | 2.91x | 4.09x |
| `sr48k_10m_160k_stereo` | 5000 ms | 66.53 ms (0.0133) | 40.56 ms (0.0081) | 187.69 ms (0.0375, 26.6x RT) | 632.51 ms (0.1265, 7.9x RT) | 2.82x | 3.37x |

### Decode Time & RTF (500 frames)

| Profile | Audio | C `liblc3 -O2` | C `liblc3 -O3` | `wasm-gc` | `js` | `wasm-gc` / C `-O2` | `js` / `wasm-gc` |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| `sr8k_10m_24k_mono` | 5000 ms | 3.15 ms (0.0006) | 1.66 ms (0.0003) | 19.06 ms (0.0038, 262.3x RT) | 33.91 ms (0.0068, 147.4x RT) | 6.05x | 1.78x |
| `sr16k_10m_32k_mono` | 5000 ms | 6.15 ms (0.0012) | 4.58 ms (0.0009) | 28.30 ms (0.0057, 176.7x RT) | 51.00 ms (0.0102, 98.0x RT) | 4.60x | 1.80x |
| `sr16k_7m5_32k_mono` | 3750 ms | 7.35 ms (0.0020) | 3.64 ms (0.0010) | 20.91 ms (0.0056, 179.3x RT) | 29.81 ms (0.0079, 125.8x RT) | 2.84x | 1.43x |
| `sr32k_10m_64k_mono` | 5000 ms | 15.35 ms (0.0031) | 8.93 ms (0.0018) | 45.21 ms (0.0090, 110.6x RT) | 83.07 ms (0.0166, 60.2x RT) | 2.95x | 1.84x |
| `sr48k_10m_96k_mono` | 5000 ms | 14.10 ms (0.0028) | 11.73 ms (0.0023) | 34.07 ms (0.0068, 146.7x RT) | 91.69 ms (0.0183, 54.5x RT) | 2.42x | 2.69x |
| `sr48k_10m_160k_stereo` | 5000 ms | 26.31 ms (0.0053) | 27.37 ms (0.0055) | 65.34 ms (0.0131, 76.5x RT) | 169.63 ms (0.0339, 29.5x RT) | 2.48x | 2.60x |

## JS Backend Profiling & `ltpf_dot` Fix (`0.2.2`)

In `0.2.0`/`0.2.1`, the JS encoder ran 8.9x–16.2x slower than `wasm-gc`. Node.js `--cpu-prof` sampling of 2000 `sr16k_10m_32k_mono` encode frames attributed the bottleneck to `ltpf_dot` in `ltpf.mbt`:

- **Before (`Int64` accumulator, `3375.42 ms`, 1726 samples)**: generated code wrapped every multiply-add in `BigInt(...)` and `BigInt.asUintN(64, ...)`. Top self-time contributors: `ltpf__dot` 46.0%, `ltpf__correlate` 13.7%, `(garbage collector)` 12.1%.
- **Change**: switched `ltpf_dot` accumulation to IEEE-754 `Double` (`((v + 32.0) / 64.0).floor()`). For Q15/Q14 `int16` LTPF buffers with `n <= 128`, `|sum| <= 2^41 << 2^53`, so every multiply-add and floor shift by 64 is exact without `BigInt` allocation. `ltpf_filter_hp50` remains `Int64` because its Q30 intermediate products reach `~2^61` (would lose precision in `Double`).
- **After (`Double` accumulator, `806.83 ms`, 588 samples, same session)**: **4.18x** speedup; `ltpf__dot` is inlined into `ltpf__correlate` (10.4% self-time), GC dropped to 3.6%, and `ltpf__filter__hp50` accounts for 3.9%. Same-session `js / wasm-gc` encode ratio dropped from 8.9x–16.2x (`0.2.0`) to 2.33x–4.09x (`0.2.2`), with identical checksums across all 6 profiles and all 70/70 tests passing on all 3 targets.

## End-to-End `cmd/bench` Comparison (6 profiles x 200 frames = 11.5 s audio, enc + dec)

| Target | Measurement Scope | `0.2.2` Session Median (RTF) | `0.2.0` Earlier Session (RTF) |
| :--- | :--- | :---: | :---: |
| `wasm-gc` (Node v22) | `_start()` only (excludes module compile) | 326.03 ms (0.0284, 35.3x RT) | 173.15 ms (0.0151, 66.4x RT) |
| `native` (release `.exe`) | Full subprocess execution (includes spawn) | 401.41 ms (0.0349, 28.6x RT) | 234.52 ms (0.0204, 49.0x RT) |
| `js` (Node v22) | Full `node` subprocess (includes startup) | 2356.60 ms (0.2049, 4.9x RT) | 1972.60 ms (0.1715, 5.8x RT) |

## Observations & Limitations

- **`wasm-gc` remains the recommended browser target**: 289,923 B uncompressed, 0 host imports, 26.6x–75.4x RT encoding and 76.5x–262.3x RT decoding in this session (within 2.4x–7.2x of scalar `gcc -O2` C `liblc3`).
- **Clock/scheduling variance**: On this Windows laptop, absolute timings shifted noticeably across sessions (and between `gcc -O2` and `-O3` on sub-50 ms loops) due to dynamic CPU frequency scaling and OS scheduling. Compare ratios measured within the same session rather than mixing absolute values from different runs.
- **C reference scope**: The C `liblc3` binary is a portable scalar build (`gcc -O2`/`-O3`, no `-march=native`, no ARM NEON/MVE assembly), and `bench_liblc3.c` encodes the last frame of the loop for decoding while `cmd/wasm_demo` encodes a single frame for decoding.
- **Reproduce**:
  ```bash
  moon run cmd/bench --release
  moon build cmd/wasm_demo --target wasm-gc --release
  moon build cmd/wasm_demo --target js --release
  ```
