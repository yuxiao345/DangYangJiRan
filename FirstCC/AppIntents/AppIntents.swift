import AppIntents
import CoreData

// P0：普通 App Intents（快捷指令 / Spotlight / 经典 Siri 短语）。
// 不包含 iOS 27.3 的 Siri AI 预览能力。
//
// 冷启动约定：系统为 Intent 后台拉起 App 时，SwiftUI 场景可能不渲染，
// 所以这里一律先 `await AppContainer.bootstrapForIntent()`，不依赖 `.task`。

// MARK: - AppEntity Conformance

// MARK: Ledger

struct LedgerEntity: AppEntity {
    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "账本")

    let id: UUID
    let name: String

    static var defaultQuery = LedgerEntityQuery()

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }
}

struct LedgerEntityQuery: EntityStringQuery {
    func entities(for identifiers: [UUID]) async throws -> [LedgerEntity] {
        let container = await AppContainer.bootstrapForIntent()
        return await Self.fetch(
            container: container,
            predicate: NSPredicate(format: "id IN %@", identifiers),
            limit: 0
        )
    }

    func entities(matching string: String) async throws -> [LedgerEntity] {
        let container = await AppContainer.bootstrapForIntent()
        return await Self.fetch(
            container: container,
            predicate: NSPredicate(format: "name CONTAINS[cd] %@", string),
            limit: 10
        )
    }

    func suggestedEntities() async throws -> [LedgerEntity] {
        let container = await AppContainer.bootstrapForIntent()
        return await Self.fetch(container: container, predicate: nil, limit: 10)
    }

    @MainActor
    private static func fetch(
        container: AppContainer,
        predicate: NSPredicate?,
        limit: Int
    ) -> [LedgerEntity] {
        let request = NSFetchRequest<Ledger>(entityName: "Ledger")
        request.predicate = predicate
        request.sortDescriptors = [NSSortDescriptor(key: "createdAt", ascending: true)]
        if limit > 0 { request.fetchLimit = limit }
        let results = (try? container.viewContext.fetch(request)) ?? []
        return results.map { LedgerEntity(id: $0.id, name: $0.name) }
    }
}

// MARK: Account

struct AccountEntity: AppEntity {
    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "账户")

    let id: UUID
    let name: String
    let accountType: String

    static var defaultQuery = AccountEntityQuery()

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(accountType)")
    }
}

struct AccountEntityQuery: EntityStringQuery {
    func entities(for identifiers: [UUID]) async throws -> [AccountEntity] {
        let container = await AppContainer.bootstrapForIntent()
        return await Self.fetch(
            container: container,
            predicate: NSPredicate(format: "id IN %@ AND isArchived == NO", identifiers),
            limit: 0
        )
    }

    func entities(matching string: String) async throws -> [AccountEntity] {
        let container = await AppContainer.bootstrapForIntent()
        return await Self.fetch(
            container: container,
            predicate: NSPredicate(
                format: "isArchived == NO AND name CONTAINS[cd] %@",
                string
            ),
            limit: 10
        )
    }

    func suggestedEntities() async throws -> [AccountEntity] {
        let container = await AppContainer.bootstrapForIntent()
        return await Self.fetch(
            container: container,
            predicate: NSPredicate(format: "isArchived == NO"),
            limit: 10
        )
    }

    @MainActor
    private static func fetch(
        container: AppContainer,
        predicate: NSPredicate?,
        limit: Int
    ) -> [AccountEntity] {
        let request = NSFetchRequest<Account>(entityName: "Account")
        request.predicate = predicate
        request.sortDescriptors = [NSSortDescriptor(key: "sortOrder", ascending: true)]
        if limit > 0 { request.fetchLimit = limit }
        let results = (try? container.viewContext.fetch(request)) ?? []
        return results.map {
            AccountEntity(id: $0.id, name: $0.name, accountType: $0.typeDisplayName)
        }
    }
}

// MARK: Category

struct CategoryEntity: AppEntity {
    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "分类")

    let id: UUID
    let name: String
    let iconName: String

    static var defaultQuery = CategoryEntityQuery()

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", image: .init(systemName: iconName))
    }
}

struct CategoryEntityQuery: EntityStringQuery {
    func entities(for identifiers: [UUID]) async throws -> [CategoryEntity] {
        let container = await AppContainer.bootstrapForIntent()
        return await Self.fetch(
            container: container,
            predicate: NSPredicate(format: "id IN %@ AND isHidden == NO", identifiers),
            limit: 0
        )
    }

    func entities(matching string: String) async throws -> [CategoryEntity] {
        let container = await AppContainer.bootstrapForIntent()
        return await Self.fetch(
            container: container,
            predicate: NSPredicate(
                format: "isHidden == NO AND name CONTAINS[cd] %@",
                string
            ),
            limit: 20
        )
    }

    func suggestedEntities() async throws -> [CategoryEntity] {
        let container = await AppContainer.bootstrapForIntent()
        return await Self.fetch(
            container: container,
            predicate: NSPredicate(format: "isHidden == NO"),
            limit: 20
        )
    }

    @MainActor
    private static func fetch(
        container: AppContainer,
        predicate: NSPredicate?,
        limit: Int
    ) -> [CategoryEntity] {
        let request = NSFetchRequest<Category>(entityName: "Category")
        request.predicate = predicate
        request.sortDescriptors = [NSSortDescriptor(key: "sortOrder", ascending: true)]
        if limit > 0 { request.fetchLimit = limit }
        let results = (try? container.viewContext.fetch(request)) ?? []
        return results.map { CategoryEntity(id: $0.id, name: $0.name, iconName: $0.iconName) }
    }
}

// MARK: Member

struct MemberEntity: AppEntity {
    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "成员")

    let id: UUID
    let name: String

    static var defaultQuery = MemberEntityQuery()

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }
}

struct MemberEntityQuery: EntityStringQuery {
    func entities(for identifiers: [UUID]) async throws -> [MemberEntity] {
        let container = await AppContainer.bootstrapForIntent()
        return await Self.fetch(
            container: container,
            predicate: NSPredicate(format: "id IN %@ AND isActive == YES", identifiers),
            limit: 0
        )
    }

    func entities(matching string: String) async throws -> [MemberEntity] {
        let container = await AppContainer.bootstrapForIntent()
        return await Self.fetch(
            container: container,
            predicate: NSPredicate(
                format: "isActive == YES AND name CONTAINS[cd] %@",
                string
            ),
            limit: 20
        )
    }

    func suggestedEntities() async throws -> [MemberEntity] {
        let container = await AppContainer.bootstrapForIntent()
        return await Self.fetch(
            container: container,
            predicate: NSPredicate(format: "isActive == YES"),
            limit: 20
        )
    }

    @MainActor
    private static func fetch(
        container: AppContainer,
        predicate: NSPredicate?,
        limit: Int
    ) -> [MemberEntity] {
        let request = NSFetchRequest<Member>(entityName: "Member")
        request.predicate = predicate
        request.sortDescriptors = [NSSortDescriptor(key: "sortOrder", ascending: true)]
        if limit > 0 { request.fetchLimit = limit }
        let results = (try? container.viewContext.fetch(request)) ?? []
        return results.map { MemberEntity(id: $0.id, name: $0.name) }
    }
}

// MARK: Merchant

struct MerchantEntity: AppEntity {
    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "商户")

    let id: UUID
    let name: String

    static var defaultQuery = MerchantEntityQuery()

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }
}

struct MerchantEntityQuery: EntityStringQuery {
    func entities(for identifiers: [UUID]) async throws -> [MerchantEntity] {
        let container = await AppContainer.bootstrapForIntent()
        return await Self.fetch(
            container: container,
            predicate: NSPredicate(format: "id IN %@ AND isActive == YES", identifiers),
            limit: 0
        )
    }

    func entities(matching string: String) async throws -> [MerchantEntity] {
        let container = await AppContainer.bootstrapForIntent()
        return await Self.fetch(
            container: container,
            predicate: NSPredicate(
                format: "isActive == YES AND name CONTAINS[cd] %@",
                string
            ),
            limit: 20
        )
    }

    func suggestedEntities() async throws -> [MerchantEntity] {
        let container = await AppContainer.bootstrapForIntent()
        return await Self.fetch(
            container: container,
            predicate: NSPredicate(format: "isActive == YES"),
            limit: 20
        )
    }

    @MainActor
    private static func fetch(
        container: AppContainer,
        predicate: NSPredicate?,
        limit: Int
    ) -> [MerchantEntity] {
        let request = NSFetchRequest<Merchant>(entityName: "Merchant")
        request.predicate = predicate
        request.sortDescriptors = [NSSortDescriptor(key: "sortOrder", ascending: true)]
        if limit > 0 { request.fetchLimit = limit }
        let results = (try? container.viewContext.fetch(request)) ?? []
        return results.map { MerchantEntity(id: $0.id, name: $0.name) }
    }
}

// MARK: Project

struct ProjectEntity: AppEntity {
    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "项目")

    let id: UUID
    let name: String

    static var defaultQuery = ProjectEntityQuery()

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }
}

struct ProjectEntityQuery: EntityStringQuery {
    func entities(for identifiers: [UUID]) async throws -> [ProjectEntity] {
        let container = await AppContainer.bootstrapForIntent()
        return await Self.fetch(
            container: container,
            predicate: NSPredicate(format: "id IN %@ AND isActive == YES", identifiers),
            limit: 0
        )
    }

    func entities(matching string: String) async throws -> [ProjectEntity] {
        let container = await AppContainer.bootstrapForIntent()
        return await Self.fetch(
            container: container,
            predicate: NSPredicate(
                format: "isActive == YES AND name CONTAINS[cd] %@",
                string
            ),
            limit: 20
        )
    }

    func suggestedEntities() async throws -> [ProjectEntity] {
        let container = await AppContainer.bootstrapForIntent()
        return await Self.fetch(
            container: container,
            predicate: NSPredicate(format: "isActive == YES"),
            limit: 20
        )
    }

    @MainActor
    private static func fetch(
        container: AppContainer,
        predicate: NSPredicate?,
        limit: Int
    ) -> [ProjectEntity] {
        let request = NSFetchRequest<Project>(entityName: "Project")
        request.predicate = predicate
        request.sortDescriptors = [NSSortDescriptor(key: "sortOrder", ascending: true)]
        if limit > 0 { request.fetchLimit = limit }
        let results = (try? container.viewContext.fetch(request)) ?? []
        return results.map { ProjectEntity(id: $0.id, name: $0.name) }
    }
}

// MARK: Transaction (Read-only)

struct TransactionEntity: AppEntity {
    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "交易")

    let id: UUID
    let amount: Decimal
    let date: Date
    let type: String
    let note: String?

    static var defaultQuery = TransactionEntityQuery()

    var displayRepresentation: DisplayRepresentation {
        let sign = amount < 0 ? "-" : "+"
        let absAmountText = abs(amount).formatted(.number.precision(.fractionLength(2)))
        return DisplayRepresentation(
            title: "\(type) \(sign)\(absAmountText)",
            subtitle: "\(note ?? "")"
        )
    }
}

struct TransactionEntityQuery: EntityStringQuery {
    func entities(for identifiers: [UUID]) async throws -> [TransactionEntity] {
        let container = await AppContainer.bootstrapForIntent()
        return await MainActor.run {
            let context = container.viewContext
            let request = NSFetchRequest<Transaction>(entityName: "Transaction")
            request.predicate = NSPredicate(format: "id IN %@", identifiers)
            let results = (try? context.fetch(request)) ?? []
            return results.map(TransactionEntity.init)
        }
    }

    func entities(matching string: String) async throws -> [TransactionEntity] {
        // 交易没有可读名称，不支持按名称搜索；按备注做个兜底匹配。
        let container = await AppContainer.bootstrapForIntent()
        return await MainActor.run {
            let context = container.viewContext
            let request = NSFetchRequest<Transaction>(entityName: "Transaction")
            request.predicate = NSPredicate(format: "note CONTAINS[cd] %@", string)
            request.sortDescriptors = [NSSortDescriptor(key: "date", ascending: false)]
            request.fetchLimit = 20
            let results = (try? context.fetch(request)) ?? []
            return results.map(TransactionEntity.init)
        }
    }

    func suggestedEntities() async throws -> [TransactionEntity] {
        // 交易通常按 ID 查，不做建议列表。
        return []
    }
}

private extension TransactionEntity {
    init(_ transaction: Transaction) {
        self.init(
            id: transaction.id,
            amount: transaction.amount,
            date: transaction.date,
            type: transaction.type == .expense ? String(localized: "支出") : String(localized: "收入"),
            note: transaction.note
        )
    }
}

// MARK: - Intents

struct AddExpenseIntent: AppIntent {
    static var title: LocalizedStringResource = "记一笔支出"
    static var description = IntentDescription("在钱伲中记录一笔支出")

    @Parameter(title: "金额")
    var amount: Double

    @Parameter(title: "账户")
    var account: AccountEntity

    @Parameter(title: "分类")
    var category: CategoryEntity?

    @Parameter(title: "成员")
    var member: MemberEntity?

    @Parameter(title: "商户")
    var merchant: MerchantEntity?

    @Parameter(title: "项目")
    var project: ProjectEntity?

    @Parameter(title: "备注")
    var note: String?

    @Parameter(title: "日期", default: Date())
    var date: Date

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let container = await AppContainer.bootstrapForIntent()
        return try await Self.handle(
            container: container,
            amount: amount,
            account: account,
            category: category,
            member: member,
            merchant: merchant,
            project: project,
            note: note,
            date: date
        )
    }

    @MainActor
    private static func handle(
        container: AppContainer,
        amount: Double,
        account: AccountEntity,
        category: CategoryEntity?,
        member: MemberEntity?,
        merchant: MerchantEntity?,
        project: ProjectEntity?,
        note: String?,
        date: Date
    ) throws -> some IntentResult & ProvidesDialog {
        guard let ledger = container.currentLedger else {
            return .result(dialog: IntentDialog(stringLiteral: String(localized: "没有打开的账本，请先在钱伲中打开一个账本")))
        }

        let context = container.viewContext
        let accountObject = try resolve(Account.self, id: account.id, context: context, error: .accountNotFound)
        let categoryObject = try resolveOptional(Category.self, id: category?.id, context: context, error: .categoryNotFound)
        let memberObject = try resolveOptional(Member.self, id: member?.id, context: context, error: .memberNotFound)
        let merchantObject = try resolveOptional(Merchant.self, id: merchant?.id, context: context, error: .merchantNotFound)
        let projectObject = try resolveOptional(Project.self, id: project?.id, context: context, error: .projectNotFound)

        let decimalAmount = Decimal(amount)
        let transaction = Transaction(
            type: .expense,
            amount: -abs(decimalAmount),
            currencyCode: ledger.defaultCurrencyCode,
            note: note,
            date: date,
            account: accountObject,
            category: categoryObject,
            member: memberObject,
            merchant: merchantObject,
            project: projectObject,
            context: context
        )

        try container.transactionService.createTransaction(transaction, ledger: ledger, context: context)

        let amountText = CurrencyFormatter.formatAdaptive(amount: abs(decimalAmount), currencyCode: ledger.defaultCurrencyCode)
        return .result(dialog: IntentDialog(stringLiteral: String(localized: "已记录 \(amountText) 元支出")))
    }

    @MainActor
    private static func resolve<T: NSManagedObject>(
        _ type: T.Type,
        id: UUID,
        context: NSManagedObjectContext,
        error: IntentError
    ) throws -> T {
        let request = NSFetchRequest<T>(entityName: String(describing: T.self))
        request.predicate = NSPredicate(format: "id == %@", id as CVarArg)
        request.fetchLimit = 1
        guard let object = try context.fetch(request).first else { throw error }
        return object
    }

    @MainActor
    private static func resolveOptional<T: NSManagedObject>(
        _ type: T.Type,
        id: UUID?,
        context: NSManagedObjectContext,
        error: IntentError
    ) throws -> T? {
        guard let id else { return nil }
        return try resolve(type, id: id, context: context, error: error)
    }
}

enum IntentError: Swift.Error, CustomLocalizedStringResourceConvertible {
    case accountNotFound
    case categoryNotFound
    case memberNotFound
    case merchantNotFound
    case projectNotFound

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .accountNotFound: return "账户不存在"
        case .categoryNotFound: return "分类不存在"
        case .memberNotFound: return "成员不存在"
        case .merchantNotFound: return "商户不存在"
        case .projectNotFound: return "项目不存在"
        }
    }
}

struct QuerySpendingIntent: AppIntent {
    static var title: LocalizedStringResource = "查询支出"
    static var description = IntentDescription("查询指定时间范围内的支出总额")

    @Parameter(title: "开始日期")
    var startDate: Date?

    @Parameter(title: "结束日期")
    var endDate: Date?

    @Parameter(title: "分类")
    var category: CategoryEntity?

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let container = await AppContainer.bootstrapForIntent()
        return await Self.handle(
            container: container,
            startDate: startDate,
            endDate: endDate,
            category: category
        )
    }

    @MainActor
    private static func handle(
        container: AppContainer,
        startDate: Date?,
        endDate: Date?,
        category: CategoryEntity?
    ) -> some IntentResult & ProvidesDialog {
        guard let ledger = container.currentLedger else {
            return .result(dialog: IntentDialog(stringLiteral: String(localized: "没有打开的账本，请先在钱伲中打开一个账本")))
        }

        let context = container.viewContext
        let (range, dateDescription) = resolveDateRange(startDate: startDate, endDate: endDate)

        if let category {
            let books = (ledger.budgetBooks ?? []).filter(\.isActive)
            guard let book = books.first else {
                return .result(dialog: IntentDialog(stringLiteral: String(localized: "没有进行中的预算")))
            }
            let spending = container.budgetService.categorySpending(
                in: range,
                for: book,
                context: context
            )
            let total = spending[category.id] ?? 0
            let totalText = CurrencyFormatter.formatAdaptive(amount: total, currencyCode: ledger.defaultCurrencyCode)
            return .result(dialog: IntentDialog(stringLiteral: String(localized: "\(dateDescription)，分类「\(category.name)」支出 \(totalText) 元")))
        }

        let total = container.budgetService.totalExpense(in: range, ledger: ledger, context: context)
        let totalText = CurrencyFormatter.formatAdaptive(amount: total, currencyCode: ledger.defaultCurrencyCode)
        return .result(dialog: IntentDialog(stringLiteral: String(localized: "\(dateDescription)，总支出 \(totalText) 元")))
    }

    @MainActor
    private static func resolveDateRange(
        startDate: Date?,
        endDate: Date?
    ) -> (ClosedRange<Date>, String) {
        if let start = startDate, let end = endDate {
            let lower = min(start, end)
            let upper = max(start, end)
            let desc = "\(lower.formatted(date: .abbreviated, time: .omitted)) – \(upper.formatted(date: .abbreviated, time: .omitted))"
            return (lower...upper, desc)
        }

        let calendar = Calendar.current
        let now = Date.now
        let startOfMonth = calendar.date(from: calendar.dateComponents([.year, .month], from: now)) ?? now
        let nextMonth = calendar.date(byAdding: .month, value: 1, to: startOfMonth) ?? now
        let endOfMonth = calendar.date(byAdding: .day, value: -1, to: nextMonth) ?? now
        return (startOfMonth...endOfMonth, String(localized: "本月"))
    }
}

struct QueryOverspentIntent: AppIntent {
    static var title: LocalizedStringResource = "查询超支项目"
    static var description = IntentDescription("查询本月或本预算周期内哪些分类超支了")

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let container = await AppContainer.bootstrapForIntent()
        return await Self.handle(container: container)
    }

    @MainActor
    private static func handle(container: AppContainer) -> some IntentResult & ProvidesDialog {
        guard let ledger = container.currentLedger else {
            return .result(dialog: IntentDialog(stringLiteral: String(localized: "没有打开的账本，请先在钱伲中打开一个账本")))
        }

        let context = container.viewContext

        let books: [BudgetBook]
        do {
            books = try container.budgetService.fetchBooks(for: ledger, context: context)
        } catch {
            return .result(dialog: IntentDialog(stringLiteral: String(localized: "读取预算数据失败")))
        }

        var overspent: [(categoryName: String, spent: Decimal, budget: Decimal)] = []

        for book in books where book.isActive {
            let items = (try? container.budgetService.fetchItems(for: book, context: context)) ?? []
            for item in items where item.isActive {
                let spent = container.budgetService.currentPeriodSpending(for: item, context: context)
                let budget = item.amount
                if budget > 0 && spent > budget {
                    overspent.append((
                        categoryName: item.category?.name ?? String(localized: "未分类"),
                        spent: spent,
                        budget: budget
                    ))
                }
            }
        }

        if overspent.isEmpty {
            return .result(dialog: IntentDialog(stringLiteral: String(localized: "本月没有分类超支，继续保持！")))
        }

        let lines = overspent.map { item in
            let spentText = CurrencyFormatter.formatAdaptive(amount: item.spent, currencyCode: ledger.defaultCurrencyCode)
            let budgetText = CurrencyFormatter.formatAdaptive(amount: item.budget, currencyCode: ledger.defaultCurrencyCode)
            return String(localized: "\(item.categoryName) 已花 \(spentText) 元，预算 \(budgetText) 元")
        }
        let dialog = String(localized: "以下分类已超支：") + lines.joined(separator: "；")
        return .result(dialog: IntentDialog(stringLiteral: dialog))
    }
}

// MARK: - AppShortcuts

struct QianeyShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: AddExpenseIntent(),
            phrases: [
                "记一笔 \(.applicationName) 支出",
                "在 \(.applicationName) 记一笔支出",
                "用 \(.applicationName) 记一笔"
            ],
            shortTitle: "记支出",
            systemImageName: "arrow.up.circle"
        )
        AppShortcut(
            intent: QuerySpendingIntent(),
            phrases: [
                "在 \(.applicationName) 查支出",
                "\(.applicationName) 本月花了多少"
            ],
            shortTitle: "查支出",
            systemImageName: "chart.pie"
        )
        AppShortcut(
            intent: QueryOverspentIntent(),
            phrases: [
                "\(.applicationName) 哪些超支了",
                "查 \(.applicationName) 超支"
            ],
            shortTitle: "查超支",
            systemImageName: "exclamationmark.triangle"
        )
    }
}
