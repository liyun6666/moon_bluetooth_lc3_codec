# moon_bluetooth_lc3_codec 工程目标与里程碑（goal.md）

## 1. 项目定位与目标

`liyun6666/moon_bluetooth_lc3_codec` 是面向 **Bluetooth SIG LC3 v1.0** 与 **ETSI TS 103 634**（非高分辨率模式）的纯 MoonBit 音频编解码库，零外部 C/FFI 依赖，一次编写即可同时编译运行于 `wasm-gc`、`js` 与 `native` 三端。

项目严格对标 Google 官方开源参考实现 [`google/liblc3`](https://github.com/google/liblc3)（Apache-2.0），补齐 MoonBit 音频生态在现代蓝牙 LE Audio 低时延通信编解码领域的空白。

---

## 2. 初验里程碑：`0.1.0`（已完成）

### 核心交付边界
1. **帧几何与错误模型（`types.mbt`）**：支持 8 / 16 / 24 / 32 / 48 kHz 全 5 档采样率、7.5 ms / 10 ms（LC3 标准）与 2.5 ms / 5 ms（LC3plus 非 HR）帧长、帧字节数/码率互转与算法延迟计算。
2. **规范查表（`tables_*.mbt`）**：完整转换 Bluetooth SIG LC3 频带边界、SNS 码本与 MPVQ 偏移表、TNS 与频谱算术编码概率模型、混合基 FFT 旋转因子、MDCT 窗函数与 LTPF 分数延迟滤波器系数。
3. **双端比特流与算术译码器（`bits.mbt`）**：前向 24-bit 算术范围译码 + 后向 32-bit 累加器明文位读取 + 缓冲区越界/交叉冲突检测 + 带宽字段解析。
4. **完整 LC3 解码合成管线**：
   - `spec.mbt`：上下文自适应二元组频谱算术译码、残差位与高码率 LSB 细化、全局增益反量化（$10^{g/28}$）与确定性噪声填充；
   - `tns.mbt`：TNS 阶数与反射系数算术译码、Q15 反量化与全极点格型逆滤波；
   - `sns.mbt`：38-bit 复用解包、MPVQ 脉冲突发反枚举、单位能量归一化、16 点 DCT-II 逆变换、16→64 线性插值与频带包络恢复；
   - `mdct.mbt`：混合基 FFT（$5 \cdot 3^{n_3} \cdot 2^{n_2}$）与 IMDCT 预/后旋转、对称折叠加窗、重叠相加及输出上采样缩放；
   - `ltpf.mbt`：长时后置滤波器基音解码、码率相关增益调度、4/6/8/12 阶分数延迟零极点滤波与帧边界平滑淡入淡出；
   - `plc.mbt`：丢包/坏帧下的 PRNG 频谱符号扰动与分段衰减隐藏。
5. **公开 API、容器与示例**：单声道 `Decoder`（S16/S24/Float64 输出）、1–8 声道 `MultiChannelDecoder`、标准 `.lc3`（`0xCC1C`）容器解析与延迟补偿解码（`lc3bin.mbt`）、16-bit PCM WAV 编解码（`wav.mbt`）以及可直接运行的 `cmd/main` 演示程序。
6. **工程化要求**：
   - 公开仓库不少于 10 次有实质价值的 Git 提交（当前 18 次按子系统拆分的有效提交）；
   - GitHub Actions CI 覆盖 `moon fmt --check`、`moon check --deny-warn`、`wasm-gc`/`js`/`native` 三端全量测试及 `moon run cmd/main`；
   - 发布 `liyun6666/moon_bluetooth_lc3_codec@0.1.0`（及许可文本/测试补丁 `0.1.1`）至 `mooncakes.io`。

### 初验量化验收证据
- 与实机编译的 `google/liblc3`（`elc3`/`dlc3`）进行 11 组真实码流逐样差分对拍（涵盖 8/16/24/32/48 kHz、7.5/10 ms、高码率 LSB 模式、立体声、16→48 kHz 上采样、连续 2 帧 PLC 与恢复）：
  - 全部 11 组用例满足 **`Max Abs Diff ≤ 1 LSB`** 且 **`RMS Error ≤ 0.05 LSB`**（16-bit PCM）；
  - 全量 47 项测试（含 README 文档测试）在 `wasm-gc`、`js`、`native` 三端 **100% 通过**，零编译警告。

---

## 3. 终验里程碑：`0.2.0`（下一阶段开发计划）

### 核心扩展能力
1. **双端比特流写入器与算术范围编码器（`bits_enc.mbt`）**：实现 `BitWriter` 前向 24-bit 算术编码（进位传播、cache/carry_count 与标准终止 `ac_terminate`）与后向明文位写入对齐。
2. **时域与频域分析前端**：
   - `attdet.mbt`：瞬态攻击检测器；
   - `mdct.mbt`：补齐正向 MDCT（分析窗、预/后旋转与降采样缩放）；
   - `energy.mbt` & `bwdet.mbt`：64 频带能量估计、静音标志检测与两阶段有效带宽检测。
3. **声学整形与基音分析**：
   - `sns.mbt`：16 维比例因子计算、32×8 低/高频码本搜索、正交 DCT-16、四候选 MPVQ 脉冲搜索与枚举编码；
   - `tns.mbt`：分段归一化自相关、Levinson-Durbin 递推 LPC、低码率加权、反射系数转换量化与前向格型滤波；
   - `ltpf.mbt`：50 Hz 高通、12.8 kHz / 6.4 kHz 降采样相关性搜索、分数基音精细化与 LTPF 激活判别。
4. **频谱量化与码率控制环（`spec.mbt`）**：
   - 4-bin 块对数能量估计与二分全局增益搜索（`estimate_gain`）、比特预算精确计算（`compute_nbits`）、增益微调（`adjust_gain`）、残差/LSB 编码与噪声因子估计；
   - `Encoder` 与 `MultiChannelEncoder` 公开 API（支持 S16/S24/Float64 输入与标准 `.lc3` 容器写出）。
5. **双向互操作验证与性能基准**：
   - 双向差分测试套件：`moon_bluetooth_lc3_codec 编码 → google/liblc3 解码` 与 `google/liblc3 编码 → moon_bluetooth_lc3_codec 解码`，自动校验目标码率字节精确对齐、SNR/ODG/RMS 指标与 0 帧解码错误；
   - Native / Wasm-GC / JS 三端编解码实时率（RTF）基准测试报告与浏览器 Wasm 试听演示页面；
   - 发布 `liyun6666/moon_bluetooth_lc3_codec@0.2.0` 至 `mooncakes.io`。

### 明确非目标（0.2.0 边界）
- 不实现蓝牙主机协议栈（BLE ISO / HCI / GAP / BAP 传输层），专注纯音频编解码与 `.lc3` 容器层；
- 不依赖任何外部 C 库或系统音频驱动（`liblc3` 仅作为离线差分对照测试基线）。
