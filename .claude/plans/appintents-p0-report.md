# App Intents P0 报告（2026-12-01 02:1x）

分支：`feat/app-intents-p0`（本地提交，未 push）
依据：`.claude/plans/appintents-p0.md`
环境：Xcode 27.2 / iOS 27.2 SDK / 模拟器 iPhone 17（UDID `8BF8E103-D45C-4BF0-9C7C-A811BB2341CD`）

## 结论

草稿已经从「两个 target 都不编译」修到 **iOS + Mac 构建通过、单元测试全绿、模拟器安装并启动成功**，三个 App Intents 已被系统注册（`com.qianey.app` 出现在 linkd 的 App Intents metadata store 中，AppShortcuts 按 zh-CN 插值完成）。

**没有验证到的**：真正用快捷指令 App 运行一次、Siri 语音触发、真实进程被杀后的冷启动、真机安装。原因见文末「未验证」。

## 改了什么

| 文件 | 改动 |
|---|---|
| `FirstCC/AppIntents/AppIntents.swift` | 重写：7 个 Query 补 `entities(matching:)` / `suggestedEntities()`；3 个 Intent 去掉 `@Dependency`；金额参数 `Decimal` → `Double`；`budgetBooks.first!` 改安全取 active book；交易金额展示不再用 Decimal 本地化插值 |
| `FirstCC/AppIntents/AppIntentsBundle.swift` | 删除（`AppIntentsBundle` 类型不存在） |
| `FirstCC/AppContainer.swift` | `shared` 由 weak 改强引用；新增 `bootstrapForIntent()` / `bootstrapSynchronously()` / `loadStoresForIntent()`（只加载本地 store + 配置默认账本，跳过 CloudKit 身份查询与初始导入等待） |
| `FirstCC/Services/CoreDataStack.swift` | `loadStores()` 幂等：在途任务复用，避免 App 与 Intent 并发调用 `loadPersistentStores` 两次 |
| `FirstCC/FirstCCApp.swift` | `@State appContainer` 改为复用 `bootstrapSynchronously()`，防止进程里出现两个容器 |
| `FirstCC.xcodeproj/project.pbxproj` | 手工登记 `AppIntents.swift`（PBXFileReference + PBXBuildFile + FirstCC group child + iOS `钱伲` Sources phase；未加 Mac target）。`plutil -lint` OK |
| `FirstCC/Resources/Localizable.xcstrings` | 新增 25 条（zh-Hans + en），覆盖 Intent 标题/描述/参数/dialog/错误；`jq empty` 通过，总条目 1055 |
| `钱伲Tests/AppIntentP0Tests.swift` | 新增 2 个 XCTest：① 全新容器经 bootstrap 后能加载 store 并配置默认账本；② 直接调用 `AddExpenseIntent.perform()`，断言写入 -12.5、账本/账户/分类正确 |

## 实际验证结果

### 构建

- iOS：`** BUILD SUCCEEDED **`（clean build，-jobs 4 wholemodule）
- Mac：`** BUILD SUCCEEDED **`
- 修改后重新编译 `AppIntents.swift`：0 warning（之前那条 Decimal 本地化插值警告已修）

### 单元测试

- iOS 全量 `钱伲Tests`：**356 tests，2 skipped，0 failures**
- P0 专项：2/2 passed
- Mac `QianeymacTests`：**71 passed，0 failed**（xcresult summary）

### 模拟器运行

- 安装并启动成功（pid 38287，无崩溃）
- 截图显示总览正常渲染（我的账本 / 净资产 / 本月收入支出 / 最近交易 / 底部 Tab）
- App 进程仍在：`launchctl list` 可见 `UIKitApplication:com.qianey.app`

### App Intents 注册（构建产物）

`钱伲.app/Metadata.appintents/extract.actionsdata` 中三个 Intent 均 `isDiscoverable: true`：

- `AddExpenseIntent`（记一笔支出）
- `QuerySpendingIntent`（查询支出）
- `QueryOverspentIntent`（查询超支项目）

`root.ssu.yaml` 含 zh-Hans + en 两套训练短语。

### App Intents 注册（运行时）

`linkd` 日志（模拟器）：

```
[com.apple.appintents:Registry] App Intents enabled bundle(s) installed: "com.qianey.app"
[com.apple.appintents:Registry] Registering "com.qianey.app" in the metadata store
[com.apple.appintents:Interpolator] Interpolating AppShortcuts for com.qianey.app:zh-CN
[com.apple.appintents:MetadataStore] ✓ Completed indexing transaction for com.qianey.app
```

Shortcuts 的 ToolKit 索引变更集里也出现了 `com.qianey.app`。

### 运行时警告（非阻断）

```
Action com.qianey.app.AddExpenseIntent has a parameter without a DOP,
parameter is non optional or has no default
```

对应必填参数 `account`（没有默认值）。快捷指令里会要求用户选择账户；不影响注册与执行。

## 未验证（如实标注）

1. **快捷指令 App 里实际运行一次**：模拟器没有做 UI 自动化，未点开验证。注册层面已确认，执行逻辑由单测覆盖。
2. **Siri 语音触发**：模拟器不支持 Siri 语音，未验证。
3. **真实进程被杀后的冷启动**：单测验证的是「全新未加载 store 的容器经 bootstrap 可用」，不是系统杀进程后后台拉起。真实冷启动仍需真机验证。
4. **真机安装**：iPhone Air 当时 `unavailable`（未连接），未安装。
5. **英文短语本地化**：AppShortcut 的 `phrases` 带 `\(.applicationName)` 特殊插值，未往 catalog 加对应 key；zh-Hans 是源语言，中文短语可用，英文短语未验证。

## 早上的测试清单

### 模拟器（已装好，可直接看）

1. 打开「快捷指令」App，搜索 **荡漾计然**（Debug 版的显示名，不是「钱伲」——build 日志实测 `Application name '荡漾计然'`），应能看到「记一笔支出 / 查询支出 / 查询超支项目」。
2. 运行「记一笔支出」，选金额与账户，确认 App 总览出现该笔支出（金额为负）。
3. 杀掉 App 后再运行一次，观察是否仍能写入（冷启动路径）。

> Debug 版 Siri 短语绑定的应用名也是「荡漾计然」，不是「钱伲」。Release 包里才是「钱伲」。

### 真机（连上 iPhone Air 后）

```bash
xcrun devicectl list devices          # 确认可用
xcodebuild -project FirstCC.xcodeproj -scheme 钱伲 -destination "id=<DEVICE_ID>" \
  -derivedDataPath /tmp/firstcc-p0-device -jobs 4 SWIFT_COMPILATION_MODE=wholemodule
xcrun devicectl device install app \
  /tmp/firstcc-p0-device/Build/Products/Debug-iphoneos/钱伲.app --device <DEVICE_ID>
xcrun devicectl device process launch --device <DEVICE_ID> com.qianey.app
```

然后在真机上看：快捷指令 App 是否列出三个动作、Siri 说「记一笔荡漾计然支出」是否能进流程、杀进程后再执行是否成功。

## Release Archive（2026-12-01 12:2x）

- 命令：`xcodebuild archive -configuration Release -destination "generic/platform=iOS"` → **ARCHIVE SUCCEEDED**
- 产物：`/tmp/firstcc-p0-release/Qianey.xcarchive`
- Info.plist：`CFBundleDisplayName = 钱伲`、`CFBundleShortVersionString = 1.0.2`、`CFBundleVersion = 4`
- `Metadata.appintents/extract.actionsdata` 含三个 Intent（均 `isDiscoverable: true`）以及 `autoShortcuts` 的 `phraseTemplates`
- 编译后的 NLU 数据在 `zh-Hans.lproj/nlu.appintents/nlu.lzfse` 与 `en.lproj/nlu.appintents/nlu.lzfse`，均存在

**签名注意**：当前钥匙串只有 `Apple Development` 证书，archive 是 development 签名的
（`aps-environment = development`、`get-task-allow = true`），**不能直接上传 TestFlight**。
在 Xcode Organizer → Distribute App 时要重新用 distribution 签名；若没有
`Apple Distribution` 证书，需要先在 Xcode 里创建/下载。

## 备注

- 分支只提交了 AppIntents 相关文件与计划/报告；营销文件与 ICP 文件未动、未提交。
- 本地开发库（Debug）与生产库仍按既有隔离策略，不受本次改动影响。
- TestFlight 包走生产 CloudKit 与生产本地库，测试记账会写入真实数据。
