import Foundation
@preconcurrency import CoreData

struct TransactionServiceImpl: TransactionServiceProtocol {
    func createTransaction(_ transaction: Transaction, ledger: Ledger, context: NSManagedObjectContext) throws {
        transaction.ledger = ledger
        try context.save()
        NotificationCenter.default.post(name: .transactionDidChange, object: nil)
    }

    func createTransfer(
        from sourceAccount: Account,
        to destAccount: Account,
        amount: Decimal,
        destAmount: Decimal? = nil,
        date: Date,
        note: String?,
        ledger: Ledger,
        context: NSManagedObjectContext
    ) throws -> (Transaction, Transaction) {
        let groupID = UUID()
        let absSourceAmount = abs(amount)
        let absDestAmount = destAmount.map { abs($0) } ?? absSourceAmount
        let sourceCurrency = sourceAccount.effectiveCurrencyCode
        let destCurrency = destAccount.effectiveCurrencyCode

        let outflow = Transaction(
            type: .transfer,
            amount: -absSourceAmount,
            currencyCode: sourceCurrency,
            note: note,
            date: date,
            transferGroupId: groupID,
            account: sourceAccount,
            toAccount: destAccount,
            context: context
        )
        outflow.ledger = ledger

        let inflow = Transaction(
            type: .transfer,
            amount: absDestAmount,
            currencyCode: destCurrency,
            note: note,
            date: date,
            transferGroupId: groupID,
            account: destAccount,
            toAccount: sourceAccount,
            context: context
        )
        inflow.ledger = ledger

        try context.save()
        NotificationCenter.default.post(name: .transactionDidChange, object: nil)
        return (outflow, inflow)
    }

    func updateTransferCounterpart(
        for transaction: Transaction,
        from sourceAccount: Account,
        to destAccount: Account,
        amount: Decimal,
        destAmount: Decimal?,
        exchangeRate: Decimal?,
        date: Date,
        note: String?,
        ledger: Ledger,
        context: NSManagedObjectContext
    ) throws {
        let groupID: UUID
        if let existing = transaction.transferGroupId {
            groupID = existing
        } else {
            groupID = UUID()
            transaction.transferGroupId = groupID
        }

        // 主腿（转出）：负金额、源币种。调用方负责类型/账户的合法性。
        transaction.type = .transfer
        transaction.account = sourceAccount
        transaction.toAccount = destAccount
        transaction.amount = -abs(amount)
        transaction.date = date
        transaction.note = note
        transaction.transferGroupId = groupID
        transaction.ledger = ledger
        transaction.isSplitParent = false
        transaction.category = nil
        transaction.member = nil
        transaction.merchant = nil
        transaction.project = nil
        transaction.reimbursementStatus = .none
        transaction.reimbursedById = nil
        transaction.lendingDirection = nil
        transaction.lendingStatus = .none
        transaction.settledByLendingTransactionId = nil
        transaction.settledAmount = nil
        transaction.modifiedAt = Date.now
        applyCurrency(
            to: transaction,
            currencyCode: sourceAccount.effectiveCurrencyCode,
            exchangeRate: exchangeRate,
            ledgerCurrencyCode: ledger.defaultCurrencyCode
        )

        // 对侧腿（转入）：正金额、目标币种；跨币种用 destAmount，同币种用 amount。
        let request = NSFetchRequest<Transaction>(entityName: "Transaction")
        request.predicate = NSPredicate(
            format: "transferGroupId == %@ AND id != %@",
            groupID as CVarArg, transaction.id as CVarArg
        )
        request.fetchLimit = 1
        let counterpart: Transaction
        if let existing = try context.fetch(request).first {
            counterpart = existing
        } else {
            counterpart = Transaction(type: .transfer, amount: 0, context: context)
        }

        counterpart.type = .transfer
        counterpart.account = destAccount
        counterpart.toAccount = sourceAccount
        counterpart.amount = abs(destAmount ?? amount)
        counterpart.date = date
        counterpart.note = note
        counterpart.transferGroupId = groupID
        counterpart.ledger = ledger
        counterpart.isSplitParent = false
        counterpart.category = nil
        counterpart.member = nil
        counterpart.merchant = nil
        counterpart.project = nil
        counterpart.reimbursementStatus = .none
        counterpart.reimbursedById = nil
        counterpart.lendingDirection = nil
        counterpart.lendingStatus = .none
        counterpart.settledByLendingTransactionId = nil
        counterpart.settledAmount = nil
        counterpart.modifiedAt = Date.now
        // 对侧腿的 convertedAmount 没有可靠汇率来源，保持与 createTransfer 一致：
        // 以自身币种金额作为账本金额（exchangeRate=0 → convertedAmount=nil）。
        applyCurrency(
            to: counterpart,
            currencyCode: destAccount.effectiveCurrencyCode,
            exchangeRate: nil,
            ledgerCurrencyCode: ledger.defaultCurrencyCode
        )

        try context.save()
        NotificationCenter.default.post(name: .transactionDidChange, object: nil)
    }

    func removeTransferCounterpart(for transaction: Transaction, context: NSManagedObjectContext) throws {
        guard let groupID = transaction.transferGroupId else { return }
        let request = NSFetchRequest<Transaction>(entityName: "Transaction")
        request.predicate = NSPredicate(
            format: "transferGroupId == %@ AND id != %@",
            groupID as CVarArg, transaction.id as CVarArg
        )
        if let counterpart = try context.fetch(request).first {
            context.delete(counterpart)
        }
        transaction.transferGroupId = nil
        transaction.toAccount = nil
        transaction.modifiedAt = Date.now
        try context.save()
        NotificationCenter.default.post(name: .transactionDidChange, object: nil)
    }

    func createRefund(
        for original: Transaction,
        amount: Decimal,
        date: Date?,
        context: NSManagedObjectContext
    ) throws -> Transaction {
        // 原交易账户被删除（Nullify）后，退款会复制出无账户记录；这里直接拒绝。
        guard original.account != nil else {
            throw TransactionError.missingAccountForRefund
        }
        let absAmount = abs(amount)
        // 累计退款校验：本次 + 已退总额 ≤ 原交易 abs(金额)
        // 防止多笔退款累计超过原交易（导致余额异常、净支出变负）
        let remaining = remainingRefundable(for: original, context: context)
        guard absAmount <= remaining else {
            throw TransactionError.refundExceedsRemaining(remaining: remaining, currencyCode: original.currencyCode)
        }
        let signedAmount: Decimal = original.type == .expense ? absAmount : -absAmount
        let refundDate = date ?? Date()
        let refund = Transaction(
            type: original.type,
            amount: signedAmount,
            currencyCode: original.currencyCode,
            exchangeRate: original.exchangeRateValue,
            convertedAmount: original.amount != 0 ? original.convertedAmount.map { $0 / original.amount * signedAmount } : nil,
            note: "退款: \(original.note ?? "")",
            date: refundDate,
            refundGroupId: original.id,
            refundAmount: amount,
            account: original.account,
            category: original.category,
            member: original.member,
            merchant: original.merchant,
            project: original.project,
            context: context
        )
        refund.ledger = original.ledger
        try context.save()
        NotificationCenter.default.post(name: .transactionDidChange, object: nil)
        return refund
    }

    /// 累加原交易已有退款总额（refundAmount 字段优先，缺失则用 abs(amount)）
    /// 用于 createRefund 累计校验和 UI 显示"剩余可退"
    func existingRefundTotal(for original: Transaction, context: NSManagedObjectContext) -> Decimal {
        let request = NSFetchRequest<Transaction>(entityName: "Transaction")
        request.predicate = NSPredicate(format: "refundGroupId == %@", original.id as CVarArg)
        let refunds = (try? context.fetch(request)) ?? []
        return refunds.reduce(Decimal(0)) { $0 + ($1.refundAmount ?? abs($1.amount)) }
    }

    /// 剩余可退金额 = max(0, 原交易 abs(金额) - 已退累计)。累计退款校验的唯一真相来源。
    func remainingRefundable(for original: Transaction, context: NSManagedObjectContext) -> Decimal {
        max(0, abs(original.amount) - existingRefundTotal(for: original, context: context))
    }

    func fetchTransactions(
        for ledger: Ledger,
        context: NSManagedObjectContext,
        filters: TransactionFilters? = nil
    ) throws -> [Transaction] {
        let ledgerID = ledger.id
        let request = NSFetchRequest<Transaction>(entityName: "Transaction")

        // 将日期/类型过滤推到 SQLite 层，减少内存加载
        var preds: [NSPredicate] = [
            NSPredicate(format: "ledger.id == %@ AND parentTransaction == nil", ledgerID as CVarArg)
        ]
        if let range = filters?.dateRange {
            preds.append(NSPredicate(format: "date >= %@ AND date < %@", range.lowerBound as NSDate, range.upperBound as NSDate))
        }
        if let type = filters?.type {
            preds.append(NSPredicate(format: "typeRaw == %@", type.rawValue))
        }
        if let ids = filters?.categoryIDs, !ids.isEmpty {
            var expandedIDs = ids
            // 展开父分类以包含所有子分类交易
            let catRequest = NSFetchRequest<Category>(entityName: "Category")
            catRequest.predicate = NSPredicate(format: "id IN %@", Array(ids) as NSArray)
            let categories = try context.fetch(catRequest)
            for cat in categories {
                expandedIDs.formUnion(cat.allDescendantIDs)
            }
            preds.append(Self.selfOrSplitChildPredicate(keyPath: "category.id", ids: expandedIDs))
        }
        if let ids = filters?.memberIDs, !ids.isEmpty {
            preds.append(Self.selfOrSplitChildPredicate(keyPath: "member.id", ids: ids))
        }
        if let ids = filters?.projectIDs, !ids.isEmpty {
            preds.append(Self.selfOrSplitChildPredicate(keyPath: "project.id", ids: ids))
        }
        if let ids = filters?.merchantIDs, !ids.isEmpty {
            preds.append(Self.selfOrSplitChildPredicate(keyPath: "merchant.id", ids: ids))
        }
        request.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: preds)
        request.sortDescriptors = [NSSortDescriptor(key: "date", ascending: false)]
        let results = try context.fetch(request)

        guard let filters = filters else { return results }

        // 金额范围 + 关键字过滤仍在内存中进行（多字段 OR 查询在 CoreData 层效率不高）
        return results.filter { t in
            if let amountRange = filters.amountRange {
                guard amountRange.contains(abs(t.amount)) else { return false }
            }
            if let keyword = filters.keyword, !keyword.isEmpty {
                let tokens = keyword.lowercased().split(separator: " ").map(String.init)
                guard !tokens.isEmpty else { return true }
                let lcNote = t.note?.lowercased()
                let lcTags = t.tags.map { $0.lowercased() }
                guard tokens.allSatisfy({ token in
                    if lcNote?.contains(token) == true { return true }
                    if lcTags.contains(where: { $0.contains(token) }) { return true }
                    if let name = t.merchant?.name, name.localizedStandardContains(token) { return true }
                    if let name = t.category?.name, name.localizedStandardContains(token) { return true }
                    if let name = t.account?.name, name.localizedStandardContains(token) { return true }
                    if let name = t.toAccount?.name, name.localizedStandardContains(token) { return true }
                    if let name = t.member?.name, name.localizedStandardContains(token) { return true }
                    if let name = t.project?.name, name.localizedStandardContains(token) { return true }
                    // Amount: match formatted absolute value (e.g. "6199" in "￥6,199.00")
                    if String(format: "%.0f", Double(truncating: abs(t.amount) as NSNumber)).contains(token) { return true }
                    if String(format: "%.2f", Double(truncating: abs(t.amount) as NSNumber)).contains(token) { return true }
                    // Split entries: member name
                    if let entries = t.splitGroup?.entries {
                        for entry in entries {
                            if let mn = entry.member?.name, mn.localizedStandardContains(token) { return true }
                        }
                    }
                    // 拆分子项：字段挂在子交易上，需逐个匹配
                    if let children = t.splitChildren,
                       children.contains(where: { Self.splitChildMatchesToken($0, token: token) }) {
                        return true
                    }
                    return false
                }) else { return false }
            }
            return true
        }
    }

    /// 关联字段筛选条件：交易自身命中，或任一拆分子项命中。
    ///
    /// 拆分记账（`isSplitParent` + `splitChildren`）的 category/member/project/merchant
    /// 全部挂在子交易上，父交易这些字段为 nil，直接按 `字段 IN %@` 匹配会漏掉整笔拆分。
    /// 子项命中时返回的是**父交易**——结果集保持「一行 = 一笔账」，
    /// 父交易金额已等于子项之和，故合计不会重复计算。
    private static func selfOrSplitChildPredicate(keyPath: String, ids: Set<UUID>) -> NSPredicate {
        let idList = Array(ids) as NSArray
        return NSPredicate(
            format: "%K IN %@ OR SUBQUERY(splitChildren, $c, $c.%K IN %@).@count > 0",
            keyPath, idList, keyPath, idList
        )
    }

    /// 拆分子项自身携带的搜索字段（父交易对应字段为 nil，见 `selfOrSplitChildPredicate`）。
    private static func splitChildMatchesToken(_ child: Transaction, token: String) -> Bool {
        if let n = child.note, n.localizedStandardContains(token) { return true }
        if let n = child.category?.name, n.localizedStandardContains(token) { return true }
        if let n = child.member?.name, n.localizedStandardContains(token) { return true }
        if let n = child.merchant?.name, n.localizedStandardContains(token) { return true }
        if let n = child.project?.name, n.localizedStandardContains(token) { return true }
        if let n = child.account?.name, n.localizedStandardContains(token) { return true }
        return false
    }

    func incomeTransactions(
        in range: Range<Date>,
        for ledger: Ledger,
        context: NSManagedObjectContext
    ) -> [Transaction] {
        var filters = TransactionFilters()
        filters.dateRange = range
        let all = (try? fetchTransactions(for: ledger, context: context, filters: filters)) ?? []
        return all.summaryIncomeTransactions()
    }

    func updateTransaction(_ transaction: Transaction, context: NSManagedObjectContext) throws {
        transaction.modifiedAt = Date.now
        try context.save()
        NotificationCenter.default.post(name: .transactionDidChange, object: nil)
    }

    func deleteTransaction(_ transaction: Transaction, context: NSManagedObjectContext) throws {
        // For transfers, delete the paired record (same transferGroupId) so no orphan remains
        if transaction.type == .transfer, let gid = transaction.transferGroupId {
            let req = NSFetchRequest<Transaction>(entityName: "Transaction")
            req.predicate = NSPredicate(format: "transferGroupId == %@ AND id != %@", gid as CVarArg, transaction.id as CVarArg)
            if let counterpart = (try? context.fetch(req))?.first {
                context.delete(counterpart)
            }
        }

        // 借贷关联清理
        if transaction.type == .lending {
            if transaction.lendingDirection == .collect || transaction.lendingDirection == .repay {
                // 删除收款/还款时，重置被结算的原始借贷为待结算
                let req = NSFetchRequest<Transaction>(entityName: "Transaction")
                req.predicate = NSPredicate(format: "settledByLendingTransactionId == %@", transaction.id as CVarArg)
                if let settled = try? context.fetch(req) {
                    for item in settled {
                        item.settledByLendingTransactionId = nil
                        item.settledAmount = nil
                        item.lendingStatus = .pending
                    }
                }
            }
        }

        // 报销关联清理：删除报销收入时，还原被关联的支出为待报销
        if transaction.type == .income {
            let req = NSFetchRequest<Transaction>(entityName: "Transaction")
            req.predicate = NSPredicate(format: "reimbursedById == %@", transaction.id as CVarArg)
            if let reimbursed = try? context.fetch(req) {
                for exp in reimbursed {
                    exp.reimbursementStatus = .pending
                    exp.reimbursedById = nil
                }
            }
        }

        // 报销关联清理：删除可报销支出时，同步删除关联的结算收入（该收入已失去关联源）
        if transaction.type == .expense && transaction.isReimbursable, let incomeID = transaction.reimbursedById {
            let incomeReq = NSFetchRequest<Transaction>(entityName: "Transaction")
            incomeReq.predicate = NSPredicate(format: "id == %@", incomeID as CVarArg)
            incomeReq.fetchLimit = 1
            if let income = try? context.fetch(incomeReq).first {
                context.delete(income)
            }
        }

        // 退款关联清理：删除原交易时，清除退款记录的 refundGroupId
        let refundReq = NSFetchRequest<Transaction>(entityName: "Transaction")
        refundReq.predicate = NSPredicate(format: "refundGroupId == %@", transaction.id as CVarArg)
        if let refunds = try? context.fetch(refundReq) {
            for refund in refunds {
                refund.refundGroupId = nil
                refund.refundAmount = nil
            }
        }

        // SplitGroup 清理：删除拆分父交易时，删除关联的 SplitGroup 避免孤儿数据
        if transaction.isSplitParent, let group = transaction.splitGroup {
            context.delete(group)
        }

        context.delete(transaction)
        try context.save()
        NotificationCenter.default.post(name: .transactionDidChange, object: nil)
    }

    /// 修复历史退款交易缺失的 member/merchant/project 字段。
    /// 从原交易回填，幂等；若原交易已删除则清除孤儿 refundGroupId。
    func repairRefundMetadata(context: NSManagedObjectContext) throws {
        // 查找至少缺失一个关联字段的退款（OR 确保部分修复的也能被补全）
        let request = NSFetchRequest<Transaction>(entityName: "Transaction")
        request.predicate = NSPredicate(format: "refundGroupId != nil AND (member == nil OR merchant == nil OR project == nil)")
        let refunds = try context.fetch(request)
        guard !refunds.isEmpty else { return }

        // 批量查询所有原交易，避免 N+1
        let originalIDs = refunds.compactMap(\.refundGroupId)
        let batchRequest = NSFetchRequest<Transaction>(entityName: "Transaction")
        batchRequest.predicate = NSPredicate(format: "id IN %@", originalIDs)
        let originals = try context.fetch(batchRequest)
        let originalByID = Dictionary(uniqueKeysWithValues: originals.map { ($0.id, $0) })

        for refund in refunds {
            guard let originalID = refund.refundGroupId else { continue }
            guard let original = originalByID[originalID] else {
                // 原交易已删除，清除孤儿 refundGroupId 防止 netExpenseAmount 误判
                refund.refundGroupId = nil
                refund.refundAmount = nil
                continue
            }

            if refund.member == nil, let m = original.member { refund.member = m }
            if refund.merchant == nil, let m = original.merchant { refund.merchant = m }
            if refund.project == nil, let p = original.project { refund.project = p }
        }

        if context.hasChanges {
            try context.save()
        }
    }

    @discardableResult
    func repairInvalidTypeFields(context: NSManagedObjectContext) throws -> Int {
        // 借贷/转账不渲染 分类/成员/商家/项目，也不接受这四个字段：转账走
        // createTransfer（参数里没有它们），借贷走通用创建路径。历史版本在切换
        // 类型时没清空表单状态，把支出侧的残留值写了进来 —— 这类值在 UI 上不可见，
        // 用户也无法自行删除，只能在这里清掉。谓词自限、写入幂等，每次启动重跑无副作用。
        let request = NSFetchRequest<Transaction>(entityName: "Transaction")
        // 类型名单从 allowsTagFields 反推，不另行硬编码 —— 否则以后加类型时这里不会跟着变。
        let invalidTypeRaws = TransactionType.allCases.filter { !$0.allowsTagFields }.map(\.rawValue)
        request.predicate = NSPredicate(
            format: "typeRaw IN %@ AND (category != nil OR member != nil OR merchant != nil OR project != nil)",
            invalidTypeRaws
        )
        let transactions = try context.fetch(request)
        guard !transactions.isEmpty else { return 0 }

        for transaction in transactions {
            var cleared: [String] = []
            if transaction.category != nil { transaction.category = nil; cleared.append("category") }
            if transaction.member != nil { transaction.member = nil; cleared.append("member") }
            if transaction.merchant != nil { transaction.merchant = nil; cleared.append("merchant") }
            if transaction.project != nil { transaction.project = nil; cleared.append("project") }
            DiagnosticLog.log(
                "[数据修复] 清除 \(transaction.type.rawValue) 的多余字段 | id=\(transaction.id.uuidString) "
                + "date=\(transaction.date.formatted(date: .numeric, time: .omitted)) "
                + "清除:\(cleared.joined(separator: ","))"
            )
        }

        if context.hasChanges {
            try context.save()
        }
        return transactions.count
    }

    func applyCurrency(to t: Transaction, currencyCode: String, exchangeRate: Decimal?, ledgerCurrencyCode: String) {
        t.currencyCode = currencyCode
        if currencyCode != ledgerCurrencyCode, let rate = exchangeRate {
            t.exchangeRate = Double(truncating: rate as NSDecimalNumber)
            // 走 convertedAmount 的 setter（→ Decimal.fenValue，朝零截断）。
            // 这里原先用 Double 中间值绕一个「高精度 Decimal 转换 bug」，注释把根因
            // 记成了 Swift 6.3 / macOS 26 beta 的问题 —— 真因是 Int64(truncating:) 的
            // 语义，已在 Decimal.fenValue 里修掉。另外 Int64(Double) 遇 NaN/∞ 是
            // fatal error（进程崩），fenValue 至少不崩 —— 但别把这读成「正确」：
            // NaN 经 fenValue 得到的是垃圾值（实测 4501261337），只是不会崩而已。
            t.convertedAmount = t.amount * rate
        } else {
            t.exchangeRate = 0
            t.convertedAmountInFen = 0
        }
    }
}

enum TransactionError: LocalizedError {
    case refundExceedsRemaining(remaining: Decimal, currencyCode: String)
    case missingAccountForRefund

    var errorDescription: String? {
        switch self {
        case .refundExceedsRemaining(let remaining, let currencyCode):
            return String(localized: "退款金额超过剩余可退金额 \(remaining.formatted(.currency(code: currencyCode)))")
        case .missingAccountForRefund:
            return String(localized: "原交易账户已删除，无法退款")
        }
    }
}
