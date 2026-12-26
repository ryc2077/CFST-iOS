# CFNew 优选 · macOS（Apple Silicon arm64 · 菜单栏 · 液态玻璃）

原生 SwiftUI 的 **Cloudflare IP 优选 + sing-box 1.14.11 官方内核** macOS 客户端（Apple Silicon **arm64 原生**，**macOS 13.0+ → macOS 26+ 液态玻璃**），
与 Android **CFNew 优选 v1.0.13 / v1.0.14**、iOS **CFNewiOS** 功能对齐。

- Bundle ID：`com.cfst.cfnew.macos`（v1.0.1 / build 2）
- 构建产物：`CFNew.app`（显示名「CFNew 优选」）
- 最低系统：**macOS 13.0**（Ventura）；Apple Silicon（arm64）原生二进制
- 内核：**官方 sing-box v1.14.11 `darwin-arm64` 可执行文件**（CI 构建时从官方 release 下载到 `bin/sing-box`，再打进 `CFNew.app/Contents/Resources/bin/sing-box`，**不入库**）
- 签名：CI 产出 **ad-hoc 签名**的 `CFNew-macOS-arm64.dmg` + `.zip` + `.sha256`（**不需要 $99 开发者账号**）

## 为什么 macOS 不需要付费开发者账号 / 网络扩展？

macOS 上我们把官方 `sing-box` 二进制作为子进程运行，完全绕开了 iOS 的 `NEPacketTunnelProvider`（App Group / 付费证书 / ldid 签名都不需要）：

1. **系统代理模式（默认，零密码推荐）**
   - `sing-box run -c main-config.json`：只监听本机 `127.0.0.1:20808` 的 **mixed 入站**（HTTP CONNECT + SOCKS5）。
   - 用 `/usr/sbin/networksetup` 把当前活跃网络服务（Wi-Fi / USB 网卡 …）的 HTTP / HTTPS / SOCKS 代理指向 `127.0.0.1:20808`，并设置本地 / 局域网绕过列表。
   - 改动前把原代理设置备份到 `~/Library/Application Support/CFNew/system-proxy-backup.json`；**断开 / 退出 App / 切网都会自动恢复或重新应用**。
   - 零 root 提示、零 entitlements、零网络扩展。
   - 上次异常退出（崩溃 / 强杀）遗留的代理设置，下次启动会自动恢复。
2. **TUN 模式（可选，设置页切换）**
   - `sing-box run -c tun-config.json` 通过 `osascript ... with administrator privileges` 启动（macOS 会弹一次 Touch ID / 管理员密码）。
   - `auto_route: true` 接管全部流量，支持 gVisor / mixed / system 栈与 FakeIP。
   - 停止 / 切换 IP / 修改分流设置都会重启 TUN 进程（会再次要求授权）；请通过菜单栏「退出」或「断开连接」正常关闭 TUN。
3. **测速服务：☁️ Cloudflare 默认（第一项 & 默认） / Stage-2 真·实测（6 个具体服务）**
   - **☁️ Cloudflare 默认**：只测 Cloudflare 边缘直连延迟与下载速度（Stage-1 CF 直连，跳过 Stage-2），最快、不启动临时代理二次探测；v1.0.1 升级后一次性迁移默认选中它。
   - 选 Google / YouTube / X / GitHub / Telegram / ChatGPT 任一具体服务时，自动开启 Stage-2：
     快筛前 8 个候选后，起一个**临时 headless sing-box 探测进程**（`127.0.0.1:21000+` 各候选一个 mixed 入站 → 候选 CF IP 出站），
     通过本地 HTTP 代理测目标服务延迟（1 预热 + 1 计时）与 10MB Range 下载速度。
   - 与主代理进程互不干扰；TUN 模式下探测进程通过 `auto_detect_interface` 绑定物理网卡，避免被主 TUN 接管。
   - 目标服务 6 选 1：**Google / YouTube / X / GitHub / Telegram / ChatGPT**。
   - 诚实回退：整批候选都未通过实测时明确提示「真·X 实测均未通过，已回退到 CF 直连结果」。
4. **测速全部直连物理网络**
   - TCP Ping / Colo 探测 / 下载测速的 `NWConnection` 通过 `requiredInterface` 绑定物理网卡（`en0` 等），
     TUN 模式开启时也不会被 TUN 接管（否则测到的是"经代理绕一圈"的延迟）。
5. **自动网络环境检测**
   - `NWPathMonitor` 识别 WiFi / 以太网 / 其他 / 无网络 + 物理接口名；
   - 切网后 2.5s 去抖自动优选（可在设置关闭）；系统代理模式切网会把代理同步应用到新的网络服务；
   - 定时优选间隔可配（默认 30 分钟）；**「连接保持」只暂停定时优选**，切网 / 太慢了·重测 / 手动切换不受影响。

## 界面

- **菜单栏 `MenuBarExtra`**（macOS 13+）
  - 状态图标 + 实时短徽标（已连接时如 `HK 51ms` / `US 196ms`）
  - 快捷菜单：当前 IP / 国家·Colo·延迟·下载 / 一键连接·断开 / 太慢了·重测 / 连接保持（toggle）/ 测速服务切换（Google … ChatGPT）/ 打开主窗口 / 退出
- **主窗口**（Aurora Glass / macOS 26 原生 **Liquid Glass**，macOS 13–25 自动降级为毛玻璃 + 流动极光）
  - 左侧玻璃侧边栏：**仪表盘 | 历史与收藏 | 设置**，底部迷你状态卡
  - **仪表盘**：`• IPv4 / IPv6 / 双栈` 胶囊、`🔍 Google ⌄` 测速服务胶囊、`🌐 不限国家 ⌄` 国家筛选胶囊、⭐ 收藏、综合分仪表、真实测速波形、`一键连接`、`太慢了 · 重测`、`连接保持`、自动折叠的订阅栏、候选池网格（270° 环形分数仪表）
  - **历史与收藏**：切换记录（原因角标 / 实测角标 / 分数 / 新旧 IP / 延迟·速度·丢包 / ⭐ 收藏 / 删除）+ 收藏夹（一键使用）
  - **设置**：运行模式（系统代理 / TUN）、端口模式（443 TLS / 80 非 TLS / 自定义）、TUN 栈、远端 DNS、FakeIP、4 种分流预设 + 自定义直连/代理规则、优选参数、自动优选、内核与排查（脱敏配置查看/复制、**底部红色「恢复默认设置」+ 确认弹窗**）

## 目录结构

```
project.yml                         XcodeGen 工程（1 个 target：CFNewMac → CFNew.app）
README.md
CFNewMac/                           App target
  CFNewMacApp.swift                 @main：WindowGroup + MenuBarExtra + AppDelegate（退出清理）
  AppStore.swift                    状态与业务：优选调度 / 连接 / 切 IP / 收藏 / 历史 / 设置
  SingBoxProcess.swift              内置 sing-box 子进程管理（写配置 / 等端口就绪 / SIGTERM→SIGKILL）
  SystemProxyManager.swift          networksetup 系统代理（备份 / 应用 / 恢复 / 遗留清理）
  TunController.swift               osascript 管理员权限启动 / 停止 TUN 进程
  ProbeProcessServer.swift          Stage-2 临时 headless sing-box 探测进程
  SubscriptionParser.swift          订阅解析（Base64 / sing-box JSON / Clash YAML(Yams) / 单条 URI）
  Info.plist · CFNewMac.entitlements
  UI/
    ContentView.swift               主窗口（侧边栏 + 仪表盘）
    MenuBarContent.swift            菜单栏状态徽标 + 快捷菜单
    HistoryView.swift               历史与收藏页
    SettingsView.swift              设置页
    Components.swift                胶囊 / 指标列 / 候选环 / 波形 / Toast / 设置行…
    AuroraBackdrop.swift            流动极光背景（随连接状态换色）
    LiquidGlassSupport.swift        macOS 26 原生 Liquid Glass + macOS 13–25 毛玻璃降级
    Theme.swift                     配色 / 分数档位
Shared/                            与 iOS 版同源的跨平台 Swift 代码（clean / 纯 Foundation + Network）
  Models.swift                      IPMode / PortMode / RemoteDnsMode / RoutingPreset / TunStack / **RunMode**
  CfNewNode.swift · SpeedTestResult.swift · ProbeTarget.swift · FavoriteIpRecord.swift
  ColoCountryMapper.swift (241 条) · IpRangeParser.swift · DefaultIpRanges.swift
  RoutingRules.swift (121 CN 域名 + 29 常用) · RoutingPresetDomains.swift · PortPolicy.swift
  IpRanker.swift (综合分 60/30/10 + 硬性分层)
  SingBoxConfigBuilder.swift        TUN 配置 + **系统代理 mixed 配置** + 独立探测配置 + 脱敏摘要
  Core/                            AppModels · SettingsStore · Optimizer · NetworkMonitor · DirectConnection
  Probe/                           Stage2Types · ProbeEngine
  SpeedTest/                       TcpPingTest · CloudflareTrace · DownloadTest · SpeedTestEngine（NWConnection 非阻塞）
  Resources/china_ip_list.txt      7456 条中国大陆 IPv4 段
```

## 构建（GitHub Actions）

workflow 文件：`cfnew-macos-build-workflow.yml`（由主代理上传到仓库 `cfnew-macos` 分支的 `.github/workflows/cfnew-macos-build.yml`）：

1. `runs-on: macos-26-intel`（Xcode 26 / macOS 26 SDK，交叉编出 arm64；排队最快）；也可用 `macos-15`（arm64，走毛玻璃降级）
2. 下载官方 `sing-box-1.14.11-darwin-arm64.tar.gz` 并校验 SHA-256（`d0a70b99…f01a`）→ 放到 `bin/sing-box`
3. XcodeGen 2.49.1 生成 `CFNewMac.xcodeproj`
4. `xcodebuild -project CFNewMac.xcodeproj -scheme CFNewMac -configuration Release -sdk macosx -destination 'generic/platform=macOS' ARCHS=arm64 ONLY_ACTIVE_ARCH=NO CODE_SIGNING_ALLOWED=NO`
5. 校验 `CFNew.app` 布局（`Contents/Resources/bin/sing-box` 可执行、`china_ip_list.txt`、arm64 Mach-O、Info.plist）
6. `codesign --force --deep --sign - CFNew.app`（ad-hoc 签名）
7. 打包 **`CFNew-macOS-arm64.dmg`**（含 `/Applications` 快捷方式，拖拽安装）+ **`CFNew-macOS-arm64.zip`** + **`CFNew-macOS-arm64.sha256`**，上传 Artifact

本地构建（需要 macOS + Xcode 16/26 + XcodeGen）：

```bash
# 1) 把官方 sing-box 二进制放到 bin/sing-box
mkdir -p bin
curl -fsSL -o /tmp/sb.tar.gz https://github.com/SagerNet/sing-box/releases/download/v1.14.11/sing-box-1.14.11-darwin-arm64.tar.gz
tar -xzf /tmp/sb.tar.gz -C /tmp && cp /tmp/sing-box-1.14.11-darwin-arm64/sing-box bin/sing-box && chmod +x bin/sing-box

# 2) 生成工程并构建
xcodegen generate
xcodebuild -project CFNewMac.xcodeproj -scheme CFNewMac -configuration Release -sdk macosx \
  -destination 'generic/platform=macOS' ARCHS=arm64 ONLY_ACTIVE_ARCH=NO \
  CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO build
codesign --force --deep --sign - <DerivedData>/Build/Products/Release/CFNew.app
```

## 安装（Gatekeeper）

CI 产物是 **ad-hoc 签名、未公证**的 App，首次打开 macOS 会拦截（「无法验证开发者」/「已损坏」）：

- **方式 A（推荐，右键打开）**：把 `CFNew.app` 拖进 `/Applications`，在 Finder 里 **右键 → 打开** → 再点「打开」；
  如果仍提示已损坏，执行下面的 `xattr` 命令。
- **方式 B（终端去隔离属性）**：

```bash
xattr -cr /Applications/CFNew.app
open /Applications/CFNew.app
```

- 首次「一键连接」：默认 **系统代理模式**不会弹任何密码；在设置里切到 **TUN 模式**后，连接 / 断开时会弹一次 Touch ID 或管理员密码（`osascript`）。
- 若你家 / 公司网络使用自己的代理或 PAC：本 App 只会修改**当前活跃网络服务**的 HTTP / HTTPS / SOCKS 代理，断开 / 退出时恢复原值；万一 App 被强杀，下次启动会自动恢复。
- 日志与配置：`~/Library/Application Support/CFNew/`（`sing-box/main-config.json`、`tun-config.json`、`probe-config.json`、`logs/*.log`、`cfnew-cache.db`、`system-proxy-backup.json`）。

## 与 iOS 版的差异

| | iOS (CFNewiOS) | macOS (CFNew 优选) |
|---|---|---|
| 内核形态 | Libbox.xcframework + NEPacketTunnelProvider | 官方 `sing-box` 可执行文件子进程（`run -c`） |
| 默认模式 | 真 VPN 隧道（TUN） | **系统代理 mixed 127.0.0.1:20808（免密）**，TUN 可选 |
| 测速 | 已连接时在扩展进程内完成 | 全部在 App 进程内 + 临时 headless sing-box 探测进程；测速 socket 绑定物理网卡 |
| 签名 | 未签名 IPA + ldid + entitlements | ad-hoc 签名 `.app` → `.dmg` / `.zip` |
| 最低系统 | iOS 15.0 | macOS 13.0（macOS 26 原生液态玻璃） |
| 切换 IP | 扩展内热重载（不中断） | 重启本地 sing-box 子进程（系统代理设置不变，中断约半秒） |
