# App Intents P0 计划（2026-11-30）

## 目标

让 `FirstCC/AppIntents/` 的草稿真正编译并跑起来，在模拟器上验证**普通 App Intents**这条线能做到什么：

- 快捷指令 App 里出现「记支出 / 查支出 / 查超支」三个动作
- 经典 Siri 用固定短语触发（如「记一笔钱伲支出」）
- App 被杀死后冷启动执行，仍能拿到数据
- 记账结果真实写入账本

**不包含** Siri AI（27.3 预览的 `.tool` / `SKILL.md` / 语义索引 / 屏幕感知）——国区没有，接口也用不了。真机本次不连，只装模拟器。

## 现状（已核实）

- `FirstCC/AppIntents/AppIntents.swift` 572 行、`AppIntentsBundle.swift` 5 行。
- **两个文件都没进 pbxproj**，两个 target 都不编译（`grep AppIntents project.pbxproj` = 0）。
- 已知 6 处与 SDK 不匹配：
  1. `EntityQueryPhase` 不存在
  2. `EntityStringQuery` 缺 `entities(matching:)`
  3. `AppIntentsBundle` 类型不存在
  4. `@Dependency` 的用法/注册不对
  5. `@Parameter var amount: Decimal`——App Intents 不支持 Decimal 参数
  6. `ledger.budgetBooks.first!` 空数组崩溃
- 最大结构问题：`loadStores()` 只在 SwiftUI `.task` 里调用，`AppContainer.shared` 是 `weak`。系统为 Intent 后台拉起 App 时，场景可能不渲染，数据栈就是空的。

## 改动清单

### 1. 代码修复（`FirstCC/AppIntents/`）

- 删除 `AppIntentsBundle.swift`。
- 7 个 `EntityQuery`：
  - `suggestedEntities(phase:)` → `suggestedEntities()`
  - 补 `entities(matching string: String) async throws -> [...]`
  - 查询体放进 `await MainActor.run { ... }`（`NSManagedObjectContext` 不是 Sendable），映射成值类型再返回
- 3 个 `Intent`：
  - 去掉 `@Dependency`，改为 `await AppContainer.bootstrapForIntent()`
  - `amount` 改 `Double`，内部转 `Decimal`
  - `budgetBooks.first!` 改为安全取 active book，取不到就返回「没有进行中的预算」
  - `Transaction(...)` 初始化对齐实际 API（编译时以真实签名为准）
  - `perform()` 标 `@MainActor`
- `IntentError` / 参数标题 / dialog 文案全部走已有 key 或补 catalog 条目。

### 2. 冷启动数据栈（关键）

- `AppContainer.shared`：`weak` → 强引用（现在 App 被后台拉起后容器可能被释放）。
- 新增 `@MainActor static func bootstrapForIntent() async -> AppContainer`：
  - 已有实例就复用；没有就新建
  - 只做 `coreDataStack.loadStores()` + `configureDefaultLedger()`
  - **跳过** `fetchCurrentUserIdentity` / `waitForInitialImport` / `recoverShareAcceptance`（这些可能超过 Intent 时限）
- `CoreDataStack.loadStores()` 幂等：用一个 `loadTask` 复用同一在途任务，避免 App 和 Intent 同时加载 store。
- `FirstCCApp` 的 `@State appContainer` 初始化改为复用 `bootstrapSynchronously()`，防止同一进程出现两个 `AppContainer`。

### 3. 工程登记

- `FirstCC/` 不是同步组，手工改 `project.pbxproj`：
  - 1 条 `PBXFileReference`（`AppIntents.swift`）
  - 1 条 `PBXBuildFile`（只给 iOS `钱伲` target，不加 Mac）
  - group child
  - iOS Sources phase 1 条
- 验证：`plutil -lint` + 解析 Sources phase，不靠 grep 构建日志。

### 4. 本地化

- 新增中文 key 全部补 `Localizable.xcstrings`（zh-Hans + en），沿用现有 key（「记一笔」「账户」「分类」等）能复用就复用。

### 5. 验证

- iOS 构建 + Mac 构建。
- 新增 XCTest（`钱伲Tests`）：
  - 用内存 store 建账本/账户/分类
  - 直接走 Intent 的记账逻辑（不经系统 Siri），断言：交易写入、金额为负、账本正确、备注正确
- 模拟器：安装、启动一次 App，确认快捷指令注册成功（日志或 Shortcuts 数据目录）。
- 真机本次不连，跳过安装，报告里留命令。

## 交付物

- 新分支 `feat/app-intents-p0`，**只在本地提交，不 push**。
- 报告 `.claude/plans/appintents-p0-report.md`：
  - 改了什么、为什么
  - 构建/测试结果原文
  - 早上的测试清单（5 步以内）
- 不改变 `main`、不动当前 `appstore-assets` 上未提交的营销/ICP 文件。

## 早上的测试清单（预期）

1. 打开一次 App（让系统注册 App Shortcuts）。
2. 打开「快捷指令」→ 搜索「钱伲」→ 应看到 3 个动作。
3. 运行「记支出」，填金额/账户，确认 App 内出现该笔交易（金额为负）。
4. 杀掉 App，再运行一次「记支出」，确认仍成功（验证冷启动）。
5. 对 Siri 说「记一笔钱伲支出」，确认能进同一流程。

## 风险

- 后台拉起时 SwiftUI 场景不渲染 → 靠 bootstrap，不靠 `.task`。
- Intent 有时限（约 30s）→ 意图路径跳过 CloudKit 等待。
- 权限弹窗无人确认 / Mac 睡眠 → 任务会停在半路，报告里会写明停在哪。
- `Transaction` 初始化与 `BudgetService` 签名以实际编译结果为准，计划里的写法可能需要跟着调整。
