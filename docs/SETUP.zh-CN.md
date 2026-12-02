# 从零开始设置 RemoteVoice（中文）

这份指南带你从一个刚拆封的 Siri Remote 开始，一直到「按住 Siri 键说话、文字出现在输入框里」。
全程大约 20–30 分钟。需要管理员密码的步骤会特别标出 🔐。

> English version: [SETUP.md](SETUP.md)

> **不想自己编译？** 配对好遥控器（第 1 步）后，下载
> [RemoteVoice DMG](https://github.com/ChangyanX/RemoteVoice/releases/latest)（Apple 芯片），拖到「应用程序」后打开。被系统拦截时，到「系统设置 → 隐私与安全性」
> 点「仍要打开」。RemoteVoice 询问时点「安装」：输入一次管理员密码就完成第 5–8 步，再到「系统设置 → 通用 →
> 设备管理」安装描述文件，然后直接从**第 9 步**继续。

---

## 0. 准备

| 需要 | 说明 |
|---|---|
| Mac | macOS 13 或更新（作者在 macOS 27 / Apple 芯片上开发和测试） |
| 遥控器 | **Apple Siri Remote 第三代（A2854，USB‑C 接口）**，先充好电 |
| 账号 | 一个**管理员**账号（安装驱动、描述文件、授权规则要用） |
| 语音输入法 | 推荐 [豆包输入法](https://shurufa.doubao.com/)：要支持「长按某个键说话」并且能选择麦克风 |

> 遥控器如果已经和 Apple TV 配对，和 Mac 配对后会自动从 Apple TV 上解绑。

---

## 1. 把遥控器配对到 Mac

1. 打开 **系统设置 → 蓝牙**，保持这个页面开着。
2. 把遥控器拿到 Mac 旁边，**同时按住「返回 <」和「音量 +」约 5 秒**。
3. 列表里出现 **Apple Siri Remote** 并显示「已连接」就成功了。

检查：在终端运行下面这条命令，能看到电量就说明连上了。

```bash
pmset -g accps | grep -i "siri remote"
```

---

## 2. 安装开发工具

```bash
xcode-select --install          # 命令行开发工具（已经装过会提示已安装）
```

如果还没有 Homebrew，按 [brew.sh](https://brew.sh) 的说明安装，然后：

```bash
brew install opus git           # opus：解码遥控器的语音
```

---

## 3. 下载源码

源码放在哪里都可以（编译出来的 App 会装到 `~/Applications`）。

```bash
git clone https://github.com/ChangyanX/RemoteVoice.git
cd RemoteVoice
scripts/fetch-vendor.sh         # 下载 BlackHole v0.7.1 等第三方源码到 vendor/
```

---

## 4.（推荐）建一个本机签名证书

这样以后每次重新编译 App，系统都认为是同一个 App，**不用重新授权**「辅助功能」和「输入监控」。

1. 打开 **钥匙串访问** → 菜单 **钥匙串访问 → 证书助理 → 创建证书…**
2. 名称填 **`RemoteVoice Local Signing`**（必须一字不差）
3. 身份类型：**自签名根证书**；证书类型：**代码签名**
4. 点「创建」

跳过这一步也能用，只是每次编译后要重新授权。

---

## 5. 安装虚拟麦克风「RemoteVoice Mic」 🔐

```bash
app/scripts/build-driver.sh
sudo zsh app/scripts/install-driver.sh
```

安装时系统声音会中断约 1 秒（重启音频服务）。

检查：打开 **音频 MIDI 设置**（在「应用程序 → 实用工具」里），能看到 **RemoteVoice Mic**。

---

## 6. 安装蓝牙调试描述文件 🔐

遥控器的声音只能通过系统的蓝牙底层日志拿到，这个描述文件就是打开它的开关（**不会过期**）。

```bash
open profile/RemoteVoice-Bluetooth-HCI.mobileconfig
```

然后打开 **系统设置 → 通用 → 设备管理**（旧版系统叫「描述文件」），选中 **RemoteVoice Bluetooth HCI** → **安装**。
它没有签名，系统会提示「未签名」，确认后输入密码。

> 如果之前装过苹果官方的「Bluetooth Logging for macOS」，可以删掉它，二者装一个即可。

---

## 7. 设置蓝牙抓包授权 🔐

二选一：

```bash
sudo zsh app/scripts/auth-once-per-login.sh     # 推荐：每次登录只输一次密码
```

```bash
sudo zsh app/scripts/auth-require-password.sh   # 更严格：每次启动 RemoteVoice 都输密码
```

区别见 README 的「Privacy & security」。

---

## 8. 编译并启动 RemoteVoice

```bash
app/scripts/build-app.sh                         # 安装到 ~/Applications/RemoteVoice.app
open ~/Applications/RemoteVoice.app
```

它会出现在 **Dock** 和**菜单栏**（遥控器图标）。

---

## 9. 授予权限

第一次启动时系统会询问，请在 **系统设置 → 隐私与安全性** 里打开：

- **辅助功能** → RemoteVoice（模拟按键、鼠标）
- **输入监控** → RemoteVoice（读取遥控器按键）

然后**退出并重新打开** RemoteVoice。

第一次连接遥控器麦克风时会弹出**输入密码**的窗口（第 7 步选了「每次登录一次」的话，之后这次登录期间不再问）。

---

## 10. 设置语音输入法（以豆包输入法为例）

1. 安装豆包输入法，并在 **系统设置 → 键盘 → 输入法** 里添加它。
2. 打开豆包输入法设置：
   - **语音快捷键**：选 **长按 Fn**
   - **麦克风**：选 **RemoteVoice Mic**

> 目前「按住说话」固定模拟按住 Fn。其他语音输入法只要能设成「长按 Fn 说话」并选择麦克风，也能用。

---

## 11. 检查一切是否就绪

点菜单栏的遥控器图标，应该看到：

| 项目 | 应该显示 |
|---|---|
| 遥控器 | 已连接 ✅ |
| 遥控器麦克风 | 就绪 ✅ |
| 蓝牙调试描述文件 | RemoteVoice 描述文件 · 长期有效 ✅ |
| 虚拟麦克风 | RemoteVoice Mic ✅ |
| 辅助功能 / 输入监控 | 已授权 ✅ |

然后试一试：

1. 打开「备忘录」，输入法切到豆包。
2. **按住 Siri 键（右侧边上的键），对着遥控器说话，松开** —— 文字出现。
3. 方向键、确定键、返回键、音量键；滑动触控板移动光标，**按下触控板 = 鼠标点击**。
4. **电源键** 循环切换触控板模式：光标 → 滚动 → 滑动手势。
5. **长按 TV 键** 打开 RemoteVoice 设置。

---

## 12. 按你的习惯定制

打开设置（Dock 图标、菜单栏「设置…」或 ⌘,）：

- **按键映射**：点任意按键卡片的「单击 / 双击 / 长按」，在下方选动作；「按住时」可设连发。
- **App 方案**：「为 App 创建键位方案…」，切到那个 App 时自动生效（已内置 Claude Code 终端、Claude、ChatGPT、VS Code 等示例）。
- **组合动作**：多个动作依次执行，比如「全选 → 复制」。
- **触控板**：速度、加速度、自然滚动、滑动手势动作。
- **导出 / 导入**：「状态与权限」页或菜单栏，换电脑时一键搬走全部设置。
- **开机自动启动**、**在 Dock 中显示**、**语言（中文 / English）**。

---

## 常见问题

| 现象 | 处理 |
|---|---|
| 遥控器麦克风显示「需要安装苹果蓝牙调试描述文件」 | 第 6 步没装好，回到设备管理检查 |
| 显示「授权服务无法校验 App」 | App 不能放在「文稿 / 桌面 / 下载」里；用 `build-app.sh` 装到 `~/Applications` |
| 显示「蓝牙抓包授权被拒绝」 | 重新执行第 7 步 |
| 按音量键时系统音量也变了 | 菜单 →「暂停按键映射」再打开一次；或重新连接遥控器 |
| 虚拟麦克风「无响应」 | `sudo launchctl kickstart -k system/com.apple.audio.coreaudiod` |
| 按键完全没反应 | 检查第 9 步的两个权限；重新编译后如果没做第 4 步，要重新授权 |
| 遥控器显示未连接 | 按一下任意键唤醒；还不行就重新做第 1 步 |

日志在 `~/Library/Logs/RemoteVoice/runtime.log`（菜单 →「打开日志」），只有按键和状态，没有声音。
