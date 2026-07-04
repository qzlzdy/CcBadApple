# 1. CcBadApple — CC:Tweaked显示器阵列集群驱动

基于 CC:Tweaked 的 32×24 显示器阵列，播放 BadApple 黑白视频，同时通过 speaker 同步输出音频。

# 2. 集群架构

```
┌─────────────────────────────────────────────────────────┐
│                    主控机 (Master)                       │
│  ┌──────────────────────────────────────────────────┐   │
│  │ loadBinary() → 音频 PCM / 视频帧 二进制数据        │   │
│  │  ↓                                                │   │
│  │ speaker.playAudio()  ←── 音频同步驱动              │   │
│  │  ↓                                                │   │
│  │ modem.transmit()  ←── 广播全帧 (320×160)          │   │
│  └──────────────────────────────────────────────────┘   │
│  外设: speaker ×1, modem ×1                             │
└──────────────────────┬──────────────────────────────────┘
                       │  Wired Modem Network
                       │  (Networking Cable)
       ┌───────┬───────┼───────┬───────┐
       ▼       ▼       ▼       ▼       ▼
   ┌──────┐┌──────┐┌──────┐┌──────┐┌──────┐
   │ C0,0 ││ C0,1 ││ C0,2 ││  ... ││ C3,3 │  ×16
   │monitor││monitor││monitor││monitor││monitor│
   │82×40 ││82×40 ││82×40 ││82×40 ││82×40 │
   └──────┘└──────┘└──────┘└──────┘└──────┘
   └────────────────────────────────────────┘
             4×4 = 328×240 像素阵列
```

## 2.1. 节点分工

| 节点 | 数量 | 外设 | 职责 |
|------|------|------|------|
| 主控机 | 1 | speaker, modem | 下载/缓存资源，播放音频，广播视频帧 |
| 显示机 | 16 | monitor, modem | 接收全帧，提取对应 tile，渲染到 monitor |

## 2.2. 画面布局

```
  328×160 显示阵列
┌──────────────────────────────┐
│████│    320×160 图像    │████│  ← 左右各 4px 黑边居中
│████│                    │████│
│████│                    │████│
│ 4px │      ...          │ 4px │
└──────────────────────────────┘
  col0   col1  col2  col3     (每列 82×40)
```

# 3. 连接方式

## 3.1. 物理连接

```
[主控机]──[Networking Cable]──[显示机 0,0]──[显示机 0,1]── ... ──[显示机 3,5]
    │               │               │                    │
 [speaker]     [monitor]       [monitor]            [monitor]
```

- 所有计算机通过 **Networking Cable** 串联，形成 wired modem 网络
- 主控机额外连接 **Speaker** 外设
- 每台显示机连接 **Monitor**（获得 82×40 字符分辨率，需 8×6 个 monitor 方块）

## 3.2. 网络通信

- 主控机用 `modem.transmit()` 在 channel 广播全帧数据
- 16 台显示机监听同一 channel，各自按 `col/row` 提取对应区域
- 每条消息携带完整 320×160 帧（6400 bytes），远低于 modem 单包 64KB 上限

# 4. 实现原理

## 4.1. 音视频同步

```
音频采样率 48kHz，视频帧率 10fps
→ 每帧对应 48000/10 = 4800 个 PCM 采样点

主循环:
  1. 取 19200 采样点 → speaker.playAudio()
  2. 每 4800 采样点 → 广播一帧视频
  3. 音频播放完毕 → 等待 speaker_audio_empty 排空缓冲区
```

- 音频驱动同步：以 PCM 采样计数为时间基准，音视频天然同步不漂移
- speaker 缓冲区最大 131072 采样点（~2.7s），每次推送 19200 采样点（~0.4s），避免饥饿

## 4.2. 帧编码格式

```
320×160 黑白图像 → 51200 bits → 6400 bytes/帧
每个 byte 编码 8 个像素，MSB first
  bit 7  6  5  4  3  2  1  0
  [p0][p1][p2][p3][p4][p5][p6][p7]
  1 = 白色, 0 = 黑色
```

## 4.3. 渲染方式

显示机使用 `monitor.blit()` 逐行渲染，通过 background color 控制像素：
- 白色像素 → background = `0` (white)
- 黑色像素 → background = `f` (black)
- 前景字符统一为空格

# 5. 配置方法

## 5.1. 文件说明

```
├── master.lua           # 主控机程序
├── display.lua          # 显示机程序（16台部署同一份）
├── mp3_to_pcm.py        # 音频转换: MP3 → 8-bit PCM (48kHz, mono)
├── video_to_frames.py   # 视频转换: 视频 → 二进制帧序列
```

## 5.2. 主控机 `/master.cfg`

首次运行自动生成，修改后重启生效：

```ini
# 音频文件路径（磁盘驱动器）
audio=/BadApple.pcm
# 视频帧文件路径
video=/BadApple.frames
# 播放帧率
fps=10
# 广播频道
channel=10086
```

## 5.3. 显示机 `/display.cfg`

首次运行交互式输入行列号，自动保存：

```ini
col=0          # 列号 0~3
row=0          # 行号 0~3
channel=10086  # 与主控机一致
```

## 5.4. 启动顺序

1. 先启动所有显示机 → `display` 等待帧
2. 最后启动主控机 → `master` 开始播放

# 6. 资源准备

## 6.1. 音频转换

```bash
pacman -S python-pydub
python mp3_to_pcm.py BadApple.mp3 -o BadApple.pcm
```

## 6.2. 视频帧转换

```bash
# 需安装 ffmpeg 和 Pillow
pacman -S ffmpeg python-pillow
python video_to_frames.py BadApple.mp4 -o BadApple.frames --fps 10
```

## 6.3. 导入存档

将生成的 `BadApple.pcm`（约 15MB）和 `BadApple.frames`（约 43MB）放入 CC:Tweaked 的存档文件中，配置文件路径设为 `/BadApple.pcm` 和 `/BadApple.frames`。
