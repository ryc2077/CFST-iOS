# CFSTAPP iOS 版 (CFSTiOS)

基于 [Hsia97/CFSTAPP](https://github.com/Hsia97/CFSTAPP)（Android v1.1.0）移植的原生 **SwiftUI + Network.framework** iOS 版本（零第三方依赖，支持 iOS 16.0+），并按需求新增：

1. **国家/地区筛选功能（保留「🌐 不限国家」选项）**
   - **测速前目标国家筛选**：主界面与设置页均可切换目标国家，默认 **「🌐 不限国家」**；选定特定国家后，测速会在 Ping（及可选域名/WS 穿透校验）后自动调用 `cdn-cgi/trace` 识别机房并仅保留匹配国家节点，避免浪费流量下载测速非目标国家 IP。
   - **结果页即时国家筛选芯片栏**：测速完成后，结果列表上方自动显示 `🌐 不限国家` 及结果中实际出现的国家芯片（含国旗与数量），可秒级切换筛选。
2. **结果页与历史记录显示国家国旗**
   - 内置 Cloudflare 常见 IATA Colo 三字码 → ISO 3166-1 alpha-2 国家代码映射表（`ColoCountryMapper.swift`），通过 Unicode 区域指示符自动渲染国旗 Emoji（如 `🇭🇰 HKG`、`🇸🇬 SIN`、`🇯🇵 NRT`、`🇺🇸 SJC`、`🇩🇪 FRA`、`🇬🇧 LHR` 等，未知机房显示 `🌐`）。
   - 结果列表卡片、历史记录折叠项、最佳 IP 复制提示、CSV 导出均已包含国旗与国家名称。

## 保留的原版功能

- TCP Ping 延迟 / 丢包率并发测速（基于 `NWConnection`）
- 单连接 128KB 缓冲下载测速（直连指定 IP + `Host: speed.cloudflare.com`，绕过 DNS）
- Cloudflare 机房地区代码（Colo）自动识别
- 目标域名 HTTPS + SNI 校验 & WebSocket 专属通道（`101` / `400 + Sec-WebSocket-Version`）穿透校验
- IPv4 / IPv6 双栈支持（保留 IPv6 最后 16 位防黑洞随机策略）
- 官方 Cloudflare IP 段在线更新与定向网段多选
- 延迟优先 / 速度优先一键切换
- 全量配置持久化（`UserDefaults`）与一键恢复默认
- 手风琴折叠式历史记录中心
- CSV 导出与系统分享弹窗

## 编译与安装说明

> 本工程在 Linux 云端环境中生成源码包，未在此环境执行 Xcode 编译签名。提供以下两种构建方式：

### 方式一：使用 Mac + Xcode 直接编译运行（推荐）
1. 安装 XcodeGen（如未安装）：
   ```bash
   brew install xcodegen
   ```
2. 在项目根目录生成 `.xcodeproj`：
   ```bash
   cd CFSTAPP-iOS
   xcodegen generate
   ```
3. 打开生成的 `CFSTiOS.xcodeproj`，在 **Signing & Capabilities** 中选择你的 Apple ID Team，连接 iPhone 即可真机运行。

### 方式二：无 Mac，用 GitHub Actions 自动编译未签名 `.ipa`
项目已内置 `.github/workflows/ios-build.yml`：
1. 将 `CFSTAPP-iOS` 目录内容推送到你的 GitHub 仓库（公开或私有均可）。
2. 打开仓库的 **Actions** 页面，运行 **Build iOS IPA** 工作流。
3. 编译完成后下载产物 `CFSTiOS-unsigned-ipa`，即可通过 **AltStore / Sideloadly / TrollStore** 签名安装到 iPhone。

## 项目结构

```text
CFSTAPP-iOS/
├── project.yml                         # XcodeGen 工程配置 (iOS 16.0+, Swift 5.9+)
├── .github/workflows/ios-build.yml     # GitHub Actions 自动编译未签名 IPA
├── README.md
└── CFSTiOS/
    ├── CFSTiOSApp.swift                # 应用入口
    ├── Info.plist                      # ATS 允许 HTTP 测速 & 本地网络权限说明
    ├── Models/
    │   ├── SpeedTestResult.swift       # 测速结果模型（含国旗、国家名、CSV）
    │   └── ColoCountryMapper.swift     # Cloudflare Colo → 国家/国旗映射与筛选列表
    ├── Utils/
    │   └── IpRangeParser.swift         # IPv4 / IPv6 128 位 CIDR 解析与随机采样
    ├── SpeedTest/
    │   ├── TcpPingTest.swift           # NWConnection TCP Ping
    │   ├── CloudflareTrace.swift       # cdn-cgi/trace 机房代码识别
    │   ├── DomainProber.swift          # HTTPS SNI & WebSocket 穿透校验
    │   ├── DownloadTest.swift          # 128KB 循环下载测速
    │   └── SpeedTestEngine.swift       # Swift Concurrency 测速调度引擎（含国家预筛）
    ├── ViewModels/
    │   └── SpeedTestViewModel.swift    # 状态流、持久化、官方 IP 更新、历史与导出
    └── Views/
        ├── ContentView.swift           # 主界面（定高状态卡、国家筛选、国旗结果卡片）
        ├── SettingsView.swift          # 设置界面（三张卡片 + 目标国家筛选 + 网段多选）
        └── HistoryView.swift           # 手风琴折叠历史记录（含国旗）
```
