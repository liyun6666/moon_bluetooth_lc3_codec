# `cmd/bench` — Multi-Target LC3 Codec Benchmark

Reproducible throughput and checksum benchmark executable for `liyun6666/moon_bluetooth_lc3_codec`.

Runs `MultiChannelEncoder` and `MultiChannelDecoder` across 6 Bluetooth LE Audio LC3 profiles (8–48 kHz, 7.5/10 ms, mono and stereo, 200 frames per profile = 11.5 s total audio) with zero C/FFI runtime dependencies.

```bash
moon run cmd/bench --release
```

See root `BENCHMARK.md` for per-profile RTF tables across `wasm-gc`, `js`, `native`, and scalar `gcc -O2`/`-O3` C `google/liblc3`.
