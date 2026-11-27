# 挥杆破空 V1

> **专为路亚钓手打造的 Apple Watch 独立作钓与运动复盘工具**
> 原生 iOS + watchOS | SwiftData 本地优先 | 零服务器成本 | App Store 付费买断制

当前提供出钓日志、场景和统计三个手机入口。手机可管理场景、目标鱼种和常用状态，下发场景列表，编辑日志备注和有效计数，并查看每百竿上鱼数。Watch 可选场景或随手开钓，自动挥杆、手动纠错、记中鱼、长按撤销、暂停和继续、结束保存及查看最近记录。装备库和分享战报已从 V1 入口下线。

沿用本地优先架构。GPS、装备、鱼获照片、分享海报及完整 Ultra 动作按钮接入留待后续版本。自动挥杆的实钓准确率和持续运行耗电需要真机验证。

## 本地运行

1. 安装 Xcode，并在 **Xcode > Settings > Components** 中安装 iOS、watchOS 模拟器运行时。
2. 打开仓库中的 `LureSport.xcodeproj`，无需另建工程或手动分配 Target。
3. 运行 iPhone：在 Xcode 顶部选择 **LurePhone** Scheme，选择一台 iPhone 模拟器，按 **⌘R**。底部提供出钓记录、场景和统计。
4. 运行 Watch：切换到 **LureWatch** Scheme，选择一台 Apple Watch 模拟器，按 **⌘R**。选择场景或随手开钓，首次开始时显示佩戴提示。作钓中向右滑动进入控制页，可暂停、继续、纠错、撤销和结束。向左滑动回到数据页。

Watch 模拟器会保存明确标记为“模拟记录”的本地数据，可以验证计时、中鱼、结束保存和重开后查看。模拟记录不写入 Apple 健康。

Apple 的 WatchConnectivity 后台文件传输和 `transferUserInfo` 不支持模拟器，真实跨设备同步、HealthKit、动作识别、后台运行和耗电必须使用配对真机验收。模拟器会明确显示同步限制，不伪装成同步成功。参考 [Apple 文件传输说明](https://developer.apple.com/documentation/watchconnectivity/wcsession/transferfile(_:metadata:))。

使用模拟器无需配置开发者 Team。使用真机时，在两个 Target 的 **Signing & Capabilities** 中选择自己的 Team；在 Project 的 **Build Settings > User-Defined > LURE_BUNDLE_IDENTIFIER** 中，将 `com.example.luresport` 改成自己的唯一标识，Watch 的标识和伴侣 App 标识会随之更新。HealthKit 真机签名需要支持该能力的开发者账号。

默认最低系统为 iOS 18、watchOS 10，采用 watchOS 单 Target App。手机 Target 会将 Watch App 嵌入安装包。watchOS 最低支持范围需要结合实际配对设备验收。

工程使用跟随磁盘目录的 Xcode Folder（需要 Xcode 16 或更新版本）。`LurePhone`、`LureWatch` 和 `Shared` 内的新增文件会自动显示；平台专属目录仅加入对应 Target，`Tests` 仅加入测试 Target。

## 记录与同步行为

- 开始出钓即创建本地记录；抛投和手动标记会保存，作钓期间每 10 秒保存一次进度，离开界面时也会保存。
- 暂停期间有效时长停止累计，自动挥杆和计数操作暂停。继续后在原记录累计。点按记中鱼加一，长按仅撤销最近一次中鱼。
- 手机首用时建立黑坑-鲈鱼、黑坑-鳜鱼和野钓-翘嘴三个预设。预设的编辑和删除会保留，重开 App 时不会重新生成。
- 场景下发采用带目录 ID 与版本号的完整列表。Watch 保存后回确认，旧版本不会覆盖新列表。开钓时保存场景快照，后续改名或删除场景不会更改历史。
- App 中断后保留未结束记录。重开时可“保存已记录部分”，按最后保存时间结束，不把退出后的空档计入时长；当前不自动恢复 HealthKit 运动或传感器采样。
- 完成的记录先保存在手表，再排队传输。手机在文件回调返回前保留原包，写入 SwiftData 成功后才发送确认。
- 重复投递按会话 ID 去重，不重复增加事件，也不覆盖手机端已有内容。失败的接收包保留以便重试；未知版本或无法读取的包单独保留，不阻塞其他有效记录。
- 手机备注、场景归类和计数修正单独保存，统计使用有效计数，详情可查看手表原始值。记录协议读取旧版数据，旧日志仍按原有起止时间计算时长。
- 单次每百竿上鱼数为有效上鱼数除以有效挥杆数再乘以 100。跨场汇总按总竿数加权，零挥杆场次的鱼数保留在总数中，排除在该比率之外。模拟记录在日志中标注，汇总统计仅含实钓。
- 同步在应用启动、连接状态变化、后台连接唤醒、前台定时检查和手动操作时安排重试。系统控制实际投递时机，配对真机验收需覆盖双方处于后台的场景。
- 无健康数据时显示“未记录”，有真实的零热量值时保留零。尚未接入 GPS 时坐标为空，不使用 `0,0` 冒充钓点。
- 健康权限未启用时仍可在前台记录出钓；缺少体能训练后台能力时会提示自动计数可能中断。
- 数据库和同步暂存目录不参与 App 的 iCloud 备份。当前没有换机恢复功能，卸载前请注意本地数据保留范围。

自动化测试：选择 `LurePhone` Scheme 后按 **⌘U**，或使用：

```sh
xcodebuild -project LureSport.xcodeproj -scheme LurePhone \
  -destination 'platform=iOS Simulator,name=iPhone 17' \
  -derivedDataPath build/DerivedData -parallel-testing-enabled NO \
  CODE_SIGNING_ALLOWED=NO test
```

测试覆盖磁盘重开、暂停与恢复时长、计数纠错、场景快照及版本回执、首次预设与删除持久化、手机修正与原始值隔离、旧数据解码、加权统计、失败重试和接收确认。配对真机还需验证实际投递、传感器与耗电。

## 后续顺序

1. 配对 iPhone + Apple Watch 验证离线作钓、回到手机后投递、双端重启、拒绝健康权限和长时间后台运行。
2. 按真机样本优化挥杆识别，增加开发测试版采样与回放能力。
3. 后续版本再增加鱼获照片、尺寸、GPS、CSV 导出等能力。日志删除需设计同步删除标记，避免重传恢复已删记录。
4. 完善 App 图标、引导、隐私政策、支持页面、商店素材和 TestFlight 测试，再准备提交审核。

命令行构建模拟器版本：

```sh
xcodebuild -project LureSport.xcodeproj -scheme LurePhone \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath build/DerivedData CODE_SIGNING_ALLOWED=NO build

xcodebuild -project LureSport.xcodeproj -scheme LureWatch \
  -destination 'generic/platform=watchOS Simulator' \
  -derivedDataPath build/DerivedData CODE_SIGNING_ALLOWED=NO build
```

---

## 核心架构概览

本项目严格遵循 **KISS（简洁至上）** 原则与 **Local-First（本地优先）** 架构设计，全流程无需自建服务器，无任何第三方云端月租负债：

```
lure-sport/
├── LureSport.xcodeproj/            # 双端工程、共享 Scheme 和测试 Target
├── Shared/
│   ├── Models/                    # 场景、出钓、统计和旧版装备实体
│   ├── Dictionary/                # 离线装备联想词库
│   ├── Engine/                    # 抛投检测和合成波形仿真
│   ├── Persistence/
│   │   ├── LocalDataController.swift # 本地数据库和备份范围
│   │   ├── SceneRepository.swift     # 场景、鱼种和目录版本
│   │   └── SessionRepository.swift   # 保存、暂停、纠错、去重导入和确认
│   └── Sync/
│       ├── SessionSyncDTO.swift      # 完整会话与事件传输格式
│       ├── SessionTransferFiles.swift # 持久收件箱、发送文件和接收确认
│       └── WatchSessionSyncService.swift # WatchConnectivity 传输适配
├── LureWatch/
│   ├── LureWatchApp.swift
│   ├── Workouts/                  # 运动生命周期、采样和持久化检查点
│   ├── Views/                     # 开始、进行中、最近记录和中断处理
│   └── Intents/                   # 中鱼意图
├── LurePhone/
│   ├── LurePhoneApp.swift
│   └── Views/
│       ├── History/               # 日志、编辑、详情和统计
│       ├── Scenes/                # 场景及鱼种管理
│       ├── Locker/                # 旧版装备实现，V1 无入口
│       └── Summary/               # 旧版战报实现，V1 无入口
└── Tests/
    ├── SessionPersistenceTests.swift # 持久化、去重、重试和失败路径
    └── V1ProductTests.swift          # 场景、暂停、纠错、统计和协议兼容
```

---

## 核心技术点说明

### 1. 抛竿识别引擎 (CastingDetector)
*   **采样频率**：50Hz (每 20ms 一帧)，捕获手腕三轴线性加速度与角速度。
*   **四段状态机**：
    1.  `idle`：正常涉水或收线晃动，加速度平缓。
    2.  `backcast`：以合成角速度升高、线性加速度较低作为后摆候选信号，当前未判断旋转方向。
    3.  `forwardSwing`：合成线性加速度与合成角速度超过阈值，进入挥竿候选阶段。
    4.  `followThrough`：出线减速与制动，触发有效抛投计数 +1，并记录峰值 G-Force。
*   **防抖机制**：内置 1.5 秒 Debounce 窗口，限制短时间重复计数；实际误识别率与漏识别率仍需真实动作样本评估。

### 2. 水上零摩擦交互
*   **大字号极简屏**：集中显示场景、有效作钓时长、累计抛投、中鱼计数，以及带图标的心率、热量和峰值 G 力。放大字体或出现错误提示时允许滚动。
*   **盲操打标**：
    *   点按中央大按钮记录一次中鱼，长按撤销最近一次中鱼；有触感反馈。
*   **作钓操作**：从作钓数据页向右滑动进入左侧控制页，点「结束出钓」并确认保存。
*   **Apple Watch Ultra Action 物理按键**：保留中鱼 App Intent，完整的动作按钮接入尚未完成。

### 3. 数据与隐私保障
*   数据保存在用户 iPhone 与 Apple Watch 本地沙盒（SwiftData SQLite）。
*   双端在水边无手机网络环境下，通过蓝牙直连通信（`WatchConnectivity`）。
*   `CloudKit` 换机恢复为后续规划，当前未实现。接入前须区分健康数据与可云同步的数据，不能将包含心率等个人健康信息的会话模型整体同步到 iCloud。

---

## 工程配置

`LureSport.xcodeproj` 已分配双端源码，并提供共享的 `LurePhone`、`LureWatch` Scheme。Watch 配置了 HealthKit entitlement、`workout-processing` 后台模式，以及动作和健康权限说明。旧版战报的照片权限声明暂留，V1 无相册写入入口。

已有双端 App 图标；发行签名、隐私申报、商店素材和真机数据流程验收需要在上架前另外补齐。
