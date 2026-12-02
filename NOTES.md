# Siri Remote (A2854) → Mac 遥控 + 语音输入：探测记录

环境：macOS (Darwin 27.2), Apple silicon, Swift 6.3 (CLT, 无 Xcode), libopus (Homebrew), 豆包输入法 1.1.1

## 设备
- VID 0x004C / PID 0x0315，BLE。系统拆成 7 个 HID 接口：
  `0C:0001`(按键) `0C:0004`(麦克风/语音接口, HID 层无音频) `0D:0001`(数字化仪, 静默)
  `FF00:000B`(厂商) `20:00E0` `20:0042`(传感器页) `0C:0109`
- `IOHIDManagerOpen` 成功（终端已有输入监控权限）

## 按键（全部来自 if[0C:0001]，报告 ID 251 = 0xFB，3 字节位图）
| 键 | page/usage | 字节1 | 字节2 |
|---|---|---|---|
| 上/下/左/右 | 0C/42,43,44,45 | 00 | 02 / 08 / 10 / 04 |
| 中心 | 0C/80 | 08 | 00 |
| 返回 < | 01/86 | 40 | 00 |
| TV | 0C/60 | 01 | 00 |
| 播放暂停 | 0C/CD | 00 | 01 |
| 音量+ / − | 0C/E9, EA | 02 / 04 | 00 |
| 静音 | 0C/E2 | 80 | 00 |
| Siri 侧键 | 0C/04 | 20 | 00 | 按下/松开事件干净，可做按住说话
| 电源 | 0C/30 | 10 | 00 |

## 触控板
- 私有框架 MultitouchSupport：`MTDeviceCreateList` → family **145**，6×12，deviceID 与 HID LocationID 0xeb72333b 一致
- 约 67 Hz；normalized x/y ∈ [0,1]（y 向上）；含速度 vx/vy、size
- state：2 刚触碰 → 3/4 接触中 → 5/6 抬起；按压时 size 升高（同时有 HID 中心键 0x80）
- 注意：普通 HID 的数字化仪接口读不到数据

## 语音
- 按 Siri 键时 HID 层无音频 → 需走 HCI 抓包方案（参考 SayAll 的 GPL 模块：
  AppleRemoteHCIService / AppleRemoteAudioCapture / AppleRemoteAudioCore，Opus 16 kHz 单声道，0xB8 TOC）
- 豆包输入法：支持全局语音快捷键（Fn / 右 Option，长按 / 双击），配置不在 defaults 中，需在其设置界面确认

## 按住说话（已验证，Mac 自带麦克风）
- 豆包输入法语音快捷键：**长按 Fn**
- `probe/SiriFn.swift`：Siri 键 0C/04 按下 → 发 flagsChanged keycode 63 + maskSecondaryFn（cghidEventTap），松开 → 清 flags
- 需要辅助功能权限（测试期给 Claude.app）；60 s 看门狗、断连/退出时强制松开
- 实测 3 次（2.2–6 s）均能出字

## 遥控器麦克风（HCI 抓包）验证 — 2026-12-01，macOS 27（Darwin 27.2）
- `com.apple.bluetooth.BTPacketLogger` XPC 服务仍在；探测程序 `probe/hci/`（解析器复制自 SayAll，GPL-3）
- 坑 1：二进制放在 ~/Documents 下，authd 无法建立 code ref → `AuthorizationCreate` 返回 -60008。放到 /Users/Shared 解决
- 坑 2：`AuthorizationCopyRights` 在后台队列调用会挂住；改到主线程
- 授权规则 `com.apple.PacketLogger.HCI`（admin、不共享、timeout 0）登记后，bluetoothd 日志 “PacketLogger authenticated” ✅
- **阻塞**：bluetoothd 随即报 “Bluetooth Profile Required”。写 `/Library/Preferences/com.apple.MobileBluetooth.debug` 的 HCITraces
  （直接写文件 / defaults write / 新域 `com.apple.MobileBluetooth.debugSettings`）+ `killall -30 bluetoothd` 后，
  日志仍是 `liveHCI:disabled->disabled`。bluetoothd 字符串里有 “debug profile present”，推测 macOS 27 只认已安装的蓝牙调试描述文件
- 脚本：/Users/Shared/siri-remote-probe/hci-enable*.sh、hci-disable.sh（还原）
- **突破**：安装苹果官方 “Bluetooth Logging for macOS” 描述文件（developer.apple.com Profiles and Logs，3 天过期，
  payload 含 com.apple.MobileBluetooth.debug / HCITraces.StackDebugEnabled）后 bluetoothd 显示 `liveHCI:enabled`
- **抓到语音** ✅：授权后约 12.6 s 开始收到数据流；按住 Siri 说话 → 413 个 Opus 包（16 kHz 单声道），解码 0 错误，
  得到 8.26 s 音频（probe/hci/voice-sample.wav）。`HID:disabled` 不影响语音包
- 现象：授权回复报 “Connection interrupted”，但数据流在同一连接上照常到达，可忽略
- 待办：描述文件 3 天过期需重装；正式方案需评估每次授权是否都弹密码

## 端到端：遥控器麦克风 → 豆包出字 ✅（2026-12-01）
- `probe/remotemic/`：启动即连 BTPacketLogger 并授权（约 19 s 后流就绪），常驻连接
- 按住 Siri：Fn↓ + 解码 PCM（含 240 ms 预录）经 AVAudioEngine 写入回环虚拟麦（暂借 SayAll 的 `MiRemoteV2ch_UID`）
- 松开：0.35 s 尾音后 Fn↑；豆包麦克风设为 “SayAll” 设备
- 实测 3.3 s 和 16.0 s 两句均出字（测试时退出了 SayAll App）

## App 第 1 步：菜单栏框架 ✅（2026-12-01）
- `app/`（Swift Package，GPL-3），`scripts/build-app.sh` → `~/Applications/RemoteVoice.app`（ad-hoc 签名，Bundle ID local.remotevoice.app）
- 启动 → 麦克风流约 5 s 就绪；按住 Siri 说话可出字；菜单显示遥控器/麦克风流/描述文件剩余时间/虚拟麦/权限
- 日志：~/Library/Logs/RemoteVoice/runtime.log
- 已知：ad-hoc 签名每次重编译需重新授权辅助功能/输入监控 → 待定自签名证书

## 签名
- 自签名代码签名证书 “RemoteVoice Local Signing”（登录钥匙串，10 年，未设信任）；build-app.sh 默认用它签名
- 指定要求 = identifier + 证书叶哈希 → 重编译后辅助功能/输入监控授权保留（已验证）

## App 第 3 步：按键映射引擎 ✅（2026-12-01）
- Config.swift（JSON 模型 + 默认方案 + 热重载）、GestureEngine.swift（单击/双击/长按/连发/按住说话）、
  ActionRunner.swift（快捷键、媒体键、打开 App、shell、输入文字、宏；按键屏蔽）
- 配置：~/Library/Application Support/RemoteVoice/config.json
- 屏蔽系统默认处理：`hidutil --set` 在 macOS 27 上随进程退出失效 → 改为 App 内长期持有的
  IOHIDEventSystemClient + IOHIDServiceClientSetProperty("UserKeyMapping", → 0x700000000)；
  `hidutil --get` 看不到但实测有效（音量一次一格、播放暂停正常）
- 退出 App / 暂停映射时还原

## App 第 2 步：自己的虚拟麦克风 ✅（2026-12-01）
- “RemoteVoice Mic”（UID RemoteVoiceMic_UID，bundle local.remotevoice.mic）：BlackHole v0.7.1（e2b22aa）fork，
  clang 直接编译（arm64 + x86_64，无需 Xcode），传输类型改报 USB，不可作系统提示音设备
- `app/scripts/build-driver.sh` → `app/build/RemoteVoiceMic.driver`；`sudo zsh app/scripts/install-driver.sh [uninstall]`
  （安装到 /Library/Audio/Plug-Ins/HAL，重启 coreaudiod）
- App 优先用 RemoteVoice Mic，缺失时回退 SayAll 的 MiRemoteV2ch_UID；豆包麦克风选 “RemoteVoice Mic” 实测出字
- 已不依赖 SayAll

## App 第 4 步：触控板 ✅（2026-12-01）
- TouchInput.swift：dlopen MultitouchSupport，取 family 145；遥控器重连 1.5 s 后重新 attach
- TouchController.swift：光标（加速度、跨屏夹紧、按下触控板 = 左键/拖拽）、滚动（像素滚动、自然方向）、
  滑动手势（<0.6 s、位移 >0.22 → swipe 动作）；电源键 = 切换模式（touchMode next），HUD 提示
- 配置 `touch` 段 + 每个 App 可选 `touchMode`；旧配置备份为 config.backup-0.1.json
- 注意：替换 config.json 时要先退出 App，否则运行中的旧版本会把旧默认写回去

## App 第 5 步：设置界面（进行中，2026-12-01）
- 侧边栏：按键映射 / 组合动作 / 触控板 / 状态与权限；菜单「设置…」⌘, 或再次打开 App
- 按键映射页：遥控器图 + 左右按键卡片 + 连线；点「单击/双击/长按/按住时」→ 下方编辑区（分类、预设网格、速度）
- 遥控器图片：app/Resources/siri-remote.png（用户提供的 Apple 产品图裁切，**仅本地使用，不要提交到公开仓库**），缺失时回退自绘
- 配置 v2：新增 `macros`（命名组合动作）、动作 openURL / runMacro；默认 App 方案增加
  Claude Code（Terminal）、Claude、ChatGPT（本机 bundle id 为 com.openai.codex）、VS Code；旧配置自动合并并备份为 config.backup-v1.json
- 开发辅助：`open RemoteVoice.app --args --settings`；`--snapshot <png>`（深色模式下渲染不全）

## 中英双语（2026-12-01）
- Localization.swift：`L("中文原文")`，中文即 key；插值自动变 `%@` 模板（LocalizedText: ExpressibleByStringInterpolation）
- English.table 约 280 条；语言：跟随系统 / 中文 / English（UserDefaults "language"），菜单「语言 / Language」与设置「状态与权限」页可切换，即时生效
- 新增界面文字：照旧直接写 `L("中文")`，再往 English.table 补一条；用户数据（方案名、宏名）不翻译

## 自制蓝牙调试描述文件（长期有效）✅（2026-12-02）
- `profile/RemoteVoice-Bluetooth-HCI.mobileconfig`：只含 `com.apple.MobileBluetooth.debug` → HCITraces.StackDebugEnabled，无过期、无签名
- 实测：删掉苹果官方描述文件后安装它 → bluetoothd `liveHCI:enabled`，按住说话 132 帧（2.6 s）出字
- App 据 `/Library/Managed Preferences/com.apple.system.logging.plist` 是否存在区分苹果版（3 天）与自制版（长期）；菜单「安装蓝牙调试描述文件…」打开内置的自制描述文件

## 蓝牙抓包授权（2026-12-02）
- 规则 `com.apple.PacketLogger.HCI` 现为「每次登录输一次密码」：`sudo zsh app/scripts/auth-once-per-login.sh`
  （admin、authenticate-user、shared、timeout 最大）；还原严格版：`auth-require-password.sh`
- 完全免密不可行：`is-admin` 或 authenticate-user=false 的规则，bluetoothd 用外部授权表单复核时报
  "Error authenticating"——它要求凭证里有真实的密码验证
- App 修复：授权被拒后最多重试 3 次（此前会无限重发，几秒内 11 万次）

## 探测程序
- `probe/HIDProbe.swift` → `swiftc -O HIDProbe.swift -o hidprobe && ./hidprobe 60`
- `probe/touchprobe.c` → 见文件头编译命令
