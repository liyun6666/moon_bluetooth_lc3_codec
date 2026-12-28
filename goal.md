# moon_bluetooth_lc3_codec 工程目标与里程碑（goal.md）

## 1. 项目定位与目标

`liyun6666/moon_bluetooth_lc3_codec` 是面向 **Bluetooth SIG LC3 v1.0** 与 **ETSI TS 103 634**（非高分辨率模式）的纯 MoonBit 音频编解码库，零外部 C/FFI 运行时依赖，一次编写即可同时编译运行于 `wasm-gc`、`js` 与 `native` 三端。

项目严格对标 Google 官方开源参考实现 [`google/liblc3`](https://github.com/google/liblc3)（Apache-2.0），补齐 MoonBit 音频生态在现代蓝牙 LE Audio 低时延通信编解码领域的空白。

---

## 2. 初验里程碑：`0.1.0` / `0.1.1`（已完成）

- 帧几何与错误模型（`types.mbt`）、规范查表（`tables_*.mbt`）；
- 双端比特流与 24-bit 算术范围译码器（`bits.mbt`）；
- 完整 LC3 解码合成管线：`spec.mbt`、`tns.mbt`、`sns.mbt`、`mdct.mbt`、`ltpf.mbt`、`plc.mbt`；
- 单/多声道 `Decoder` / `MultiChannelDecoder`（S16/S24/Float64，1-8 声道，上采样）、`.lc3`（`0xCC1C`）解析与 WAV 编解码；
- 11 组 `google/liblc3` 真实码流逐样差分对拍全部满足 `Max Abs Diff <= 1 LSB` 且 `RMS <= 0.05 LSB`；
- `0.1.1` 补齐官方完整未删改 Apache-2.0 `LICENSE` 正文（11,357 字节）与全部衍生源码文件顶部上游版权/移植声明。

---

## 3. 终验里程碑：`0.2.0`（已完成）

### 已交付核心扩展能力
1. **双端比特流写入器与算术范围编码器（`bits_enc.mbt`, `tables_enc.mbt`）**：
   - 完整实现 `BitWriter` 前向 24-bit 算术范围编码（进位传播、`cache`/`carry_count`、`ac_terminate`）与后向明文位打包；
   - 补充 `tns_order_bits`、`tns_coeffs_bits`、`spectrum_bits` 比特代价表与 `0xFF` 连续进位测试。
2. **时域与频域分析前端**：
   - `attdet.mbt`：32/48 kHz、7.5/10 ms 时域瞬态攻击检测器；
   - `mdct.mbt`：补齐 `mdct_forward` 正向 MDCT（分析窗、预/后旋转与降采样缩放），在全部 9 组 `(dt, sr)` 配置下通过 TDAC 重建验证；
   - `energy.mbt` & `bwdet.mbt`：64 频带能量估计、近 Nyquist 标志与两阶段有效带宽检测。
3. **声学整形与基音分析**：
   - `sns.mbt`：16 维比例因子计算、攻击平滑、32x8 低/高频码本搜索、正交 DCT-16、四候选 MPVQ 脉冲搜索、枚举编码、38-bit 打包与前向频谱整形；
   - `tns.mbt`：分段归一化自相关、Levinson-Durbin 递推 LPC、低码率加权、反射系数转换量化与前向格型滤波；
   - `ltpf.mbt`：50 Hz 高通二阶滤波、12.8 kHz / 6.4 kHz 降采样相关性搜索、分数基音精细化与激活滞回判别。
4. **频谱量化、码率控制环、编码 API 与 `.lc3` 容器写出**：
   - `spec.mbt`：4-bin 对数能量估计与二分全局增益搜索、比特预算精确计算、增益微调、残差/LSB 编码与噪声因子估计；
   - `encoder.mbt`：公开 `Encoder`（S16/S24/Float64 输入、`disable_ltpf`、`sr_pcm >= sr` 降采样）与 1-8 声道 `MultiChannelEncoder`；
   - `lc3bin.mbt`：`Lc3File::from_pcm_s16`（含延迟补偿尾部补零）与 `Lc3File::to_bytes` 标准 `0xCC1C` `.lc3` 写出。
5. **双向互操作验证、三端基准与浏览器 Wasm-GC 演示**：
   - `interop_test.mbt`：13 组 `moon_bluetooth_lc3_codec 编码 -> google/liblc3 dlc3 解码 / elc3 字节对比` 测试（覆盖 8-48 kHz、7.5/10 ms、LSB 高码率、立体声、48->16 kHz 降采样、瞬态冲击、静音与有声 LTPF）：全部 `0` 解码错误，**11/13 组与 `elc3` 逐字节 100.0% 一致**，其余 2 组（`sr48k_7m5_128k_mono` 97.67%，`sr48k_10m_160k_stereo` >99%）SNR 与 `liblc3` 偏差 <= 0.01 dB；
   - `cmd/main`：完整演示 `liblc3` 解码、纯 MoonBit `encode -> .lc3 -> parse -> decode -> WAV` 往返（压缩比与 SNR 输出）及丢包 PLC 恢复；
   - `cmd/bench` & `BENCHMARK.md`：实测 `wasm-gc`、`native`、`js` 三端吞吐与 RTF（`wasm-gc` 289,902 字节 / 0 imports：编码 41.8x-175.8x RT，解码 131.3x-536.1x RT）；
   - `cmd/wasm_demo` & `docs/index.html` / `docs/wasm_demo.wasm`：客户端纯 Wasm-GC WebAudio 试听演示页面（已通过 Chromium 实测加载、参数切换、PLC 触发与波形渲染，0 控制台错误）；
   - 全量 **70 项测试**（含 README doctest）在 `wasm-gc`、`js`、`native` 三端 100% 通过，`moon check --deny-warn` 零警告；
   - GitHub Actions CI 覆盖 `moon fmt --check`、`moon check --deny-warn`、三端测试、`cmd/main`、`cmd/bench --release` 及 `cmd/wasm_demo` `wasm-gc`/`js` 构建；
   - 发布 `liyun6666/moon_bluetooth_lc3_codec@0.2.0` 至 `mooncakes.io` 与 GitHub `v0.2.0` 标签（注：`v0.2.0` 标签 CI 运行 `51075444073` 在 `moon 0.1.20261207` 上因 `cmd/wasm_demo/moon.pkg` 缺少 `pkgtype` 失败，已由 `v0.2.1` 修复）。

### 后续维护与生产化升级（`0.2.1` – `0.3.4`）
- `0.2.1`：迁移 `cmd/wasm_demo` 至 `pkgtype(kind: "foreign_library")` 与 `#export_name`，修复 `moon 0.1.20261207+` `--deny-warn` 构建错误；
- `0.2.2`：通过 V8 `--cpu-prof` 定位并将 `ltpf_dot` 改为 IEEE-754 `Double` 精确整数累加（消除 JS 端 `BigInt` 分配，2000 帧 JS 编码提速 4.18x），补充同机 C `google/liblc3`（`gcc -O2` / `-O3`）对照基准至 `BENCHMARK.md`，升级 CI `actions/checkout` 至 `v7`（Node 24），启用 GitHub Pages 在线演示（<https://liyun6666.github.io/moon_bluetooth_lc3_codec/>）；
- `0.2.3`：加固 WAV 有符号块长回绕、`.lc3` 负数/上采样 `total_samples` 溢出、`decode_core` 切片偏移溢出、`load_f64` `NaN`/越界输入钳位及演示页面 `textContent` 安全渲染；
- `0.2.4`：新增 16 组 `2.5/5 ms` LC3plus non-HR 编码互操作对拍（16/16 `dlc3` 0 错误，11/16 逐字节一致，并定位上游 `liblc3` `f0` 除零 `+inf` 伪基音问题），补齐前置 `offset`/`stride` 边界校验与 640 帧带哨兵槽模糊测试；
- `0.2.5` – `0.2.6`：补齐对称 `Lc3File::from_wav`、`Decoder::decode_plc_s24`（及全部 PLC 入口的 `check_pcm_bounds` 校验）、`MultiChannelEncoder`/`MultiChannelDecoder` 全格式（S16/S24/Float64）与多声道块级 PLC API，封装不透明公开类型隐藏内部 DSP 缓冲，新增 9 组 `2.5/5 ms` 解码逐样差分测试，并在 CI 中开启 `moon test --deny-warn` 与 `moon info` 接口一致性校验；
- `0.2.7`：升级至 `moonc v1.0.0-rc3` 验证全量零警告，新增 24-bit PCM（`S24_3LE` 及 `WAVE_FORMAT_EXTENSIBLE`）与 32/64-bit IEEE 浮点 WAV 读写及 `Lc3File` 24-bit/浮点转码并与 `elc3` / `dlc3 -b 24` 对拍，CI 扩展至 `wasm-gc`、`wasm`、`js`、`native` 四端测试，正式标记早期改名前 Mooncakes 包废弃；
- `0.2.8`：升级在线 Wasm-GC 演示工作台（LE Audio/Auracast/LC3plus 预设、元音共振峰人声与音乐琶音合成、麦克风录音、A/B/C 丢包置零对比试听、丢包边界波形放大与残差叠加、1024 点 FFT 频谱分析、`.lc3` 逐帧检查器与浏览器在线基准面板）及 README 架构图；
- `0.3.0` – `0.3.1`：新增 512 相位 Blackman-Harris 窗 sinc 多相重采样器（支持 `44.1 kHz`/`22.05 kHz`/`96 kHz` 真实 WAV 文件直转，`> 75 dB` SNR）、支持 128 样本 WebAudio 任意分块与动态自适应码率切换的 `StreamEncoder`/`StreamDecoder`、免合成帧头解剖器 `probe_frame`、支持真实磁盘文件读写的 CLI 工具（`encode`/`decode`/`info`/`verify`）及零依赖 Node.js/浏览器 ES Module SDK（`docs/lc3.mjs`），四端 111/111 测试全通；
- `0.3.2`：消除 `inspectLc3` 容器重复解析 `O(N^2)` 瓶颈（1001 声道帧 `372.49 ms -> 1.32 ms`，提速 `282.2x`）与流式分块 sinc 核重复构建瓶颈（690x128 样本 WebAudio 分块 `1077.37 ms -> 6.20 ms`，提速 `173.7x`）；实现核心编解码热路径稳态零堆分配、预计算 SNS 斜率表与转置 DCT-16、`clz` 算术编码归一化、TNS 标量寄存器提升与 `ord <= 4` 快速分支（`wasm-gc` 稳态编码 `170.4x–686.8x RT`、解码 `479.2x–1832.2x RT`，16–48 kHz 达标量 C `liblc3 -O2` 的 `1.67x–3.25x` 以内，全部校验和 100% 一致）；补齐 `mbt check` 公开 API 文档测试与 Linux/macOS/Windows 三平台 CI 矩阵；
- `0.3.3`：迁移全部公开数据与错误类型至 MoonBit 1.0 RC3 `#derive(Debug, Eq)` 与 `Show for Lc3Error`，补齐 100% 公开符号文档注释，新增 `.moonignore` 发包过滤与 `examples/` 开箱即用音频样例，并在 CI 中加入 `moon test --target all --release --deny-warn`（四后端 debug + release **121/121** 测试全通，核心 DSP 模块覆盖率 `91.7%–99.3%`）。

- `0.3.4`：修复 CLI 损坏帧 PLC 统计，新增 21 组实时生成的 liblc3 双向互操作验证，提供可复现的编解码计时和 C 对照，三平台 CI 均配置四后端 debug 和 release 测试。

### 明确非目标（边界说明）
- 不实现蓝牙主机协议栈（BLE ISO / HCI / GAP / BAP 传输层），专注纯音频编解码与 `.lc3`/`.wav` 容器层；
- 不依赖任何外部 C 库或系统音频驱动（`liblc3` 仅作为离线差分对照与同机基准测试基线）；
- 不包含 LC3plus HR 高分辨率模式（96 kHz / 48 kHz HR）；
- 当前 C `liblc3` 对照为便携标量构建（`gcc -O2`/`-O3`，未启用 `-march=native` 或 ARM NEON/MVE）。
