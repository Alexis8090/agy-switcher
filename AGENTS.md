# AGY Switcher 项目导航

macOS 菜单栏与桌面应用，用于管理 Antigravity / `agy` 多账号切换、配额监控与本地用量统计。

## 推荐阅读顺序

1. `Package.swift` — SwiftPM 目标与最低平台（macOS 26.0）。
2. `Sources/AGYCore/Models.swift` — 核心领域模型（`Account`、`AntigravityCredential`、`ActiveAccount`、`AGYError`）。
3. `Sources/AGYCore/AccountService.swift` — 账号增删、切换、配额刷新与备份的核心业务编排。
4. `Sources/AGYCore/CredentialStorage.swift` & `ClientCredentials.swift` — 加密凭据库、macOS 钥匙串（含 `go-keyring` 兼容）与客户端令牌读写。
5. `App/AGYSwitcherApp.swift` & `App/AccountsModel.swift` — 应用入口与 `@Observable` 状态层。
6. `Tests/AGYCoreTests/AccountFlowTests.swift` — 账号与凭据切换的核心单元测试。

## 目录结构

```text
├── App/                         # SwiftUI 界面层（菜单栏 + 主窗口）
│   ├── AGYSwitcherApp.swift     # App 入口、MenuBarExtra 与 Window 定义
│   ├── AccountsModel.swift      # 账号/配额/切换状态管理（@MainActor @Observable）
│   ├── AccountsMenu.swift       # 菜单栏下拉界面
│   ├── MainWindow.swift         # 主窗口侧边栏路由（账号管理 / 用量 / 设置）
│   ├── AccountsWindow.swift     # 账号管理页；AccountComponents.swift 为复用组件
│   ├── UsagePage.swift          # 用量统计页；UsageTrend.swift 为趋势图
│   ├── SettingsPage.swift       # 设置页（含 AccountTransferSettings / UpdateSettings）
│   ├── AntigravityApplication.swift # Antigravity.app 退出/重启控制
│   └── AppUpdater.swift         # GitHub Release 检查与 UpdateInstaller 安装
├── Sources/AGYCore/             # 核心业务逻辑（SwiftPM 库，可独立测试）
│   ├── Models.swift             # 账号、凭据、配额、错误枚举定义
│   ├── AccountService.swift     # actor 业务门面：授权、切换、刷新、备份导入导出
│   ├── CredentialStorage.swift  # KeychainCredentialStore、SecretFile、EncryptedCredentialVault
│   ├── ClientCredentials.swift  # 同步读写共享钥匙串与 ~/.gemini 凭据文件（含回滚）
│   ├── GoogleOAuth.swift        # Google OAuth / PKCE 令牌交换与刷新
│   ├── LoopbackOAuth.swift      # 本地回环 HTTP 回调服务与 OAuthCallbackPage
│   ├── QuotaClient.swift        # 配额接口拉取；QuotaGroups.swift 负责分组汇总
│   ├── AntigravityDesktopClient.swift # 检测/协调 Antigravity 桌面客户端进程
│   ├── AccountBackup.swift      # 加密备份文件（口令派生 + AES-GCM）
│   ├── AGYUsage*.swift          # 读取本地 SQLite 用量库与官方定价估算
│   ├── GitHubRelease.swift      # 版本比较与 DMG 校验
│   ├── AppLanguage.swift        # 中英文本地化（Resources/*.lproj）
│   └── AppLaunch.swift          # 启动参数解析（含 Demo 模式）
├── Tests/AGYCoreTests/          # Swift Testing 单元测试（AccountFlow / Usage / Launch / Release）
├── Config/                      # Entitlements（Data Protection Keychain 等）
├── scripts/                     # 开发构建与运行脚本（dev.swift）、截图脚本
└── docs/                        # 中英文发版说明与截图
```

## 核心数据流

1. **账号授权**：`AccountsModel` → `AccountService.authorize` → `LoopbackOAuth` + `GoogleOAuth` → 写入 `AccountRepository`（`accounts.json`）与 `EncryptedCredentialVault`（`credentials.enc`，主密钥存 macOS 钥匙串）。
2. **账号切换**：`AccountsModel.switchAccount` → 退出 Antigravity 进程 → `AccountService.switchTo` → `ClientCredentials.install` 先写共享钥匙串（`service: "gemini"`, `account: "antigravity"`，经 `/usr/bin/security` 保持 `apple-tool:` 分区），再原子写入 `~/.gemini` 下 Desktop/CLI 凭据文件，失败则按旧值回滚。
3. **配额刷新**：`AccountsModel` 定时/手动入队 → `AccountService.refreshQuota` → 必要时 `GoogleOAuth` 续期 → `QuotaClient` 拉取并回写 `accounts.json`。
4. **用量统计**：`UsagePage` → `AGYUsageDatabase` 只读扫描本地 SQLite → `AGYUsagePricing` 计算费用与缓存命中率。

## 构建 / 测试 / 运行命令

```bash
# 运行全部核心单元测试（Swift Testing）
swift test

# 本地编译并启动桌面应用（自动处理签名与 Provisioning Profile）
swift scripts/dev.swift

# 仅使用 xcodebuild 构建 Release
xcodebuild -project AGYSwitcher.xcodeproj -scheme AGYSwitcher -configuration Release build
```
