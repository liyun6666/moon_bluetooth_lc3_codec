# 项目申报书

## 1. 项目名称
`moon_bluetooth_lc3_codec`（模块名：`liyun6666/moon_bluetooth_lc3_codec`）

## 2. 项目简介
`moon_bluetooth_lc3_codec` 是面向 **Bluetooth SIG LC3 v1.0** 与 **ETSI TS 103 634**（非高分辨率模式）标准的纯 MoonBit 音频编解码库与工具集，核心库零外部依赖、零 C/FFI 运行时依赖，可直接编译运行于 `wasm-gc`、`wasm`、`js` 与 `native` 四端。项目现已完成 `0.3.4` 生产化与性能优化闭环：完整实现 LC3 / LC3plus（非高分辨率模式）编解码器、单/多声道块级 PLC 丢包隐藏、任意分块与动态变码率流式编解码（`StreamEncoder`/`StreamDecoder`）、任意采样率窗 sinc 多相重采样（直接支持 `44.1 kHz` 等非标准率 16/24/32f/64f `.wav` <-> `.lc3` 转码）、免合成帧头解剖器（`probe_frame`）、真实磁盘文件 CLI 工具（`encode`/`decode`/`info`/`verify`）、Node/浏览器 ES Module SDK（`docs/lc3.mjs`）及在线 Wasm-GC 工作台（<https://liyun6666.github.io/moon_bluetooth_lc3_codec/>）。

## 3. 项目方向与通用性说明
- **项目方向**：基础工具库 / 多媒体编解码底层组件。
- **生态空白与通用性**：LC3 是蓝牙 5.2+ LE Audio 与 Auracast 的强制标准编解码器，无比特蓄水池、严格按帧字节预算编码，适用于超低时延语音通信、耳机/助听器固件仿真与边缘音频流媒体。纯 MoonBit 实现可直接被音视频/WebRTC 库复用，在浏览器 Wasm-GC 沙箱内无需引入 Emscripten C 工具链（`moonc v1.0.0-rc3` 编译产物 `wasm_demo.wasm` 为 321,592 字节，0 host imports）。

## 4. 预期使用场景
1. **浏览器 / Wasm 端蓝牙 LE Audio 码流实时解码与检验**：
   - *输入*：蓝牙抓包或测试工具导出的标准 `.lc3`（`0xCC1C`）文件或单帧 LC3 字节流（8-48 kHz，7.5/10 ms）。
   - *处理*：在纯 Wasm-GC 环境下调用 `Lc3File::parse` 与 `Decoder::decode_s16` / `decode_f64` 完成算术译码、TNS/SNS 整形、IMDCT 与 LTPF 合成。
   - *输出*：零延迟补偿的 16/24-bit 或浮点 PCM 与标准 WAV 字节流，直接交给 WebAudio 播放或波形可视化组件（已在 `docs/index.html` 实装）。
2. **WebRTC / 边缘低时延语音通信与丢包韧性仿真**：
   - *输入*：按固定 7.5 ms / 10 ms 节拍到达的单/多声道语音帧（含网络抖动导致的丢包空洞或损坏帧）。
   - *处理*：借助 `MultiChannelDecoder` 逐帧解码；遇丢包或比特流越界时调用 `decode_plc_block_s16`（或自动回退 PLC）执行频谱符号扰动与分段衰减隐藏，正常帧到达后自动平滑恢复。
   - *输出*：连续的交错 PCM 音频流与 PLC 触发统计，可直接对接实时语音传输或原生音频输出设备。
3. **跨平台音频转码与编码质量回归流水线（0.2.0 已闭环）**：
   - *输入*：16/24-bit 或浮点 PCM 语音/音乐 WAV 文件及目标码率（20-400 B/帧，1-8 声道）。
   - *处理*：通过 `Encoder` / `MultiChannelEncoder` 完成正向 MDCT、瞬态攻击/带宽检测、SNS VQ/PVQ 搜索、TNS Levinson-Durbin LPC、LTPF 基音分析与频谱算术编码，写出标准 `.lc3` 文件；并在测试套件中与 `google/liblc3` 进行双向交叉验证。
   - *输出*：与 `liblc3` 兼容的 `.lc3` 码流，以及可复现的 SNR/RMS/实时率（RTF）验收报告。

## 5. 核心功能与实测验收证据
- **完整 LC3 解码器 + PLC（`0.1.0` – `0.3.0`）**：双端比特流与 24-bit 算术译码、频谱解码（含残差与高码率 LSB）、TNS 格型逆滤波、SNS MPVQ 反枚举与 DCT-16 逆变换、混合基 FFT/IMDCT（含上采样）、LTPF 分数延迟后置滤波、单/多声道 PLC、免合成帧头解剖器 `probe_frame`、`.lc3` 解析与 16/24-bit PCM 及 32/64-bit IEEE 浮点 WAV 读写；20 组（含 `7.5/10 ms` 与 `2.5/5 ms`）`google/liblc3` 解码差分对拍全部满足 `Max Abs Diff <= 1 LSB`、`RMS <= 0.05 LSB`。
- **完整 LC3 编码器 + 流式/重采样/CLI/SDK 生产管线（`0.2.0` – `0.3.0`）**：
  - `BitWriter`、正向 MDCT、`attdet`/`energy`/`bwdet`、SNS/TNS/LTPF 分析与编码、频谱码率控制环、不透明封装 `Encoder`/`MultiChannelEncoder`、任意分块与动态变码率 `StreamEncoder`/`StreamDecoder`、512 相位 Blackman-Harris 窗 sinc 重采样器（`44.1 kHz` 等任意采样率 `Lc3File::from_wav_auto` / `decode_to_wav_rate`，`> 75 dB` SNR）、真实文件 CLI（`encode`/`decode`/`info`/`verify`）与零依赖 JS/Wasm SDK（`docs/lc3.mjs`）；
  - 29 组双向编码互操作测试 + 24-bit WAV `elc3` / `dlc3 -b 24` 容器对拍全部 `0` 解码错误（22/29 帧测试与 24-bit WAV `.lc3` 容器逐字节 100.0% 一致，并规避了上游 `liblc3` 首帧 `0.0` 除零 `+inf` 伪基音问题）；
  - 全量 **124 项测试**（含 `mbt check` 公开 API 文档测试、640 帧带哨兵槽的 `offset`/`stride` 模糊测试、128 样本流式分块对拍与畸形容器边界测试）在 `wasm-gc`、`wasm`、`js`、`native` 四端 debug 与 `--release` 模式（`moonc v1.0.0-rc3`）下 100% 通过，`moon check --deny-warn --target all` 与 `moon info` 零警告零漂移；
  - 同机基准与性能优化（`BENCHMARK.md`）：`wasm-gc` 稳态编码 `170.4x–686.8x RT`、解码 `479.2x–1832.2x RT`（16–48 kHz 处于标量 `gcc -O2` C `liblc3` 的 `1.67x–3.25x` 以内）；`inspectLc3` 提速 `282.2x`，128 样本 WebAudio 分块 sinc 重采样提速 `173.7x`，JS 端 `sr16k_10m` 编码较 `0.2.0` 累计提速 `24.5x`；
  - 浏览器 Wasm-GC WebAudio 演示工作台（<https://liyun6666.github.io/moon_bluetooth_lc3_codec/>）：支持人声共振峰/音乐琶音/麦克风录音/本地 WAV 编码、外部 `.lc3` 解码、A/B/C 丢包置零对比试听、丢包边界波形缩放与 1024 点 FFT 频谱、`.lc3` 逐帧十六进制检查、16/24/32f `.wav` 下载与本机实时率基准测试。
- **非目标**：不实现 BLE HCI/ISO 无线链路层，不依赖 C FFI 运行时，不含 LC3plus HR 高分辨率模式。

## 6. 项目来源属性
依据公开国际标准（Bluetooth SIG LC3 v1.0 / ETSI TS 103 634）进行的纯 MoonBit 实现，算法架构、规范查表与双向差分测试基线移植/参考并对照 Google 开源参考实现 `google/liblc3`。

## 7. 参考项目信息
- **参考项目名称**：`google/liblc3`（Low Complexity Communication Codec）
- **来源链接**：<https://github.com/google/liblc3>
- **许可证**：Apache License 2.0（本项目采用一致的 `Apache-2.0`，根目录 `LICENSE` 提供逐字未删改的官方正文 11,357 字节，各移植/衍生源码文件顶部均保留 `Copyright 2022 Google LLC` 与 MoonBit 移植修改声明，并在 `README.md` 与 `NOTICE` 中注明归属）

## 8. GitHub 仓库链接
- **仓库地址**：<https://github.com/liyun6666/moon_bluetooth_lc3_codec>
- **Mooncakes 包**：<https://mooncakes.io/docs/liyun6666/moon_bluetooth_lc3_codec>（`v0.3.4`；早期改名前快照 `moon_lc3@0.1.0` 与 `bluetooth_lc3_codec@0.1.0` 已在 Mooncakes 标记 deprecated；`v0.2.0` 标签 CI 已由后续版本修复替代）
- **在线演示**：<https://liyun6666.github.io/moon_bluetooth_lc3_codec/>
- **提交记录**：按子系统拆分的有效工程提交序列，每次均通过 `moon check` 与对应测试（涵盖帧几何、规范查表、双端比特流编解码、频谱/TNS/SNS/MDCT/LTPF 编解码、PLC、容器读写、双向 `liblc3` 对拍、CLI/基准/Wasm-GC 演示、CI、完整 Apache-2.0 合规与文档）。
