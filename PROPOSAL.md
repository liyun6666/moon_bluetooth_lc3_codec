# 项目申报书

## 1. 项目名称
`moon_bluetooth_lc3_codec`（模块名：`liyun6666/moon_bluetooth_lc3_codec`）

## 2. 项目简介
`moon_bluetooth_lc3_codec` 是面向 **Bluetooth SIG LC3 v1.0** 与 **ETSI TS 103 634**（非高分辨率模式）标准的纯 MoonBit 音频编解码库，零 C/FFI 依赖，可直接编译运行于 `wasm-gc`、`js` 与 `native` 三端。项目目前已交付 `0.1.0` 完整 LC3 解码器、丢包隐藏（PLC）与 `.lc3`/`.wav` 容器读写，并通过了与 Google 官方参考实现 `google/liblc3` 的全采样率/双帧长/立体声/PLC 逐样差分对拍（`Max Abs Diff ≤ 1 LSB`，`RMS ≤ 0.05 LSB`）；下一阶段（`0.2.0`）将补齐完整 LC3 编码器与双向互操作验证。

## 3. 项目方向与通用性说明
- **项目方向**：基础工具库 / 多媒体编解码底层组件。
- **生态空白与通用性**：截至 2026-12-08 核查 `mooncakes.io` 与 GitHub，MoonBit 音频生态已具备 WAV/FLAC/MP3/Vorbis/Opus 及 FFmpeg 移植（`milkbobo/ffmpeg-moonbit`），但尚无任何纯 MoonBit 的蓝牙 LE Audio **LC3** 编解码实现（包括 `ffmpeg-moonbit` 亦不包含 LC3）。LC3 是蓝牙 5.2+ LE Audio 与 Auracast 的强制标准编解码器，无比特蓄水池、严格按帧字节预算编码，广泛用于超低时延语音通信、耳机/助听器固件仿真与边缘音频流媒体。纯 MoonBit 实现可直接被 `moonaudio`、`mbaudio`、`moonrtc` 等下游音视频/WebRTC 库复用，在浏览器 Wasm 沙箱内无需引入 Emscripten C 工具链。

## 4. 预期使用场景
1. **浏览器 / Wasm 端蓝牙 LE Audio 码流实时解码与检验**：
   - *输入*：蓝牙抓包或测试工具导出的标准 `.lc3`（`0xCC1C`）文件或单帧 LC3 字节流（8–48 kHz，7.5/10 ms）。
   - *处理*：在纯 Wasm 环境下调用 `Lc3File::parse` 与 `Decoder::decode_s16` / `decode_f64` 完成算术译码、TNS/SNS 整形、IMDCT 与 LTPF 合成。
   - *输出*：零延迟补偿的 16/24-bit 或浮点 PCM 与标准 WAV 字节流，直接交给 WebAudio 播放或波形可视化组件。
2. **WebRTC / 边缘低时延语音通信与丢包韧性仿真**：
   - *输入*：按固定 7.5 ms / 10 ms 节拍到达的单/双声道语音帧（含网络抖动导致的丢包空洞或损坏帧）。
   - *处理*：借助 `MultiChannelDecoder` 逐帧解码；遇丢包或比特流越界时自动触发 `decode_plc_s16` 执行频谱符号扰动与分段衰减隐藏，正常帧到达后自动平滑恢复。
   - *输出*：连续无爆音的交错 PCM 音频流与 PLC 触发统计，可直接对接 `moonrtc` 或原生音频输出设备。
3. **跨平台音频转码与编码质量回归流水线（0.2.0 闭环）**：
   - *输入*：16/24-bit 或浮点 PCM 语音/音乐 WAV 文件及目标码率（16–320 kbps）。
   - *处理*：通过 `Encoder` 完成 MDCT 分析、带宽/攻击检测、SNS VQ/PVQ 搜索、TNS LPC 与频谱算术编码，写出标准 `.lc3` 文件；并在 CI 中与 `google/liblc3` 进行双向交叉编解码。
   - *输出*：与蓝牙硬件及 `liblc3` 字节级兼容的 `.lc3` 码流，以及可复现的 RMS/SNR/实时率（RTF）验收报告。

## 5. 拟实现的核心功能与工程边界
- **`0.1.0`（初验已完成并发布）**：
  - 双端比特流与 24-bit 算术范围译码器、带宽解析、频谱上下文算术译码（含残差与高码率 LSB 模式）及噪声填充；
  - TNS 反射系数算术译码与全极点格型逆滤波、SNS MPVQ 反枚举 + DCT-16 逆变换 + 64 频带包络合成；
  - 混合基 FFT（$5 \cdot 3^{n_3} \cdot 2^{n_2}$）与 IMDCT 重叠相加（含 16→48 kHz 上采样）、LTPF 分数延迟后置滤波与完整 PLC；
  - 8/16/24/32/48 kHz、2.5/5/7.5/10 ms、1–8 声道 API、`.lc3`/`.wav` 容器、`cmd/main` 演示程序、三端 CI 与 11 组 `liblc3` 黄金差分测试。
- **`0.2.0`（终验扩展计划）**：
  - 完整 LC3 编码器（`BitWriter`、正向 MDCT、攻击/带宽检测、SNS 码本与 MPVQ 搜索、TNS Levinson-Durbin LPC、LTPF 基音搜索、全局增益码率控制环、`.lc3` 容器写出）；
  - 双向 `moon_bluetooth_lc3_codec <-> google/liblc3` 互操作测试集与三端实时率基准报告。
- **非目标**：不实现 BLE HCI/ISO 无线链路层，不依赖任何 C FFI 运行时。

## 6. 项目来源属性
依据公开国际标准（Bluetooth SIG LC3 v1.0 / ETSI TS 103 634）进行的纯 MoonBit 独立实现，算法架构、规范查表与差分测试基线参考并对照 Google 开源参考实现 `google/liblc3`。

## 7. 参考项目信息
- **参考项目名称**：`google/liblc3`（Low Complexity Communication Codec）
- **来源链接**：<https://github.com/google/liblc3>
- **许可证**：Apache License 2.0（本项目采用一致的 `Apache-2.0`，根目录 `LICENSE` 提供完整无删改的 Apache-2.0 官方正文，各移植/衍生源码文件顶部均保留 `Copyright 2022 Google LLC` 与 MoonBit 移植修改声明，并在 `README.md` 与 `NOTICE` 中补充归属说明）

## 8. GitHub 仓库链接
- **仓库地址**：<https://github.com/liyun6666/moon_bluetooth_lc3_codec>
- **提交记录**：已包含 18 次按子系统拆分、每次均通过 `moon check` 与单元测试的有效 Git 提交（涵盖帧几何、规范查表、双端算术译码、频谱解码、TNS、SNS、混合基 FFT/IMDCT、LTPF/PLC、多声道解码器、容器、11 组 `liblc3` 差分测试、S24/Float64 与多声道隔离边界测试、CLI/CI、跨版本兼容、完整 Apache-2.0 许可合规与文档）。
