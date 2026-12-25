<div align="center">

<img src="Icon/Dive-1024.png" width="168" alt="Dive 图标">

# Dive

**说一句，它就去做。**

用说话或打字操作 Mac 的桌面助手。它看着屏幕上的窗口，自己决定下一步，自己动手，看到结果再继续，直到做完。

![版本](https://img.shields.io/badge/版本-0.21-14897f) ![macOS](https://img.shields.io/badge/macOS-26%2B-14897f) ![Apple Silicon](https://img.shields.io/badge/Apple%20Silicon-原生-14897f) ![Swift](https://img.shields.io/badge/Swift-5-14897f) ![许可](https://img.shields.io/badge/许可-MIT-14897f)

</div>

> [!IMPORTANT]
> 默认允许 Dive 查看所有应用，包括证券、支付和密码管理类应用。使用云端模型时，目标窗口的画面和文字会发送给该模型的服务商。第一次使用前，建议先在“设置 → 应用”里关掉不希望它看到的应用。任何时候连按两次 `Esc` 都能停下。

## 它做了什么

| | |
|---|---|
| **听** | 本机实时识别语音，边说边开始做；不用喊名字，听出意图就去做；声纹认人，只听主人的 |
| **看** | 读取目标窗口的画面、控件和文字，包括长网页在屏幕外的部分 |
| **做** | 点击、输入、滚动、拖动、快捷键、菜单、窗口，默认都在后台完成，不占用你的鼠标 |
| **想** | 由大模型根据当前画面决定每一步，没有为特定应用或网站写死的流程 |
| **画** | 直接在屏幕上圈点、标注、画图，浮在窗口上面，不碰任何应用 |
| **守** | 有后果的动作先问你，付款、密码和真人验证始终由你自己来 |

## 功能

### 语音和对话

- 语音识别全部在本机完成，声音不离开这台 Mac
- 可在设置里下载 Qwen3-ASR 0.6B（1.0 GB），应用名和英文名听得更准；下载源有 Hugging Face 和魔搭，自动选快的，断了接着下
- 没有下载、正在启动或出现故障时，自动改用系统自带的听写
- 录一次声纹后只响应主人；任何人喊停都会停
- 说到一半就开始执行已经明确的部分，有后果的动作等说完再做
- 分几句说的一件事会合在一起理解；前面没听懂的，后面说清楚了会一起捡起来
- 口述消息时等你说完再发，可以连着发几条，也可以接着补充
- 做事途中可以提问、补充、更正，手上的事不中断
- 中途插入的急事先做，做完自动回到原来的任务
- 热词库自动收录已安装的应用和常用词，支持手动纠正
- 记住你说过的长期习惯，可随时查看和删除

### 执行

- 事件只发给目标应用，不移动鼠标，不切走你正在用的窗口
- 知道哪些应用、窗口和标签页已经开着，包括其他桌面上的，要用的已经开着就直接过去
- 按编号或标题直接关掉标签页，关完会核对
- 每个动作之后比对画面，如实判断有没有生效，不把“已发送”当成“已完成”
- 跟踪移动中的目标，点击时按它的速度修正位置
- 识别规则网格，逐格读出内容
- 看不清的小字按屏幕原始清晰度放大再读
- 模型可以为当前场景建立、修改和删除本机反射，由本机在几十毫秒内响应；每次动手前重新检查，需要确认的事不做，换了窗口就停
- 需要计算时在隔离进程里运行代码，不能联网，也不能读取文件
- 含义明确的简单指令由本机直接执行，不请求模型

### 画图和讲解

- 圈出控件、画箭头、给文字划线或涂荧光色，窗口移动、页面滚动时跟着走
- 画示意图、插画、表格和图表；画好的可以接着改、单独擦掉一样，或全部清掉
- 图表由本机按数字的比例画；数字要在看过的页面或你说的话里出现过，查不到出处的会标明“没有核实”
- 可以一步步教你操作：圈出一步，等你自己点完再教下一步，点错了会告诉你；等待时不请求模型
- Dive 显示的字可以放大，在设置里选，或直接说

### 长任务

- 先列计划，逐步执行，随时记录查到的信息，并附上画面原文核对
- 完成后由另一轮独立验收，不合格的自己补做
- 被停止或程序退出后，可以从断开的地方继续
- 可以持续运行，直到指定的结果出现
- 连着做很多件不同的事时，记得前面查到的结果，两小时内可以直接问
- 发现自己在原地打转会换办法；长时间没有进展会停下说明原因

### 模型和花费

- 默认使用 DeepSeek-V4.1 Flash，也可以接入自己的模型：兼容 OpenAI 接口的云端服务，或本机运行的模型
- 接入只需要 URL、API Key 和模型名三项；换了服务商，旧密钥不会跟过去
- 接入时自动测试看图能力、坐标写法和响应速度
- 查看今天和最近 30 天的请求次数与费用
- 单个任务达到花费上限时停下询问，默认 2 元，可调整；自己接入的模型要先填价格才能计算

> [!NOTE]
> 开发和测试使用的都是 DeepSeek-V4.1 Flash，其他模型没有测试过。建议优先使用 DeepSeek；换用其他模型时，运行速度和质量暂时无法保障。

## 怎么用

打开 Dive，屏幕顶部会出现一条黑色浮条。

| 操作 | 方式 |
|---|---|
| 开关麦克风 | 点浮条左侧的圆形按钮，或按 `⌃⌥空格` |
| 打字 | 点键盘图标，回车发送 |
| 停止 | 说“停”、点红色方块，或一秒内按两次 `Esc` |
| 确认或取消 | 点浮条上的按钮，或说“确认”“取消” |
| 查看结果 | 显示在操作位置附近的气泡里，可一键拷贝 |

开机启动、程序坞图标、打开时是否自动开始听，都在“设置 → 通用”里。

## 安全和隐私

**会先问你**：发送、删除、提交、发布、退出应用、在终端执行命令、更改系统设置。删除和发送前，会在屏幕上圈出要动的东西，能读到名字的会写在问题里。你说了不，同一件事不会再问。

**可以改成不问**：发消息、删除、执行命令、改系统设置和公开发帖，在“设置 → 隐私”里分别打开，默认全部关闭。打开后也只在你自己说了要做时才直接做；群发、永久删除、危险命令和安全设置仍然会问；同一次任务里删过一次后，再删别的也会问。

**不会代做**：付款、转账、证券下单、输入密码和验证码、通过真人验证。

**数据去向**

| 数据 | 去向 |
|---|---|
| 目标窗口的画面和文字 | 只在执行你的指令时发送给所选模型 |
| 开着的窗口和标签页的名字 | 同上；在设置里关掉的应用不包括在内 |
| 听到的话 | 在本机识别；分不清是不是指令时，发送这一句和最近几句的文字，不带画面，一直有人说话时每 8 秒最多一次；此时若有别的应用也在录音，会附上应用名 |
| 声音 | 不离开本机；为了识别，最近一分钟的声音只留在内存里 |
| 声纹 | 只保存一组数字，不保存录音，可以删除 |
| 做过的事 | 最近两小时的指令和结果只留在内存里，执行新任务时可能随指令发送，退出后清空 |
| 习惯和词库 | 保存在本机；执行任务时，习惯和用得上的纠正会随指令发送 |
| API Key | 保存在本机钥匙串，只交给同一签名的 Dive |
| 运行记录 | 只在本机保留 7 天，不含截图、密钥和代你输入的文字 |

没有指令时，不发送任何画面，任务结束后屏幕捕捉会自动停止。露出密码框的窗口不截图。每个应用是否允许查看，由你在设置里决定，模型无法更改。

## 已知限制

- 两个人同时说话时，声音无法分开
- 窗口被完全遮住或在其他桌面空间时，部分应用会停止刷新，需要短暂把窗口露出来
- 少数应用只接受真实鼠标，需要在你同意后临时借用
- 有些应用不提供控件信息，删除和发送前可能圈不出来，但仍然会问
- 目前没有经过苹果公证

## 从源码构建

需要 Apple Silicon Mac、macOS 26 及以上版本，以及包含 macOS 26 SDK 的 Swift 编译器。仓库不含证书、API Key 和安装包。

**只验证源码**，不需要证书和模型账号：

```bash
mkdir -p build
swiftc -swift-version 5 -parse-as-library -D DEV -target arm64-apple-macosx26.0 -o build/DiveCheck Sources/*.swift
swiftc -target arm64-apple-macosx26.0 -o build/DiveKeeperCheck Keeper/Keeper.swift
build/DiveCheck --headless --selftest
```

**构建应用**，需要先准备名为 `Dive Local Signing` 的本地代码签名证书：

| 命令 | 作用 |
|---|---|
| `./build.sh` | 编译测试版到 `build/stage` |
| `./build.sh release` | 编译正式版到 `build/release` |
| `./package.sh` | 编译、自检，并生成 `dist/` 里的安装包 |
| `./package.sh install` | 同上，并替换“应用程序”中的 Dive |

## 项目结构

| 路径 | 内容 |
|---|---|
| `Sources/Agent.swift`、`Job.swift` | 执行循环、长任务和断点续做 |
| `Sources/Brain.swift`、`Models.swift` | 模型请求与接入 |
| `Sources/Voice.swift`、`Listener.swift` | 听写，管理和下载识别模型 |
| `Sources/Ear.swift`、`Aim.swift` | 判断一句话是不是指令 |
| `Sources/Voiceprint.swift`、`Enroller.swift` | 声纹录入与识别 |
| `Sources/Capture.swift`、`AX.swift`、`Tabs.swift`、`Board.swift` | 画面捕捉、控件读取、已开的标签页、网格识别 |
| `Sources/Input.swift`、`Chase.swift`、`Effects.swift` | 后台输入、目标跟踪、动作结果判断 |
| `Sources/Nerve.swift`、`Reflex.swift`、`Scratch.swift` | 本机反射和隔离运行的代码 |
| `Sources/Safety.swift`、`Wall.swift`、`Veil.swift` | 动作确认、发送关卡、敏感内容保护 |
| `Sources/Ink.swift`、`Svg.swift` | 屏幕上的画和标注、图表和表格 |
| `Sources/HUD.swift`、`Bubble.swift`、`Settings.swift` | 浮条、气泡和设置界面 |
| `Keeper/` | 独立的密钥保管程序 |
| `Listener/` | 独立的语音识别程序和 llama.cpp 运行库 |
| `Models/` | 声纹模型 |
| `Icon/` | 用代码绘制的图标 |
| `tests/` | 集成测试 |

集成测试会操作真实窗口、向模型发送窗口内容并产生费用，请在独立环境中运行。测试结果由页面状态或标准答案判定，不采信模型自己的说法。

## 致谢

语音识别模型是阿里巴巴通义千问的 [Qwen3-ASR](https://github.com/QwenLM/Qwen3-ASR)，GGUF 版本来自 [ggml-org](https://huggingface.co/ggml-org/Qwen3-ASR-0.6B-GGUF)，由 [llama.cpp](https://github.com/ggml-org/llama.cpp) 运行。来源与校验值见 [Listener/NOTICE.md](Listener/NOTICE.md)。

声纹模型来自 [pyannote Community-1](https://huggingface.co/pyannote/speaker-diarization-community-1) 和 WeSpeaker，由 [Fluid Inference](https://huggingface.co/FluidInference/speaker-diarization-coreml) 转换为 Core ML，只在本机运行。归属与转换说明见 [Models/NOTICE.md](Models/NOTICE.md)。

## 许可

原创代码和文档采用 [MIT 许可证](LICENSE)。

`Models/FBank.mlmodelc` 和 `Models/Embedding.mlmodelc` 不适用上述协议，按 [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) 提供，本项目未进一步修改。相关引用见[原模型说明](https://huggingface.co/FluidInference/speaker-diarization-coreml#citations)。

`Listener/include` 和 `Listener/lib` 是 llama.cpp 的官方文件，按 [MIT](Listener/LICENSE-llama.cpp) 提供。Qwen3-ASR 按 Apache-2.0 提供，不在仓库和安装包里，由使用者自行下载。
