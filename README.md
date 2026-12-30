# ChordPlayTuner (iOS / macOS)

商业级高精度多模式 iOS 乐器调音器，融合 **GuitarTuna × Fender Tune** 的雕塑级琴头与物理振动弦体验、**Soundcorset × Tunable** 的专业半音阶表盘与实时音高时间轴、以及 **Peterson iStroboSoft** 的 ±0.1¢ 双轨数字频闪微调能力。

## 核心特性

### 1. SOTA 混合 DSP 检音引擎 (`TunerCore`)
- **iOS `.measurement` 测量级音频链路**：显式禁用系统通话 AGC、语音降噪与高通滤波，并监听中断与音频路由变更，保留低音 E 弦（82.41 Hz）及五弦贝斯 B0（30.87 Hz）的完整物理响应。
- **FFT 加速混合 MPM (NSDF) + 无偏 YIN (CMNDF)**：基于 Apple `Accelerate / vDSP` 实现 $O(N \log N)$ 零填充线性自相关，4096 点单帧耗时仅 **0.20 ms（< 1% CPU 预算）**。
- **SWIPE' 谐波/间谐波梳状评分 + 在线因果 pYIN 连续性先验**：彻底根治弱基频/完全缺失基频吉他跳八度问题，同时在 -10 dB 邻弦未制音共鸣串扰下保持 **100% 命中率**。
- **双窗相位差分瞬时频率 + Fletcher 联合 $(f_0, B)$ 非谐性回归**：消除刚性钢丝弦泛音拉伸导致的 +3~5¢ 系统偏高误差（压降至 **0.089¢ RMS**），高音区 C5–C7 误差 **< 0.001¢**。
- **逐频点自适应维纳谱减**：自动学习环境粉噪与 50/60 Hz 工频哼声，在 **0 dB SNR** 极端噪声下仍保持 **98.5% 命中与 0 跳八度**。

### 2. 商业级零滚动 SwiftUI 界面 (`TunerUI`)
- **Guitar 模式（GuitarTuna × Fender Tune）**：玫瑰木直纹雕塑琴头（3+3 / 6-in-Line / 4 弦 / 5 弦 / 7 弦 + 左手镜像）、实时 RMS 驱动的物理驻波振动弦、色盲友好方向提示（`« TIGHTEN` / `LOOSEN »`）、Auto 迟滞识弦 + Manual 点钮播放 Karplus-Strong 真实拨弦参考音、调准绿勾 + 谐波 Chime + 四级原生触觉反馈 + 全弦调准庆祝横幅。
- **Chromatic 模式（Soundcorset × Peterson × Tunable）**：远距高可读 66pt 音名与 124° 精密模拟表盘、24 段 LED 电平与底噪条、Peterson 双轨数字频闪条（±0.1¢ + 实时琴弦刚度 $B$ 显示）、8 秒渐变填充滚动音高时间轴、A4 校准（415–466 Hz）、移调乐器（C / Bb / Eb / F 等）、唱名记谱、4 种律制。
- **Pitch Fork 音叉模式**：动态声波谐振球、硬件风格 12 半音键盘与当前定弦空弦一键试听。

## 商业级精度实测基准（`-O` Release）

| 压测维度 | 实测结果 |
| :--- | :--- |
| **全音域 C1–C7（73 音）** | 0 漏检、0 跳八度，**RMS = 0.059¢**，Max = 0.347¢ |
| **高音区 C5–C7（25 音，523–2093 Hz）** | **RMS = 0.000¢**，Max = 0.000¢ |
| **刚性钢丝弦非谐性（$B = 1.8\text{–}3.8\times 10^{-4}$）** | **RMS = 0.089¢**，Max = 0.195¢ |
| **弱基频（-12/-18 dB）与完全缺失基频（$f_0=0$）** | 28/28 全通过，Max = **0.073–0.279¢** |
| **极端 0 dB SNR 粉噪 + 50 Hz 工频哼声** | **98.5% 命中（130/132），0 跳八度**，RMS = 1.71¢ |
| **邻弦共鸣串扰（-10 dB 邻弦余音）** | **100.0%（95/95 帧）** |
| **纯粉红噪声误触发率** | **0 / 69（0.0%）** |
| **单帧 DSP CPU 耗时（4096 点）** | **0.20 ms/帧（0.93% CPU）** |

## 快速开始

### 在 Xcode 中运行到 iPhone / iPad
1. 安装 Xcode 15+，双击打开 `ChordPlayTuner.xcodeproj`（或运行 `xcodegen generate` 根据 `project.yml` 重新生成）。
2. 选择 iPhone 真机并在 Signing & Capabilities 中配置签名，按 `Cmd + R` 运行。

### 命令行一键编译与全套准确率基准压测（macOS）
```bash
./scripts/run_benchmarks.sh
```
运行完成后可直接启动 macOS 桌面实时版，用 Mac 麦克风实测真实吉他：
```bash
.build-cli/ChordPlayPreview
```

## 技术文档
- [Soundcorset 与 GuitarTuna 调音调研及架构设计](docs/research_and_architecture.md)
- [经典检音论文对比与 v2 SOTA 优化 A/B 报告](docs/sota_papers_and_v2_optimization.md)
