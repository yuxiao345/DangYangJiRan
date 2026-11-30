import XCTest
@preconcurrency import CoreData
@testable import 钱伲

/// P0 冒烟测试：不经过系统 Siri / 快捷指令，直接走 Intent 的记账逻辑。
///
/// 测试宿主里 `CoreDataStack.isUITestMode == true`，所以 bootstrap 出来的是
/// in-memory store，不会碰真实库。
final class AppIntentP0Tests: XCTestCase {

    /// 冷启动路径：一个尚未加载 store 的容器，经 bootstrapForIntent 后应能拿到默认账本。
    @MainActor
    func test_bootstrapForIntent_fromFreshContainer_loadsStoresAndLedger() async throws {
        _ = AppContainer() // 覆盖 shared，得到一个未加载 store 的全新容器
        let container = await AppContainer.bootstrapForIntent()

        XCTAssertTrue(container === AppContainer.shared)
        XCTAssertNotNil(container.currentLedger, "bootstrap 后应配置默认账本")
    }

    @MainActor
    func test_addExpenseIntent_writesNegativeTransactionToCurrentLedger() async throws {
        let container = await AppContainer.bootstrapForIntent()
        let context = container.viewContext

        let ledger = try XCTUnwrap(container.currentLedger, "bootstrap 后应有默认账本")

        let accountRequest = NSFetchRequest<钱伲.Account>(entityName: "Account")
        accountRequest.fetchLimit = 1
        let account = try XCTUnwrap(try context.fetch(accountRequest).first, "应有默认账户")

        let categoryRequest = NSFetchRequest<钱伲.Category>(entityName: "Category")
        categoryRequest.fetchLimit = 1
        let category = try XCTUnwrap(try context.fetch(categoryRequest).first, "应有默认分类")

        let note = "intent-p0-\(UUID().uuidString)"
        let intent = AddExpenseIntent()
        intent.amount = 12.5
        intent.account = AccountEntity(
            id: account.id,
            name: account.name,
            accountType: account.typeDisplayName
        )
        intent.category = CategoryEntity(
            id: category.id,
            name: category.name,
            iconName: category.iconName
        )
        intent.note = note
        intent.date = Date()

        _ = try await intent.perform()

        let request = NSFetchRequest<钱伲.Transaction>(entityName: "Transaction")
        request.predicate = NSPredicate(format: "note == %@", note)
        let results = try context.fetch(request)

        XCTAssertEqual(results.count, 1, "应写入一笔交易")
        let transaction = try XCTUnwrap(results.first)
        XCTAssertEqual(transaction.amount, Decimal(string: "-12.5"))
        XCTAssertEqual(transaction.ledger, ledger)
        XCTAssertEqual(transaction.account, account)
        XCTAssertEqual(transaction.category, category)
        XCTAssertEqual(transaction.type, .expense)
    }
}
