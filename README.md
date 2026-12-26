# CFNew 优选 · iOS / iPadOS（Dopamine / TrollStore）

原生 SwiftUI 的 **Cloudflare IP 优选 + 真 VPN（sing-box 1.14.11 Libbox + NEPacketTunnelProvider）** 客户端：
与 Android **CFNew 优选 v1.0.13** 功能对齐，并复用 **CFST-iOS v1.2.4** 的 Liquid Glass / 极光 / 毛玻璃 / iPad 一等适配设计。

- Bundle ID：`com.cfst.cfnew.ios`
- PacketTunnel 扩展：`com.cfst.cfnew.ios.tunnel`
- App Group：`group.com.cfst.cfnew.ios`
- 最低系统：**iOS 15.0**，iPhone + iPad（`UIDeviceFamily: [1, 2]`，4 方向 + Split View / Stage Manager）
- 内核：**sing-box v1.14.11**（构建时由 GitHub Actions 从官方源码生成 `Libbox.xcframework`，不入库）
- 签名：CI 产出 **未签名 `.ipa`**，并用 `ldid` 附上 `packet-tunnel-provider` / App Group 等 entitlements（TrollStore 直接安装，或 Dopamine 下 `ldid -S` 签名安装）

## 目录结构

```
project.yml                     XcodeGen 工程（2 个 target：CFNewiOS / CFNewTunnel）
Shared/                         两个 target 共用（模型、配置生成、测速引擎、Stage-2 探测、Libbox 平台接口）
  Models.swift                  IPMode / PortMode / RemoteDnsMode / RoutingPreset / TunStack
  CfNewNode.swift               节点模型 + ProxyProtocol
  SpeedTestResult.swift         测速结果（含真·实测字段）+ 国家/国旗
  ProbeTarget.swift             Google / YouTube / X / GitHub / Telegram / ChatGPT 6 个真实探测目标
  FavoriteIpRecord.swift        ⭐ IP 收藏（运营商 + 网络环境快照）
  ColoCountryMapper.swift       Colo ↔ 国家/地区（241 条，与 Android/iOS 完全一致）
  IpRangeParser.swift           IPv4/IPv6 CIDR 采样
  DefaultIpRanges.swift         内置 Cloudflare 网段（25 条 IPv4 + 97 条 IPv6）
  RoutingRules.swift            121 个国内域名 + 29 个常用直连域名 + 自定义规则解析
  RoutingPresetDomains.swift    由 Android RoutingRules.kt 生成
  PortPolicy.swift              Cloudflare HTTP/HTTPS 端口 → TLS 开关策略
  IpRanker.swift                综合评分（速度 60% · 延迟 30% · 稳定性 10%）+ 硬性分层
  SingBoxConfigBuilder.swift    sing-box 1.14 配置（gvisor TUN / FakeIP / Google DoH / 121+ CN 域名 / 4 预设 / UDP reject / ed=2048）
  SpeedTest/                    TcpPingTest(NWConnection 非阻塞) · CloudflareTrace · DownloadTest(2s 零字节看门狗) · SpeedTestEngine(ConcurrencyPump)
  Probe/                        Stage2Types（候选挑选 / 合并 / fallback）+ ProbeEngine（经本地 mixed 代理测目标延迟 + 下载）
  Core/                         AppModels · SettingsStore(App Group) · Optimizer · EphemeralProbePortServer · ProbePlatformInterface · NetworkMonitor · CarrierInfo · TunnelMessage
  Tunnel/                       TunnelPlatformInterface（Libbox openTun → NEPacketTunnelNetworkSettings）· TunnelProbePortServer
  Resources/china_ip_list.txt   7456 条中国大陆 IPv4 段
CFNewiOS/                       App target
  CFNewApp.swift · AppStore.swift（mutateStore 模式）· TunnelManager.swift · SubscriptionParser.swift（Yams）
  UI/                           Theme · LiquidGlassSupport · AuroraBackdrop · Components · ContentView · HistoryView · SettingsView
  Info.plist · CFNewiOS.entitlements
CFNewTunnel/                    PacketTunnel 扩展
  PacketTunnelProvider.swift    启动 Libbox CommandServer；handleAppMessage：applyConfig / optimize / cancelOptimize
  Info.plist · CFNewTunnel.entitlements
```

## 架构要点（iOS 与 Android 的关键差异）

1. **已连接时的测速在隧道扩展进程里完成**：iOS 没有 `VpnService.protect()`，App 进程的 socket 会被主隧道接管。
   `PacketTunnelProvider.handleAppMessage("optimize")` 收到优选请求后，在扩展进程内跑同一套 `Optimizer`：
   - **Stage-1**：直连 TCP Ping / Colo / CF 下载测速（扩展自己的 socket 天然绕过其 TUN → 物理网络直连）；
   - **Stage-2 真·实测**：把前 8 个候选临时叠加进主隧道配置（8 个 `mixed` 入站 `127.0.0.1:21000+` + 8 个候选出站 + `inbound → outbound` 路由），
     热重载 `startOrReloadService` → 扩展内 `ProbeEngine` 通过各自代理端口测目标延迟（1 次预热 + 1 次计时）与下载（Range 10MB / 4s / 2.5s 零字节看门狗）→ 结束后热重载回干净配置；
   - 结果按 `IpRanker.sort` 排序后写入 App Group 的 `optimize-state.json`，同时把最优 IP 的配置热重载进隧道；App 每 0.5s 轮询该状态文件刷新进度。
2. **未连接时的优选**在 App 进程完成：Stage-1 直连物理网络；Stage-2 由 App 进程内 `EphemeralProbePortServer`（Libbox 无 TUN 的 mixed-only 临时服务）提供探测端口。
3. **切换 IP / 收藏一键使用**：App 生成新配置写入 `pending-config.json` → `sendProviderMessage("applyConfig")` → 扩展 `startOrReloadService` 热重载（TUN 会话不中断）。
4. **断连守卫**：`generation` 代数在断开 / 手动切换时递增，迟到的扩展回执 / 状态文件一律丢弃。
5. **Stage-2 诚实回退**：探测服务不可用或整批候选都未通过目标实测时，全部结果标记 `probeMode = "fallback"` 并给出「真·X 实测均未通过，已回退到 CF 直连结果」提示，绝不把 CF 直连结果冒充成实测。

## 构建（GitHub Actions）

workflow 位于仓库 `.github/workflows/cfnew-ios-build.yml`（由主代理上传到 `cfnew-ios` 分支）：

1. `runs-on: macos-26-intel`（Xcode 26.6 / iOS 26.5 SDK）
2. 克隆 `SagerNet/sing-box` `v1.14.11` → `make lib_install`（gomobile v0.1.13）→ `go run ./cmd/internal/build_libbox -target apple -platform ios/arm64` → 生成 `Libbox.xcframework`（带 Actions 缓存）
3. 校验头文件（`openTun:(id<LibboxTunOptions>` / `LibboxNewCommandServer` / `startOrReloadService` / `usePlatformAutoDetectInterfaceControl`）
4. XcodeGen 2.49.1 预编译包生成 `CFNew.xcodeproj`
5. `xcodebuild` 构建未签名 `.app`（`CODE_SIGNING_ALLOWED=NO`）
6. 下载 `ldid`（Procursus v2.1.5-procursus8，校验 SHA-256）：
   - 其余 Mach-O（`Libbox.framework/Libbox` 等）ad-hoc 签名；
   - `CFNewTunnel.appex` 用 `CFNewTunnel.entitlements` 签名（`packet-tunnel-provider` + app group + wifi-info + multicast）；
   - `CFNewiOS` 用 `CFNewiOS.entitlements` 签名（`packet-tunnel-provider` + app group）。
7. 打包 `CFNewiOS-unsigned-1.14.11.ipa` 并上传 Artifact。

> Libbox.xcframework 官方不在 release 里单独发 `xcframework`（只有 SFI deb），所以 CI 直接从官方 `v1.14.11` 源码生成；
> 本仓库开发时已用社区从官方源码构建的同版本 `Libbox-1.14.11.xcframework.zip`（SHA-256 `0af63695516dbe950cc11eab84d2b7679afa07bdedf9b6d1f130f40e010d4473`）核对过 `Libbox.objc.h` 的每一个协议方法名，并与官方 `SFI-1.14.11-iphoneos-arm64.deb` 的 `Library.framework` 二进制字符串交叉验证。

## 安装（TrollStore / Dopamine）

- **TrollStore**：直接安装 IPA（TrollStore 会保留已写入的 entitlements）。
- **Dopamine**：解压 IPA 后对 `Payload/CFNewiOS.app` 用 `ldid -S` 保留签名安装，或直接经 TrollStore 安装（推荐）。
- 首次「一键连接」时系统会弹出「允许添加 VPN 配置」，允许即可。
- 断网 / 无 SIM 环境下运营商名称为空，收藏记录会只显示「WiFi / 移动数据」。
