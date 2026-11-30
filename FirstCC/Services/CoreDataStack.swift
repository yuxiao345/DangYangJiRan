import Foundation
@preconcurrency import CoreData
import CloudKit

/// 进程内唯一的 CoreData 模型，app 与测试栈共用这一份。
///
/// 为什么必须单例：`NSManagedObject.init(context:)`（即 `Entity(context:)`）内部走
/// `+[NSManagedObject entity]`，而它只按**类名**在整个进程注册过的模型里查实体描述。
/// 进程里一旦存在第二份 `NSManagedObjectModel` 实例（同一个子类被两个模型声称），
/// `+entity` 会返回一个空的实体描述并打 `Failed to find a unique match` 错误日志，
/// 随后 `Entity(context:)` 的兜底行为不稳定：有时回落到 context 所属模型，有时给对象
/// 绑上另一份模型的实体，`save()` 便报 `NSPersistentStoreIncompatibleSchemaError (134020)`
/// （"用来打开储存的型号配置与用来创建该储存的型号配置不兼容"）。
///
/// 因此绝不要在别处再 `NSManagedObjectModel(contentsOf:)`，也不要 `model.copy()`——
/// copy 会产生新的实体描述，同样制造歧义。任何栈（生产或测试用 in-memory）都复用这一份实例。
enum CoreDataModel {
    static let shared: NSManagedObjectModel = {
        // 用 Bundle(for:) 而非 Bundle.main：前者按真正包含 .momd 的 bundle 解析，
        // 生产、宿主 app 测试、无宿主测试三种形态都成立。
        guard let modelURL = Bundle(for: Ledger.self).url(forResource: "FirstCC", withExtension: "momd") else {
            fatalError("CoreDataModel: FirstCC.momd not found")
        }
        guard let model = NSManagedObjectModel(contentsOf: modelURL) else {
            fatalError("CoreDataModel: Failed to load NSManagedObjectModel")
        }
        return model
    }()
}

@Observable
@MainActor
final class CoreDataStack {
    static var shared: CoreDataStack!

    let container: NSPersistentCloudKitContainer

    var viewContext: NSManagedObjectContext { container.viewContext }
    var privateStore: NSPersistentStore? {
        container.persistentStoreCoordinator.persistentStores.first { $0.url == privateURL }
    }
    var sharedStore: NSPersistentStore? {
        container.persistentStoreCoordinator.persistentStores.first { $0.url == sharedURL }
    }

    /// Debug 与生产版指向**不同的**库文件，见 `init()` 里的注释。
    private let privateURL: URL
    private let sharedURL: URL

    /// Whether the stack was launched in a test host — UI test (`-UITEST_MODE`) 或单元测试宿主。
    /// In this mode: use in-memory store, skip CloudKit entirely.
    /// Detection happens in `init()` so all downstream branches see a consistent state.
    let isUITestMode: Bool

    /// Timestamp of the most recent successful CloudKit import event.
    /// Used by `waitForImportSettled` to detect when initial sync is complete.
    private(set) var lastImportEventTime: Date = Date.now

    /// 本次启动是否已经收到过一次成功的 CloudKit 导入。
    /// 周期账生成要等这个信号 —— 见 `waitForImportSinceLaunch`。
    /// 导入事件只可能在 `loadStores()` 之后到达（store 未加载时 CloudKit 不工作），
    /// 所以这个标志天然是"本次启动"的语义。
    private(set) var hasImportedSinceLaunch = false

    let cloudKitAvailable: Bool

    init() {
        // 语义是「测试宿主」而非仅 UI 测试：单元测试经 TEST_HOST 启动的是**真实 App**，
        // 不一起挡掉就等于拿真实 store 真启一次。App 本体不链接 XCTest（`otool -L` 实测），
        // 所以 NSClassFromString 在正常启动时恒为 nil、不会误判。
        let isUnderTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
            || NSClassFromString("XCTestCase") != nil
        isUITestMode = isUnderTests || ProcessInfo.processInfo.arguments.contains("-UITEST_MODE")
        if isUITestMode {
            DiagnosticLog.log("CoreDataStack: test host detected, using in-memory store + skipping CloudKit")
        }

        // 复用进程内唯一的那份模型（见 CoreDataModel 的说明），不要在这里再建一份。

        // In a test host (`-UITEST_MODE` **或**单元测试宿主，见上面的判定): force
        // cloudKitAvailable=false so all CloudKit branches are skipped.
        // Real production behavior unchanged when `isUITestMode` is false.
        cloudKitAvailable = !isUITestMode && FileManager.default.ubiquityIdentityToken != nil
        DiagnosticLog.log("CoreDataStack: cloudKitAvailable=\(cloudKitAvailable)")

        container = NSPersistentCloudKitContainer(name: "FirstCC", managedObjectModel: CoreDataModel.shared)

        let appSupport = URL.applicationSupportDirectory
        #if DEBUG
        // Debug 必须与生产版用**不同的库文件**：两者跑在不同 CloudKit 环境（Development /
        // Production），共用 store 会让切换环境作废 change token、触发全量重取重推，
        // 把另一份分叉数据整体覆盖回去（2026-10-07 事故）。论证见 CLAUDE.md 同名一节。
        privateURL = appSupport.appending(path: "FirstCC.debug.sqlite")
        sharedURL = appSupport.appending(path: "FirstCC.shared.debug.sqlite")
        #else
        privateURL = appSupport.appending(path: "FirstCC.sqlite")
        sharedURL = appSupport.appending(path: "FirstCC.shared.sqlite")
        #endif

        if isUITestMode {
            // In-memory store: fresh state per test run, no SQLite pollution,
            // no CloudKit, fast load. The container's class (NSPersistentCloudKitContainer)
            // is harmless here because no store description has cloudKitContainerOptions set.
            let memDescription = NSPersistentStoreDescription()
            memDescription.type = NSInMemoryStoreType
            memDescription.configuration = "Private"
            container.persistentStoreDescriptions = [memDescription]
        } else {
            let privateDescription = NSPersistentStoreDescription(url: privateURL)
            privateDescription.configuration = "Private"
            if cloudKitAvailable {
                let privateOptions = NSPersistentCloudKitContainerOptions(containerIdentifier: CloudKitConfig.containerIdentifier)
                privateOptions.databaseScope = .private
                privateDescription.cloudKitContainerOptions = privateOptions
            }
            privateDescription.setOption(true as NSNumber, forKey: NSPersistentHistoryTrackingKey)
            privateDescription.setOption(true as NSNumber, forKey: NSPersistentStoreRemoteChangeNotificationPostOptionKey)

            if cloudKitAvailable {
                let sharedDescription = NSPersistentStoreDescription(url: sharedURL)
                sharedDescription.configuration = "Shared"
                let sharedOptions = NSPersistentCloudKitContainerOptions(containerIdentifier: CloudKitConfig.containerIdentifier)
                sharedOptions.databaseScope = .shared
                sharedDescription.cloudKitContainerOptions = sharedOptions
                // 该选项是 **per-store** 的（SDK 头注释：「a persistent store posts a
                // NSPersistentStoreRemoteChangeNotification for every write to the store」），
                // 只在私有库上设，共享库的 CloudKit 导入就不会投递通知，私有库那份不会兜底。
                // 缺的后果是实打实的：`AppContainer` 的导入后去重钩子对共享账本一次都不跑，
                // 共享账本的列表也不会因别端改动而刷新。
                // 官方 sample 的写法是 `privateStoreDescription.copy()`，于是把 history tracking
                // 一起带了过去；这里**刻意只开广播**：项目的监听方全是「收到就整体重读」，
                // 从不读通知里的 history token，用不上流水账，而 history tracking 开过就不能关
                // （据 Apple 工程师论坛回复，关闭会让 store 被强制只读）。
                // 若将来要改用官方那套「按 token 增量处理」的精细去重，再一并打开即可。
                sharedDescription.setOption(true as NSNumber, forKey: NSPersistentStoreRemoteChangeNotificationPostOptionKey)
                container.persistentStoreDescriptions = [privateDescription, sharedDescription]
            } else {
                container.persistentStoreDescriptions = [privateDescription]
            }
        }

        container.viewContext.automaticallyMergesChangesFromParent = true
        container.viewContext.mergePolicy = NSMergeByPropertyObjectTrumpMergePolicy

        // CloudKit event logging: skip in UITEST_MODE (no CloudKit container in use).
        guard !isUITestMode else {
            DiagnosticLog.log("CoreDataStack: init complete (in-memory, CloudKit skipped)")
            return
        }

        NotificationCenter.default.addObserver(
            forName: NSPersistentCloudKitContainer.eventChangedNotification,
            object: container,
            queue: .main
        ) { [weak self] notification in
            guard let self else { return }
            guard let event = notification.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey]
                    as? NSPersistentCloudKitContainer.Event else { return }
            let storeLabel = event.storeIdentifier.split(separator: "/").last.map(String.init) ?? event.storeIdentifier
            let typeName = eventTypeName(event.type.rawValue)
            let success = event.succeeded ? "OK" : "FAIL"
            if let err = event.error {
                let nsErr = err as NSError
                // Log full error: domain, code, localizedDescription, and debugDescription
                DiagnosticLog.log("CloudKit[\(storeLabel)] \(typeName): \(success) domain=\(nsErr.domain) code=\(nsErr.code)")
                DiagnosticLog.log("CloudKit[\(storeLabel)]   localizedDescription: \(nsErr.localizedDescription)")
                // Mirror the error to find hidden properties (e.g. CKError partials may be in children)
                let mirror = Mirror(reflecting: err)
                let mirrorChildren = mirror.children.map { "\($0.label ?? "_"):\($0.value)" }.joined(separator: " | ")
                DiagnosticLog.log("CloudKit[\(storeLabel)]   Mirror: \(mirror.subjectType) children=[\(mirrorChildren)]")
                // String(reflecting:) sometimes reveals nested errors
                DiagnosticLog.log("CloudKit[\(storeLabel)]   String(reflecting): \(String(reflecting: err))")
                if nsErr.domain == CKError.errorDomain {
                    let userInfoKeys = nsErr.userInfo.keys.sorted()
                    DiagnosticLog.log("CloudKit[\(storeLabel)]   userInfo keys: \(userInfoKeys)")
                    if let partials = nsErr.userInfo[CKPartialErrorsByItemIDKey] as? [AnyHashable: Error] {
                        for (key, perr) in partials {
                            let pns = perr as NSError
                            let serverMsg = pns.userInfo["ServerErrorDescription"] as? String
                                ?? pns.userInfo[NSLocalizedDescriptionKey] as? String
                                ?? "—"
                            DiagnosticLog.log("CloudKit[\(storeLabel)]   partial: record=\(key) code=\(pns.code) msg=\(serverMsg)")
                        }
                    }
                    if let detailedErrors = nsErr.userInfo[NSDetailedErrorsKey] as? [Error] {
                        for (i, derr) in detailedErrors.enumerated() {
                            let dns = derr as NSError
                            DiagnosticLog.log("CloudKit[\(storeLabel)]   detailed[\(i)]: domain=\(dns.domain) code=\(dns.code) desc=\(dns.localizedDescription)")
                        }
                    }
                    // Try to get underlying error from the Error protocol side (not just NSError.userInfo)
                    if let underlying = nsErr.userInfo[NSUnderlyingErrorKey] as? Error {
                        let uns = underlying as NSError
                        DiagnosticLog.log("CloudKit[\(storeLabel)]   underlying(NSError): domain=\(uns.domain) code=\(uns.code) desc=\(uns.localizedDescription)")
                    }
                    // Also dump NSError.userInfo values directly
                    for key in nsErr.userInfo.keys.sorted() {
                        let val = nsErr.userInfo[key]
                        DiagnosticLog.log("CloudKit[\(storeLabel)]   userInfo[\(key)] = \(String(describing: val))")
                    }
                } else {
                    let nonCKKeys = nsErr.userInfo.keys.sorted()
                    DiagnosticLog.log("CloudKit[\(storeLabel)]   userInfo keys: \(nonCKKeys)")
                    if let underlying = nsErr.userInfo[NSUnderlyingErrorKey] as? Error {
                        let uns = underlying as NSError
                        DiagnosticLog.log("CloudKit[\(storeLabel)]   underlying: domain=\(uns.domain) code=\(uns.code) desc=\(uns.localizedDescription)")
                    }
                }
            } else {
                DiagnosticLog.log("CloudKit[\(storeLabel)] \(typeName): \(success) (no error object)")
            }
            // Track successful import events to detect when initial sync settles
            if event.type.rawValue == 1 && event.succeeded {
                self.lastImportEventTime = Date.now
                self.hasImportedSinceLaunch = true
            }
        }

        DiagnosticLog.log("CoreDataStack: init complete (stores not loaded yet)")
    }

    /// 在途的 store 加载任务。App 与 App Intent 可能同时调用，必须复用同一份，
    /// 否则 `loadPersistentStores` 会被并发触发两次。
    private var loadStoresTask: Task<Void, Error>?

    func loadStores() async throws {
        if let loadStoresTask {
            try await loadStoresTask.value
            return
        }

        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            try await self.performLoadStores()
        }
        loadStoresTask = task

        do {
            try await task.value
        } catch {
            loadStoresTask = nil
            throw error
        }
    }

    private func performLoadStores() async throws {
        DiagnosticLog.log("CoreDataStack: loadStores begin")
        let expectedCount = container.persistentStoreDescriptions.count
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            var loadedCount = 0
            var lastError: Error?
            var resumed = false
            // Shared store callback may never fire if no iCloud shares accepted.
            // Proceed as soon as the Private store is loaded; Shared store loads async.
            container.loadPersistentStores { storeDescription, error in
                loadedCount += 1
                let fileName = storeDescription.url?.lastPathComponent ?? "unknown"
                // 判据用 store 的 **configuration 名**（建 description 时写的字面量）：它对磁盘库 /
                // in-memory / Debug / Release 一律成立 —— 实测 `configuration` 在回调里原样保留，
                // in-memory 也是（尽管它的 url 恒为 `file:///dev/null`）。
                // ⚠️ 不要换成对文件名做 `contains`，也不要用 url 比较：调试库名
                // `FirstCC.debug.sqlite` 不含 `FirstCC.sqlite`；in-memory 的 url 又恒等于 /dev/null。
                // 判错任一 store，continuation 就不 resume —— 启动挂死（测试宿主里则永远停在
                // 「正在准备数据...」）。详见 CLAUDE.md「开发 / 生产环境隔离」。
                let isPrivate = storeDescription.configuration == "Private"
                DiagnosticLog.log("CoreDataStack: store callback \(fileName) loaded=\(loadedCount)/\(expectedCount) private=\(isPrivate)")
                if let error {
                    let ns = error as NSError
                    DiagnosticLog.log("CoreDataStack: store \(fileName) FAILED: domain=\(ns.domain) code=\(ns.code)")
                    DiagnosticLog.log("CoreDataStack:   description=\(ns.localizedDescription)")
                    if let underlying = ns.userInfo[NSUnderlyingErrorKey] as? NSError {
                        DiagnosticLog.log("CoreDataStack:   underlying domain=\(underlying.domain) code=\(underlying.code) desc=\(underlying.localizedDescription)")
                    }
                    if let reason = ns.userInfo[NSLocalizedFailureReasonErrorKey] as? String {
                        DiagnosticLog.log("CoreDataStack:   reason=\(reason)")
                    }
                    if isPrivate { lastError = error }
                }
                if !resumed {
                    if isPrivate, let error = lastError {
                        resumed = true
                        continuation.resume(throwing: error)
                    } else if isPrivate {
                        resumed = true
                        DiagnosticLog.log("CoreDataStack: Private store loaded, proceeding (Shared may still be pending)")
                        continuation.resume()
                    }
                }
            }
        }
        DiagnosticLog.log("CoreDataStack: loadStores complete")

//#if DEBUG
//        // Sync CoreData model → CloudKit development schema.
//        // Only runs once per app install (clear UserDefaults key to re-deploy).
//        let schemaKey = "CoreDataStack_didInitializeSchema"
//        if !UserDefaults.standard.bool(forKey: schemaKey) {
//            for attempt in 1...3 {
//                do {
//                    try await container.initializeCloudKitSchema()
//                    UserDefaults.standard.set(true, forKey: schemaKey)
//                    DiagnosticLog.log("CoreDataStack: initializeCloudKitSchema OK (attempt \(attempt))")
//                    break
//                } catch {
//                    DiagnosticLog.log("CoreDataStack: initializeCloudKitSchema attempt \(attempt)/3 FAIL: \(error.localizedDescription)")
//                    if attempt < 3 {
//                        try? await Task.sleep(nanoseconds: 3_000_000_000)
//                    }
//                }
//            }
//        }
//#endif
    }

    func newBackgroundContext() -> NSManagedObjectContext {
        let ctx = container.newBackgroundContext()
        ctx.automaticallyMergesChangesFromParent = true
        ctx.mergePolicy = NSMergeByPropertyObjectTrumpMergePolicy
        return ctx
    }

    /// Wait for CloudKit import activity to settle.
    /// After `acceptShareInvitations`, related objects may arrive in multiple import batches.
    /// This method polls `lastImportEventTime` until no successful import has occurred
    /// for `quietPeriod` seconds, signalling the initial sync wave is complete.
    func waitForImportSettled(quietPeriod: TimeInterval = 5.0, maxWait: TimeInterval = 60.0) async {
        let start = Date.now
        DiagnosticLog.log("CoreDataStack: waiting for import to settle (quietPeriod=\(quietPeriod)s, maxWait=\(maxWait)s)")
        while true {
            let elapsed = Date.now.timeIntervalSince(start)
            let sinceLastImport = Date.now.timeIntervalSince(lastImportEventTime)
            if sinceLastImport >= quietPeriod {
                DiagnosticLog.log("CoreDataStack: import settled after \(String(format: "%.1f", elapsed))s")
                return
            }
            if elapsed >= maxWait {
                DiagnosticLog.log("CoreDataStack: import settle timeout after \(String(format: "%.1f", elapsed))s, last import \(String(format: "%.1f", sinceLastImport))s ago")
                return
            }
            DiagnosticLog.log("CoreDataStack: waiting for import settle... last import \(String(format: "%.1f", sinceLastImport))s ago")
            try? await Task.sleep(for: .milliseconds(1500))
        }
    }

    /// Wait for the first successful CloudKit import after `baseline`, then for
    /// the import wave to settle. Used on first launch with an empty local store,
    /// so existing cloud data lands before a default ledger gets created.
    /// `baseline` should be captured right after `loadStores()` returns — import
    /// events can only fire after stores are loaded, so any import newer than
    /// that counts, even one that completed before this method was called.
    func waitForInitialImport(since baseline: Date, maxWait: TimeInterval = 30.0) async {
        let start = Date.now
        DiagnosticLog.log("CoreDataStack: waiting for initial import (maxWait=\(maxWait)s)")
        while Date().timeIntervalSince(start) < maxWait {
            if lastImportEventTime > baseline {
                await waitForImportSettled()
                return
            }
            try? await Task.sleep(nanoseconds: 1_000_000_000)
        }
        DiagnosticLog.log("CoreDataStack: initial import timeout after \(maxWait)s")
    }

    /// 等本次启动的第一次成功 CloudKit 导入落地，返回是否真的等到了。
    ///
    /// 周期账生成必须等它：本设备若在导入落地前就补生成"别端已经生成过、但还没同步过来"
    /// 的期间，就会造出跨设备重复 —— 那是重复的**根因**，事后去重只能清理、不能预防。
    /// 导入落地后，`processDueRecurring` 的 `existingByDay` 检查就能看见这批导入带来的
    /// 别端交易，不会再补一条。
    ///
    /// 强度说明：这**不是**"别端那几笔一定已经到了"的保证 —— 标志位由本次启动**第一个**
    /// 成功的导入事件置位，而导入是分批的，那一批未必含目标记录。它只是把窗口从
    /// "生成早于全部导入"收窄到"生成早于包含目标记录的那一批"，剩余窗口仍由去重兜底。
    ///
    /// 超时（离线启动、未登录 iCloud、导入极慢）就放弃等待，调用方按原行为继续：
    /// 不能因为等不到导入就永远不生成周期账 —— 那种情况退回"照常生成 + 事后去重"。
    ///
    /// 「等到了没有」只写进日志：调用方两条路径行为完全一致，返回结果没人用，所以不返回。
    func waitForImportSinceLaunch(maxWait: TimeInterval = 15.0) async {
        guard cloudKitAvailable, !hasImportedSinceLaunch else { return }
        let start = Date.now
        while Date().timeIntervalSince(start) < maxWait {
            try? await Task.sleep(for: .milliseconds(500))
            if hasImportedSinceLaunch { return }
        }
        DiagnosticLog.log("CoreDataStack: no CloudKit import within \(maxWait)s, recurring generation proceeds without waiting")
    }

    // MARK: - CloudKit Sharing

    func createShareForLedger(id: UUID, name: String) async throws -> CKShare {
        DiagnosticLog.log("CoreDataStack: createShareForLedger id=\(id.uuidString.prefix(8)) name=\(name)")

        let context = container.viewContext
        let fetch = NSFetchRequest<Ledger>(entityName: "Ledger")
        fetch.predicate = NSPredicate(format: "id == %@", id as CVarArg)
        fetch.fetchLimit = 1

        let ledger: Ledger
        if let existing = try? context.fetch(fetch).first {
            DiagnosticLog.log("CoreDataStack: reusing existing ledger for share")
            ledger = existing
            ledger.name = name
        } else {
            DiagnosticLog.log("CoreDataStack: creating new ledger for share")
            ledger = Ledger(context: context)
            ledger.id = id
            ledger.name = name
            ledger.iconName = "house"
            ledger.typeRaw = "personal"
            ledger.defaultCurrencyCode = "CNY"
        }

        try context.save()
        DiagnosticLog.log("CoreDataStack: saved, calling share()")

        // The shared store must be loaded for CKShare creation to work.
        if sharedStore == nil {
            throw NSError(domain: "CoreDataStack", code: -4,
                userInfo: [NSLocalizedDescriptionKey: "共享存储未就绪（iCloud同步可能还在初始化），请稍后重试"])
        }

        // Standard approach: share only the root object.
        // NSPersistentCloudKitContainer automatically cascades to all related objects.
        // 30‑second timeout protects against the known container.share() hang (FB16908476).
        return try await withThrowingTaskGroup(of: CKShare.self) { group in
            group.addTask {
                try await withCheckedThrowingContinuation { continuation in
                    var resumed = false
                    self.container.share([ledger], to: nil) { _, share, _, error in
                        guard !resumed else { return }
                        resumed = true
                        if let error {
                            let nsError = error as NSError
                            DiagnosticLog.log("CoreDataStack: share failed domain=\(nsError.domain) code=\(nsError.code)")
                            continuation.resume(throwing: error)
                        } else if let share {
                            DiagnosticLog.log("CoreDataStack: share created recordID=\(share.recordID)")
                            continuation.resume(returning: share)
                        } else {
                            DiagnosticLog.log("CoreDataStack: share returned nil")
                            continuation.resume(throwing: NSError(domain: "CoreDataStack", code: -1,
                                userInfo: [NSLocalizedDescriptionKey: "share() returned nil"]))
                        }
                    }
                }
            }
            group.addTask {
                try await Task.sleep(for: .seconds(30))
                throw NSError(domain: "CoreDataStack", code: -2,
                    userInfo: [NSLocalizedDescriptionKey: "共享操作超时，请检查iCloud设置和网络连接后重试"])
            }
            let result = try await group.next()!
            group.cancelAll()
            return result
        }
    }

    func acceptShareInvitations(from metadata: CKShare.Metadata) async throws {
        guard let sharedStore = sharedStore else {
            throw NSError(domain: "CoreDataStack", code: -3,
                userInfo: [NSLocalizedDescriptionKey: "Shared store not loaded yet, retry later"])
        }
        DiagnosticLog.log("CoreDataStack: acceptShareInvitations begin")
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            container.acceptShareInvitations(from: [metadata], into: sharedStore) { acceptedShares, error in
                if let error {
                    DiagnosticLog.log("CoreDataStack: accept failed \(error.localizedDescription)")
                    continuation.resume(throwing: error)
                } else {
                    DiagnosticLog.log("CoreDataStack: accept succeeded count=\(acceptedShares?.count ?? 0)")
                    continuation.resume()
                }
            }
        }
    }

    /// Deploy CoreData schema to CloudKit Development environment.
    /// Call from Debug menu after model changes. Not suitable for app launch (watchdog risk).
    func initializeSchema() async throws {
        DiagnosticLog.log("CoreDataStack: initializeSchema begin")
        for attempt in 1...3 {
            do {
                try await container.initializeCloudKitSchema()
                DiagnosticLog.log("CoreDataStack: initializeSchema OK (attempt \(attempt))")
                return
            } catch {
                DiagnosticLog.log("CoreDataStack: initializeSchema attempt \(attempt)/3 FAIL: \(error.localizedDescription)")
                if attempt < 3 {
                    try? await Task.sleep(for: .seconds(3))
                }
            }
        }
        throw NSError(domain: "CoreDataStack", code: -5,
            userInfo: [NSLocalizedDescriptionKey: "Schema 部署失败，请稍后重试"])
    }

    func fetchSharedLedgerCount() throws -> Int {
        guard let sharedStore = sharedStore else { return 0 }
        let context = container.viewContext
        let fetch = NSFetchRequest<Ledger>(entityName: "Ledger")
        fetch.affectedStores = [sharedStore]
        let count = try context.count(for: fetch)
        DiagnosticLog.log("CoreDataStack: shared ledger count=\(count)")
        return count
    }

    /// Purge a specific shared zone after participant exits a share.
    /// Uses Apple's recommended `purgeObjectsAndRecordsInZone` API — safe to call
    /// after `cloudSharingControllerDidStopSharing` when CloudKit has finished
    /// processing the participant removal.
    func purgeSharedZone(zoneID: CKRecordZone.ID) {
        guard let store = sharedStore else {
            DiagnosticLog.log("CoreDataStack: purgeSharedZone skipped — no shared store")
            return
        }
        DiagnosticLog.log("CoreDataStack: purgeSharedZone begin zoneID=\(zoneID.zoneName)")
        container.purgeObjectsAndRecordsInZone(with: zoneID, in: store) { zoneID, error in
            if let error {
                DiagnosticLog.log("CoreDataStack: purgeSharedZone FAILED \(error.localizedDescription)")
            } else {
                DiagnosticLog.log("CoreDataStack: purgeSharedZone OK zoneID=\(zoneID?.zoneName ?? "nil")")
            }
        }
    }

    /// Destroy and recreate the shared store — safety net for stale share zones
    /// that survived normal purge, called at join time before accepting a new share.
    func resetSharedStore() async throws {
        let coordinator = container.persistentStoreCoordinator
        if let old = sharedStore {
            try coordinator.remove(old)
            DiagnosticLog.log("CoreDataStack: removed shared store from coordinator")
        }
        // Delete SQLite + WAL + SHM files
        let fm = FileManager.default
        for ext in ["", "-wal", "-shm"] {
            let url = URL(fileURLWithPath: sharedURL.path + ext)
            if fm.fileExists(atPath: url.path) {
                try fm.removeItem(at: url)
                DiagnosticLog.log("CoreDataStack: deleted \(url.lastPathComponent)")
            }
        }
        // Re-add a fresh shared store
        let desc = NSPersistentStoreDescription(url: sharedURL)
        desc.configuration = "Shared"
        let options = NSPersistentCloudKitContainerOptions(containerIdentifier: CloudKitConfig.containerIdentifier)
        options.databaseScope = .shared
        desc.cloudKitContainerOptions = options
        // 与 `init` 里的共享 store 描述保持一致：少了这一行，重置共享 store 之后
        // 该 store 就再也不投递变更通知了（选项是 per-store，且必须在打开 store 之前设好）。
        desc.setOption(true as NSNumber, forKey: NSPersistentStoreRemoteChangeNotificationPostOptionKey)
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            coordinator.addPersistentStore(with: desc) { _, error in
                if let error { cont.resume(throwing: error) }
                else { cont.resume() }
            }
        }
        DiagnosticLog.log("CoreDataStack: shared store recreated")
    }
}

/// Flatten a category hierarchy (parent + children) into a flat array for CKShare
func flattenCategories(_ categories: Set<Category>) -> [Category] {
    var result: [Category] = []
    for c in categories {
        result.append(c)
        if let children = c.children {
            result.append(contentsOf: flattenCategories(children))
        }
    }
    return result
}

/// Map NSPersistentCloudKitContainer.EventType rawValue to a readable name
private func eventTypeName(_ raw: Int) -> String {
    switch raw {
    case 0: return "setup"
    case 1: return "import"
    case 2: return "export"
    default: return "type\(raw)"
    }
}
