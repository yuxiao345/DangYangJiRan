import SwiftUI
@preconcurrency import CoreData
import PhotosUI

// MARK: - Confirm Capsule Button

/// 胶囊形状确认按钮，支持整个区域可点击 + 按压反馈
struct ConfirmCapsuleButton: View {
    let isDisabled: Bool
    let label: String
    let action: () -> Void

    @State private var isPressed = false

    init(isDisabled: Bool = false, label: String = "保存账单", action: @escaping () -> Void) {
        self.isDisabled = isDisabled
        self.label = label
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: "checkmark")
                Text(label)
            }
            .font(.designBodyMedium.weight(.semibold))
            .foregroundStyle(Color.designOnPrimaryContainer)
        }
        .buttonStyle(ConfirmCapsuleButtonStyle())
        .disabled(isDisabled)
    }
}

/// 自定义 ButtonStyle：整个胶囊可点击 + 按压反馈
struct ConfirmCapsuleButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.designBodyMedium.weight(.semibold))
            .foregroundStyle(Color.designOnPrimaryContainer)
            .frame(width: 160, height: 36)
            .background(
                Capsule()
                    .fill(Color.designPrimaryContainer.opacity(configuration.isPressed ? 0.7 : 0.85))
            )
            .scaleEffect(configuration.isPressed ? 0.97 : 1.0)
            .shadow(
                color: Color.designPrimaryFixedDim.opacity(configuration.isPressed ? 0.15 : 0.35),
                radius: configuration.isPressed ? 4 : 8
            )
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

// MARK: - Numpad Confirm Button

struct NumpadConfirmButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text("确认")
                .font(.designBodyMedium.weight(.semibold))
                .foregroundStyle(Color.designOnPrimaryContainer)
        }
        .buttonStyle(NumpadConfirmButtonStyle())
    }
}

struct NumpadConfirmButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.designBodyMedium.weight(.semibold))
            .foregroundStyle(Color.designOnPrimaryContainer)
            .frame(width: 220, height: 40)
            .background(
                Capsule()
                    .fill(Color.designPrimaryContainer.opacity(configuration.isPressed ? 0.7 : 0.85))
            )
            .scaleEffect(configuration.isPressed ? 0.97 : 1.0)
            .shadow(
                color: Color.designPrimaryFixedDim.opacity(configuration.isPressed ? 0.15 : 0.35),
                radius: configuration.isPressed ? 4 : 8
            )
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

// MARK: - Split Item Draft

struct SplitItemDraft: Identifiable {
    var id = UUID(); var amount: Decimal = 0; var category: Category?
    var note: String = ""; var member: Member?; var merchant: Merchant?; var project: Project?
}

struct MacAddTransactionSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.managedObjectContext) private var modelContext
    @Environment(AppContainer.self) private var appContainer

    let editing: Transaction?
    let displayMode: Bool
    let refundingOriginal: Transaction?

    @State private var isEditing: Bool
    @State private var deleteTarget: Transaction?
    @State private var type: TransactionType
    @State private var amount: Decimal
    @State private var amountString: String
    @State private var note: String
    @State private var date: Date
    @State private var selectedAccount: Account?
    @State private var selectedToAccount: Account?
    @State private var selectedCategory: Category?
    @State private var selectedMember: Member?
    @State private var selectedMerchant: Merchant?
    @State private var selectedProject: Project?
    @State private var accounts: [Account]
    @State private var categories: [Category]
    @State private var members: [Member]
    @State private var merchants: [Merchant]
    @State private var projects: [Project]
    @State private var errorMessage: String?
    @State private var showErrorAlert = false
    @State private var lendingDirection: LendingDirection
    @State private var pendingLendingTransactions: [Transaction]
    @State private var selectedLendingIDs: Set<UUID>
    @State private var templates: [TransactionTemplate]
    @State private var showTemplates: Bool
    @State private var isSplit: Bool
    @State private var splitItems: [SplitItemDraft]
    @State private var isReimbursable: Bool
    @State private var pendingExpenses: [Transaction]
    @State private var selectedExpenseIDs: Set<UUID>
    @State private var showAllPendingExpenses = false
    @State private var selectedCurrencyCode: String
    @State private var exchangeRate: Decimal?
    @State private var convertedAmount: Decimal?
    @State private var selectedPhotos: [PhotosPickerItem]
    @State private var photoDataList: [Data]
    @State private var showRefundSheet: Bool
    @State private var showNumpad: Bool = false
    @State private var numpadInput = AmountInputState()
    @State private var destAmount: Decimal = 0
    @State private var destAmountString: String = "0.00"
    @State private var showDestNumpad: Bool = false
    @State private var destNumpadInput = AmountInputState()
    @State private var splitNumpadInput = AmountInputState()
    init(editing: Transaction? = nil, displayMode: Bool = false, refunding: Transaction? = nil, prefillDate: Date? = nil) {
        let initEditing: Transaction?
        let initDisplayMode: Bool
        let initType: TransactionType
        let initAmount: Decimal
        let initAmountString: String
        let initNote: String
        let initDate: Date
        let initAccount: Account?
        let initToAccount: Account?
        let initCategory: Category?
        let initMember: Member?
        let initMerchant: Merchant?
        let initProject: Project?
        let initLendingDirection: LendingDirection
        let initCurrencyCode: String
        let initIsSplit: Bool
        let initSplitItems: [SplitItemDraft]
        let initIsReimbursable: Bool
        let initPhotoDataList: [Data]
        var initDestAmount: Decimal = 0
        var initDestAmountString = "0.00"

        if let t = refunding {
            initEditing = nil; initDisplayMode = false
            // 累计退款超额由 service 层 createRefund 抛错拦截（UI 不预取剩余金额，避免 init 中读环境/静态成员）
            initType = t.type; initAmount = abs(t.amount)
            initAmountString = String(describing: abs(t.amount))
            initNote = "退款: \(t.note ?? "")"; initDate = Date.now
            initAccount = t.account; initToAccount = nil
            initCategory = t.category; initMember = nil
            initMerchant = nil; initProject = nil
            initLendingDirection = .lendOut
            initCurrencyCode = t.currencyCode ?? "CNY"
            initIsSplit = false; initSplitItems = []
            initIsReimbursable = false; initPhotoDataList = []
        } else if let t = editing {
            initEditing = t; initDisplayMode = displayMode
            initType = t.type; initAmount = abs(t.amount)
            initAmountString = String(describing: abs(t.amount))
            initNote = t.note ?? ""; initDate = t.date
            initAccount = t.account; initToAccount = t.toAccount
            initCategory = t.category; initMember = t.member
            initMerchant = t.merchant; initProject = t.project
            initLendingDirection = t.lendingDirection ?? .lendOut
            initCurrencyCode = t.currencyCode ?? t.account?.currencyCode ?? "CNY"
            initIsSplit = t.isSplitParent
            if t.isSplitParent, let children = t.splitChildren {
                initSplitItems = Array(children).map { child in
                    SplitItemDraft(amount: abs(child.amount), category: child.category,
                                   note: child.note ?? "", member: child.member,
                                   merchant: child.merchant, project: child.project)
                }
            } else { initSplitItems = [] }
            initIsReimbursable = t.isReimbursable
            if let paths = t.photoURLs, !paths.isEmpty {
                initPhotoDataList = PhotoStorage.load(paths: paths)
            } else { initPhotoDataList = [] }
            // 编辑跨币种转账时回填转入金额；否则同步对侧腿会把源金额当成转入金额。
            if t.type == .transfer, t.amount < 0, let gid = t.transferGroupId, let ctx = t.managedObjectContext {
                let req = NSFetchRequest<Transaction>(entityName: "Transaction")
                req.predicate = NSPredicate(format: "transferGroupId == %@ AND id != %@", gid as CVarArg, t.id as CVarArg)
                req.fetchLimit = 1
                if let paired = try? ctx.fetch(req).first {
                    initDestAmount = abs(paired.amount)
                    initDestAmountString = CurrencyFormatter.formatDecimal(amount: initDestAmount, fractionDigits: 2)
                }
            }
        } else {
            initEditing = nil; initDisplayMode = false
            initType = .expense; initAmount = 0
            initAmountString = ""; initNote = ""; initDate = prefillDate ?? Date()
            initAccount = nil; initToAccount = nil
            initCategory = nil; initMember = nil
            initMerchant = nil; initProject = nil
            initLendingDirection = .lendOut
            initCurrencyCode = "CNY"
            initIsSplit = false; initSplitItems = []
            initIsReimbursable = false; initPhotoDataList = []
        }

        self.editing = initEditing
        self.displayMode = initDisplayMode
        self.refundingOriginal = refunding
        _type = State(initialValue: initType)
        _amount = State(initialValue: initAmount)
        _amountString = State(initialValue: initAmountString)
        _destAmount = State(initialValue: initDestAmount)
        _destAmountString = State(initialValue: initDestAmountString)
        _note = State(initialValue: initNote)
        _date = State(initialValue: initDate)
        _selectedAccount = State(initialValue: initAccount)
        _selectedToAccount = State(initialValue: initToAccount)
        _selectedCategory = State(initialValue: initCategory)
        _selectedMember = State(initialValue: initMember)
        _selectedMerchant = State(initialValue: initMerchant)
        _selectedProject = State(initialValue: initProject)
        _lendingDirection = State(initialValue: initLendingDirection)
        _isEditing = State(initialValue: false)
        _accounts = State(initialValue: [])
        _categories = State(initialValue: [])
        _members = State(initialValue: [])
        _merchants = State(initialValue: [])
        _projects = State(initialValue: [])
        _pendingLendingTransactions = State(initialValue: [])
        _selectedLendingIDs = State(initialValue: [])
        _templates = State(initialValue: [])
        _showTemplates = State(initialValue: false)
        _isSplit = State(initialValue: initIsSplit)
        _splitItems = State(initialValue: initSplitItems)
        _isReimbursable = State(initialValue: initIsReimbursable)
        _pendingExpenses = State(initialValue: [])
        _selectedExpenseIDs = State(initialValue: [])
        _selectedCurrencyCode = State(initialValue: initCurrencyCode)
        _selectedPhotos = State(initialValue: [])
        _photoDataList = State(initialValue: initPhotoDataList)
        _showRefundSheet = State(initialValue: false)
    }

    private var isViewing: Bool { displayMode && !isEditing }
    private var isCrossCurrencyTransfer: Bool {
        guard type == .transfer,
              let src = selectedAccount, let dst = selectedToAccount else { return false }
        return src.effectiveCurrencyCode != dst.effectiveCurrencyCode
    }

    // MARK: - Body

    var body: some View {
        VStack(spacing: 0) {
                typeSelector
                Divider()
                contentScroll
                bottomBar
            }
            .macSheetFrame()
            .toolbar { toolbarContent }
            .task {
                loadData()
                if editing == nil {
                    prefillRecentSelections()
                    showNumpad = true
                }
            }
            .onChange(of: type) { _, _ in onTypeChange() }
            .onChange(of: lendingDirection) { _, _ in loadPendingLendingTx() }
            .onChange(of: selectedAccount) { _, _ in onAccountChange() }
            .onChange(of: selectedToAccount) { _, _ in onToAccountChange() }
            .onChange(of: selectedExpenseIDs) { _, _ in syncReimbursementAmount() }
            .onChange(of: selectedPhotos) { _, _ in loadPhotoData() }
            .modifier(DeleteConfirmationModifier(deleteTarget: $deleteTarget, onDelete: { deleteTx($0) }))
            .sheet(isPresented: $showRefundSheet) {
                if let t = editing { MacAddTransactionSheet(refunding: t) }
            }
            .alert(errorMessage ?? "保存失败", isPresented: $showErrorAlert) {
                // System default OK button auto-dismisses the alert.
            } message: { Text(errorMessage ?? "") }
    }

    private var contentScroll: some View {
        let showTemplateDivider = editing == nil && !templates.isEmpty

        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                // ── Layer 1: Templates (new transactions only) ──
                templateRow

                // ── Layer 2: Amount (core input) ──
                if showTemplateDivider {
                    Divider().padding(.horizontal, 24)
                }
                amountSection

                // ── Layer 3: Detail fields ──
                Divider().padding(.horizontal, 24)
                detailRows

                // ── Layer 4: Metadata ──
                Divider().padding(.horizontal, 24)
                dateNoteRow

                if isViewing, let t = editing {
                    displayOnlySections(for: t)
                }
            }
        }
        .disabled(isViewing)
        .designScreen()
    }

    // MARK: - Display-Only Sections

    @ViewBuilder
    private func displayOnlySections(for t: Transaction) -> some View {
        // Split children
        if t.isSplitParent, let children = t.splitChildren, !children.isEmpty {
            Divider().padding(.horizontal, 24)
            VStack(alignment: .leading, spacing: 8) {
                Text("拆分明细").font(.designLabel).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                ForEach(Array(children), id: \.objectID) { child in
                    HStack {
                        if let cat = child.category {
                            Image(systemName: cat.iconName)
                                .foregroundStyle(Color(hex: cat.colorHex ?? "#999999"))
                                .frame(width: 20)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(child.category?.name ?? "未分类").font(.designBodyMedium)
                            if let m = child.member { Text(m.name).font(.designBodyCaption).foregroundStyle(.secondary) }
                        }
                        Spacer()
                        CurrencyText(amount: abs(child.amount), currencyCode: t.currencyCode, size: 13, foregroundColor: .secondary)
                    }
                }
            }
            .padding(.horizontal, 24).padding(.vertical, 10)
        }

        // Refund linking
        if t.refundGroupId != nil {
            Divider().padding(.horizontal, 24)
            HStack {
                Image(systemName: "arrow.uturn.backward").foregroundStyle(.orange)
                Text("已关联退款").font(.designBodyMedium).foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.horizontal, 24).padding(.vertical, 10)
        }

        // Reimbursement status
        if t.isReimbursable {
            Divider().padding(.horizontal, 24)
            HStack {
                Image(systemName: t.reimbursementStatus == .reimbursed ? "checkmark.shield.fill" : "hourglass")
                    .foregroundStyle(t.reimbursementStatus == .reimbursed ? .green : .orange)
                Text(t.reimbursementStatus == .reimbursed ? "已报销" : "待报销").font(.designBodyMedium)
                Spacer()
            }
            .padding(.horizontal, 24).padding(.vertical, 10)
        }

        // Lending status
        if let dir = t.lendingDirection {
            Divider().padding(.horizontal, 24)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Image(systemName: "arrow.left.arrow.right").foregroundStyle(.orange)
                    Text("借贷: \(dir.displayName)").font(.designBodyMedium)
                    Spacer()
                    let status = t.lendingStatus
                    if status != .none {
                        Text(status.displayName).font(.designBodyCaption)
                            .foregroundStyle(status == .settled ? .green : .orange)
                    }
                }
            }
            .padding(.horizontal, 24).padding(.vertical, 10)
        }

        // Photos
        if !photoDataList.isEmpty {
            Divider().padding(.horizontal, 24)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Array(photoDataList.enumerated()), id: \.offset) { _, data in
                        if let nsImg = NSImage(data: data) {
                            Image(nsImage: nsImg).resizable().scaledToFit()
                                .frame(height: 120).clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                    }
                }
                .padding(.horizontal, 24)
            }
            .padding(.vertical, 10)
        }
    }

    @ViewBuilder
    private var bottomBar: some View {
        if !isViewing && editing == nil {
            Divider()
            saveButton.padding(.horizontal, 24).padding(.vertical, 12)
        }
    }

    // MARK: - Type Selector

    private var typeSelector: some View {
        HStack(spacing: 20) {
            ForEach([TransactionType.expense, .income, .transfer, .lending], id: \.self) { t in
                Button {
                    withAnimation(.easeOut(duration: 0.15)) { type = t }
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: t.systemIcon)
                            .font(.system(size: 18, weight: type == t ? .bold : .regular))
                        Text(t.displayName)
                            .font(.designBodyCaption.weight(type == t ? .semibold : .regular))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .foregroundStyle(type == t ? Color.designPrimaryContainer : Color.designOnSurfaceVariant)
                    .background(type == t ? Color.designPrimaryContainer.opacity(0.1) : Color.clear)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
                .disabled(editing != nil)
            }
        }
        .padding(.horizontal, 24).padding(.vertical, 10)
    }

    // MARK: - Amount

    private var amountSection: some View {
        let currencies = ["CNY", "USD", "EUR", "JPY", "GBP", "HKD", "AUD", "CAD", "KRW", "TWD", "SGD", "CHF", "NZD", "THB", "MYR", "INR"]
        return VStack(spacing: 4) {
            // Amount display
            Button {
                numpadInput.seed(amount != 0 ? amountString : "")
                withAnimation(.easeInOut(duration: 0.2)) { showNumpad.toggle() }
            } label: {
                HStack(spacing: 4) {
                    Text(CurrencyFormatter.currencySymbol(for: selectedCurrencyCode.isEmpty ? ledgerCurrencyCode : selectedCurrencyCode))
                        .font(.custom("JetBrainsMono-Medium", fixedSize: 28))
                        .foregroundStyle(Color.designPrimaryFixedDim)
                    if showNumpad {
                        Text(numpadInput.text.isEmpty ? "0.00" : numpadInput.text)
                            .font(.custom("JetBrainsMono-Medium", fixedSize: 36))
                            .foregroundStyle(.secondary)
                            .amountPristineHighlight(numpadInput.isPristine)
                    } else {
                        Text(amount == 0 ? "0.00" : CurrencyFormatter.formatDecimal(amount: amount, fractionDigits: 2))
                            .font(.custom("JetBrainsMono-Medium", fixedSize: 36))
                            .foregroundStyle(amount == 0 ? .secondary : .primary)
                    }
                }
                .padding(.vertical, 8).padding(.horizontal, 12)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.designSurfaceContainer.opacity(showNumpad ? 0.3 : 0)))
            }
            .accessibilityIdentifier("mac-add-tx-amount-field")
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity)

            // Currency picker - below amount
            Picker("", selection: $selectedCurrencyCode) {
                ForEach(currencies, id: \.self) { code in
                    Text("\(code) \(currencyName(code))").tag(code)
                }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .disabled(selectedAccount != nil && (type == .transfer || type == .lending))
            .onChange(of: selectedCurrencyCode) { _, _ in fetchExchangeRate() }

            // Numpad
            if showNumpad {
                macNumpadPopover(input: $numpadInput, amount: $amount, amountString: $amountString, show: $showNumpad)
            }

            if let rate = exchangeRate, activeCurrency != ledgerCurrencyCode {
                HStack(spacing: 8) {
                    Text("1 \(ledgerCurrencyCode) = \(NSDecimalNumber(decimal: rate).stringValue) \(activeCurrency)")
                        .font(.designBodyCaption).foregroundStyle(.secondary)
                    if let converted = convertedAmount {
                        Text("≈ \(CurrencyFormatter.currencySymbol(for: ledgerCurrencyCode))\(CurrencyFormatter.formatDecimal(amount: converted, fractionDigits: 2))")
                            .font(.designBodyCaption).foregroundStyle(Color.designPrimaryFixedDim)
                    }
                }
            }

            // Toggles (expense only)
            if type == .expense {
                toggleSection
                if isSplit { splitDetailSection }
            }

            // Cross-currency transfer: dest amount + exchange rate
            if isCrossCurrencyTransfer {
                VStack(spacing: 4) {
                    if amount != 0, destAmount != 0 {
                        let srcCode = selectedAccount?.currencyCode ?? "CNY"
                        let dstCode = selectedToAccount?.currencyCode ?? "CNY"
                        let rate = destAmount / amount
                        HStack(spacing: 8) {
                            Text("1 \(srcCode) ≈ \(NSDecimalNumber(decimal: rate).stringValue) \(dstCode)")
                                .font(.designBodyCaption).foregroundStyle(.secondary)
                        }
                    }

                    Button {
                        destNumpadInput.seed(destAmount != 0 ? destAmountString : "")
                        withAnimation(.easeInOut(duration: 0.2)) { showDestNumpad.toggle() }
                    } label: {
                        HStack(spacing: 4) {
                            Text(CurrencyFormatter.currencySymbol(for: selectedToAccount?.currencyCode ?? "CNY"))
                                .font(.custom("JetBrainsMono-Medium", fixedSize: 28))
                                .foregroundStyle(Color.designPrimaryFixedDim)
                            if showDestNumpad {
                                Text(destNumpadInput.text.isEmpty ? "0.00" : destNumpadInput.text)
                                    .font(.custom("JetBrainsMono-Medium", fixedSize: 36))
                                    .foregroundStyle(.secondary)
                                    .amountPristineHighlight(destNumpadInput.isPristine)
                            } else {
                                Text(destAmount == 0 ? "0.00" : CurrencyFormatter.formatDecimal(amount: destAmount, fractionDigits: 2))
                                    .font(.custom("JetBrainsMono-Medium", fixedSize: 36))
                                    .foregroundStyle(destAmount == 0 ? .secondary : .primary)
                            }
                        }
                        .padding(.vertical, 8).padding(.horizontal, 12)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color.designSurfaceContainer.opacity(showDestNumpad ? 0.3 : 0)))
                    }
                    .buttonStyle(.plain)

                    if showDestNumpad {
                        macNumpadPopover(input: $destNumpadInput, amount: $destAmount, amountString: $destAmountString, show: $showDestNumpad)
                    }
                }
            }
        }
        .padding(.horizontal, 24).padding(.vertical, 16)
    }

    // MARK: - Row groups (extracted to keep body type-check fast)

    @ViewBuilder
    private var templateRow: some View {
        if editing == nil && !templates.isEmpty {
            templateSection
        }
    }

    @ViewBuilder
    private var lendingRow: some View {
        if type == .lending {
            lendingSection
        }
    }

    @ViewBuilder
    private var accountRows: some View {
        Group {
            formPicker(label: (type == .transfer || type == .lending) ? "转出账户" : "账户",
                       selection: $selectedAccount, items: accounts,
                       icon: { $0.iconName ?? "creditcard" }, name: { $0.name },
                       color: { Color(hex: $0.colorHex ?? "#007AFF") }, recentKey: "recent_account")
            if type == .transfer || type == .lending {
                formPicker(label: "转入账户", selection: $selectedToAccount,
                           items: accounts.filter { $0.id != selectedAccount?.id },
                           icon: { $0.iconName ?? "creditcard" }, name: { $0.name },
                           color: { Color(hex: $0.colorHex ?? "#007AFF") }, recentKey: "recent_toaccount")
            }
        }
    }

    @ViewBuilder
    private var categoryAndExtrasRows: some View {
        Group {
            if !isSplit, type != .transfer && type != .lending {
                formPicker(label: "分类", selection: $selectedCategory,
                           items: categories, icon: { $0.iconName }, name: { $0.name },
                           color: { Color(hex: $0.colorHex) },
                           indent: { var d = 0; var p = $0.parent; while p != nil { d += 1; p = p?.parent }; return d },
                           parentId: { $0.parent?.id },
                           localizesName: true,
                           recentKey: "recent_category")
                if let cat = selectedCategory, (cat.children?.count ?? 0) > 0 {
                    // 分类名要查 catalog：内置分类名就是 String Catalog 的 key，
                    // 用户自建分类名查不到会原样返回，两种情况都对
                    Text("已选择上级分类「\(NSLocalizedString(cat.name, comment: ""))」，可展开选择更具体的子分类")
                        .font(.caption).foregroundStyle(.orange)
                        .padding(.horizontal, 24)
                }
                formPicker(label: "成员", selection: $selectedMember,
                           items: members, icon: { $0.avatar }, name: { $0.name }, recentKey: "recent_member")
                formPicker(label: "商家", selection: $selectedMerchant,
                           items: merchants, icon: { _ in "bag" }, name: { $0.name }, recentKey: "recent_merchant")
                formPicker(label: "项目", selection: $selectedProject,
                           items: projects, icon: { _ in "folder" }, name: { $0.name }, recentKey: "recent_project")
            }
        }
    }

    @ViewBuilder
    private var toggleAndSplitRows: some View {
        Group {
            if type == .expense {
                toggleSection
                if isSplit { splitDetailSection }
            }
        }
    }

    @ViewBuilder
    private var reimbursementAndLendingRows: some View {
        Group {
            if type == .income && !pendingExpenses.isEmpty {
                reimbursementSection
            }
            if type == .lending && (lendingDirection == .collect || lendingDirection == .repay) && !pendingLendingTransactions.isEmpty {
                lendingSettleSection
            }
        }
    }

    @ViewBuilder
    private var detailRows: some View {
        lendingRow
        accountRows
        categoryAndExtrasRows
        reimbursementAndLendingRows
    }

    @ViewBuilder
    private var dateNoteRow: some View {
        VStack(spacing: 8) {
            HStack(spacing: 12) {
                Text("日期").font(.designBodyMedium).foregroundStyle(.secondary)
                    .frame(width: 60, alignment: .trailing)
                DatePicker("", selection: $date, displayedComponents: [.date, .hourAndMinute]).labelsHidden()
                Spacer()
                if editing == nil || isEditing { photoSection }
            }
            HStack(spacing: 12) {
                Text("备注").font(.designBodyMedium).foregroundStyle(.secondary)
                    .frame(width: 60, alignment: .trailing)
                TextField("添加备注", text: $note).textFieldStyle(.roundedBorder)
                Spacer()
            }
        }
        .padding(.horizontal, 24).padding(.vertical, 12)
    }

    // MARK: - Form Picker (可搜索 popover，字段按钮是原生 NSPopUpButton 外壳)

    private func formPicker<T: Identifiable & Hashable>(
        label: String, selection: Binding<T?>, items: [T],
        icon: @escaping (T) -> String, name: @escaping (T) -> String,
        color: @escaping (T) -> Color = { _ in .secondary }, indent: ((T) -> Int)? = nil,
        parentId: ((T) -> T.ID?)? = nil, localizesName: Bool = false, recentKey: String? = nil
    ) -> some View {
        return HStack(spacing: 12) {
            Text(label)
                .font(.designBodyMedium)
                .foregroundStyle(.secondary)
                .frame(width: 60, alignment: .trailing)
            // 全表单统一走可搜索 popover。层级字段（分类）额外传 indent + parentId +
            // localizesName，换到缩进、按家族归并的「最近使用」、以及分类名的 catalog 查表；
            // 扁平字段（账户/成员/商家/项目）一律不传——它们的名字是用户数据，
            // 查表会撞上同名 UI 标签（账户叫「现金」显示成 "Cash"）。
            // 所有字段的按钮外壳都是原生 NSPopUpButton，不存在跨组件的渲染管线差异。
            MacSearchablePicker(
                selection: selection,
                items: items,
                name: name,
                localizesName: localizesName,
                icon: icon,
                color: color,
                depth: indent ?? { _ in 0 },
                parentId: parentId ?? { _ in nil },
                recentKey: recentKey
            )
            .frame(width: 250)
        }
        .padding(.horizontal, 24).padding(.vertical, 8)
    }

    // MARK: - Template Section

    private let templateMaxVisible = 3

    private var templateSection: some View {
        let visible = Array(templates.prefix(templateMaxVisible))
        let overflow = templates.count > templateMaxVisible

        return HStack(spacing: 12) {
            Text("模板").font(.designBodyMedium).foregroundStyle(.secondary)
                .frame(width: 60, alignment: .trailing)
            HStack(spacing: 8) {
                ForEach(visible) { tpl in
                    Button { applyTemplate(tpl) } label: {
                        Text(tpl.name).font(.designBodyCaption)
                            .padding(.horizontal, 10).padding(.vertical, 4)
                            .background(Capsule().fill(Color.designSurfaceContainer.opacity(0.5)))
                            .overlay(Capsule().stroke(Color.designOutlineVariant, lineWidth: 0.5))
                    }
                    .buttonStyle(.plain)
                }
                if overflow {
                    Menu {
                        ForEach(Array(templates.dropFirst(templateMaxVisible))) { tpl in
                            Button { applyTemplate(tpl) } label: {
                                if let cat = tpl.category {
                                    Label(tpl.name, systemImage: cat.iconName)
                                } else {
                                    Text(tpl.name)
                                }
                            }
                        }
                    } label: {
                        Text("+\(templates.count - templateMaxVisible)")
                            .font(.designBodyCaption)
                            .padding(.horizontal, 10).padding(.vertical, 4)
                            .background(Capsule().fill(Color.designAccentGreen.opacity(0.15)))
                            .overlay(Capsule().stroke(Color.designAccentGreen, lineWidth: 0.5))
                            .foregroundStyle(Color.designAccentGreen)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, 24).padding(.vertical, 8)
    }

    // MARK: - Toggle Section

    private var toggleSection: some View {
        HStack(spacing: 24) {
            Toggle("拆分记账", isOn: $isSplit)
            Toggle("可报销", isOn: $isReimbursable)
        }
        .font(.designBodySmall)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
    }

    // MARK: - Split Detail

    @State private var editingSplitIndex: Int?

    private var splitDetailSection: some View {
        VStack(spacing: 8) {
            HStack {
                Text("拆分明细").font(.designLabel).foregroundStyle(.secondary)
                Spacer()
                Text("合计: \(CurrencyFormatter.formatDecimal(amount: splitTotal, fractionDigits: 2))")
                    .font(.designBodySmall)
                    .foregroundStyle(splitTotal == amount ? Color.designPrimaryFixedDim : .red)
                Button { splitItems.append(SplitItemDraft(amount: amount - splitTotal)) } label: {
                    Image(systemName: "plus.circle.fill").foregroundStyle(Color.designAccentGreen)
                }.buttonStyle(.plain)
            }

            ForEach(Array(splitItems.enumerated()), id: \.offset) { i, item in
                splitItemCard(i: i, item: item)
            }
        }
        .padding(.horizontal, 24).padding(.vertical, 8)
    }

    @ViewBuilder
    private func splitItemCard(i: Int, item: SplitItemDraft) -> some View {
        VStack(spacing: 6) {
            splitItemHeader(i: i, item: item)
            splitItemCategoryRow(i: i, item: item)
            splitItemMemberRow(i: i, item: item)
            splitItemMerchantRow(i: i, item: item)
            splitItemProjectRow(i: i, item: item)
            splitItemNote(i: i, item: item)
            if editingSplitIndex == i {
                splitItemNumpad(i: i, item: item)
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.designSurfaceContainer.opacity(0.3)))
    }

    // MARK: - Split Item Subviews

    @ViewBuilder
    private func splitItemHeader(i: Int, item: SplitItemDraft) -> some View {
        HStack(spacing: 12) {
            Button {
                splitItems.remove(at: i)
                if editingSplitIndex == i { editingSplitIndex = nil; splitNumpadInput.seed("") }
                else if let idx = editingSplitIndex, idx > i { editingSplitIndex = idx - 1 }
            } label: {
                Image(systemName: "minus.circle.fill").foregroundStyle(.red)
            }.buttonStyle(.plain)

            Button {
                if editingSplitIndex == i {
                    editingSplitIndex = nil
                    splitNumpadInput.seed("")
                } else {
                    editingSplitIndex = i
                    splitNumpadInput.seed(item.amount == 0 ? "" : String(describing: item.amount))
                }
            } label: {
                splitAmountLabel(i: i, item: item)
            }.buttonStyle(.plain)

            Spacer()
        }
    }

    @ViewBuilder
    private func splitAmountLabel(i: Int, item: SplitItemDraft) -> some View {
        let currencySym = CurrencyFormatter.currencySymbol(
            for: selectedCurrencyCode.isEmpty ? ledgerCurrencyCode : selectedCurrencyCode)
        let isActive = editingSplitIndex == i
        let displayText: String = {
            if isActive {
                return splitNumpadInput.text.isEmpty ? "0.00" : splitNumpadInput.text
            }
            if item.amount == 0 { return "0.00" }
            return CurrencyFormatter.formatDecimal(amount: item.amount, fractionDigits: 2)
        }()
        HStack(spacing: 4) {
            Text(currencySym).font(.designBodySmall).foregroundStyle(.secondary)
            Text(displayText)
                .font(.custom("JetBrainsMono-Medium", fixedSize: 15))
                .foregroundStyle(isActive ? Color.designPrimary : Color.designOnSurface)
                .amountPristineHighlight(isActive && splitNumpadInput.isPristine)
        }
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 6).fill(isActive ? Color.designPrimary.opacity(0.08) : Color.clear))
    }

    // MARK: - Split Item Picker Rows (unified layout matching formPicker)

    @ViewBuilder
    private func splitItemCategoryRow(i: Int, item: SplitItemDraft) -> some View {
        HStack(spacing: 12) {
            Text("分类").font(.designBodyMedium).foregroundStyle(.secondary)
                .frame(width: 60, alignment: .trailing)
            MacSearchablePicker(
                selection: Binding(get: { item.category }, set: { splitItems[i].category = $0 }),
                items: categories,
                name: { $0.name },
                localizesName: true,
                icon: { $0.iconName },
                color: { Color(hex: $0.colorHex) },
                depth: { cat in var d = 0; var p = cat.parent; while p != nil { d += 1; p = p?.parent }; return d },
                parentId: { $0.parent?.id },
                recentKey: "recent_category"
            )
            .frame(width: 220)
            Spacer()
        }
    }

    @ViewBuilder
    private func splitItemMemberRow(i: Int, item: SplitItemDraft) -> some View {
        HStack(spacing: 12) {
            Text("成员").font(.designBodyMedium).foregroundStyle(.secondary)
                .frame(width: 60, alignment: .trailing)
            MacSearchablePicker(
                selection: Binding(get: { item.member }, set: { splitItems[i].member = $0 }),
                items: members,
                name: { $0.name },
                icon: { $0.avatar },
                color: { _ in .secondary },
                recentKey: "recent_member"
            )
            .frame(width: 220)
            Spacer()
        }
    }

    @ViewBuilder
    private func splitItemMerchantRow(i: Int, item: SplitItemDraft) -> some View {
        HStack(spacing: 12) {
            Text("商家").font(.designBodyMedium).foregroundStyle(.secondary)
                .frame(width: 60, alignment: .trailing)
            MacSearchablePicker(
                selection: Binding(get: { item.merchant }, set: { splitItems[i].merchant = $0 }),
                items: merchants,
                name: { $0.name },
                icon: { _ in "bag" },
                color: { _ in .secondary },
                recentKey: "recent_merchant"
            )
            .frame(width: 220)
            Spacer()
        }
    }

    @ViewBuilder
    private func splitItemProjectRow(i: Int, item: SplitItemDraft) -> some View {
        HStack(spacing: 12) {
            Text("项目").font(.designBodyMedium).foregroundStyle(.secondary)
                .frame(width: 60, alignment: .trailing)
            MacSearchablePicker(
                selection: Binding(get: { item.project }, set: { splitItems[i].project = $0 }),
                items: projects,
                name: { $0.name },
                icon: { _ in "folder" },
                color: { _ in .secondary },
                recentKey: "recent_project"
            )
            .frame(width: 220)
            Spacer()
        }
    }

    @ViewBuilder
    private func splitItemNote(i: Int, item: SplitItemDraft) -> some View {
        HStack(spacing: 12) {
            Text("备注").font(.designBodyMedium).foregroundStyle(.secondary)
                .frame(width: 60, alignment: .trailing)
            TextField("添加备注", text: Binding(get: { item.note }, set: { splitItems[i].note = $0 }))
                .textFieldStyle(.roundedBorder)
            Spacer()
        }
    }

    @ViewBuilder
    private func splitItemNumpad(i: Int, item: SplitItemDraft) -> some View {
        macNumpadPopover(
            input: $splitNumpadInput,
            amount: Binding(get: { item.amount }, set: { splitItems[i].amount = $0 }),
            amountString: Binding(
                get: { item.amount == 0 ? "" : CurrencyFormatter.formatDecimal(amount: item.amount, fractionDigits: 2) },
                set: { _ in }
            ),
            show: Binding(
                get: { editingSplitIndex == i },
                set: { if !$0 { editingSplitIndex = nil; splitNumpadInput.seed("") } }
            )
        )
    }

    private var splitTotal: Decimal { splitItems.reduce(0) { $0 + $1.amount } }
    private var selectedReimbursementTotal: Decimal {
        pendingExpenses
            .filter { selectedExpenseIDs.contains($0.id) }
            .reduce(0) { $0 + abs($1.ledgerAmount) }
    }

    // MARK: - Reimbursement

    private var reimbursementSection: some View {
        let visible = showAllPendingExpenses ? pendingExpenses : Array(pendingExpenses.prefix(5))
        let hiddenCount = pendingExpenses.count - 5

        return HStack(alignment: .top, spacing: 12) {
            Text("待报销")
                .font(.designBodyMedium)
                .foregroundStyle(.secondary)
                .frame(width: 60, alignment: .trailing)
            VStack(spacing: 8) {
                ForEach(visible) { exp in
                    Button {
                        if selectedExpenseIDs.contains(exp.id) { selectedExpenseIDs.remove(exp.id) }
                        else { selectedExpenseIDs.insert(exp.id) }
                    } label: {
                        HStack {
                            Image(systemName: selectedExpenseIDs.contains(exp.id) ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(selectedExpenseIDs.contains(exp.id) ? Color.designPrimaryFixedDim : .secondary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(exp.category?.name ?? "未分类").font(.designBodyMedium)
                                HStack(spacing: 4) {
                                    Text(exp.date.formatted(date: .abbreviated, time: .omitted))
                                    if let m = exp.member {
                                        Text("·").foregroundStyle(.tertiary)
                                        Text(m.name)
                                    }
                                    if let p = exp.project {
                                        Text("·").foregroundStyle(.tertiary)
                                        Text(p.name)
                                    }
                                    if let n = exp.note, !n.isEmpty {
                                        Text("·").foregroundStyle(.tertiary)
                                        Text(n).lineLimit(1)
                                    }
                                }
                                .font(.designBodySmall).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(CurrencyFormatter.formatDecimal(amount: abs(exp.amount), fractionDigits: 0))
                                .font(.designBodySmall).foregroundStyle(.secondary)
                        }
                    }.buttonStyle(.plain)
                }

                if hiddenCount > 0 {
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) { showAllPendingExpenses.toggle() }
                    } label: {
                        Label(showAllPendingExpenses ? "收起" : "展开全部 \(pendingExpenses.count) 条",
                              systemImage: showAllPendingExpenses ? "chevron.up" : "chevron.down")
                            .font(.designBodySmall)
                            .foregroundStyle(Color.designAccentGreen)
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 2)
                }

                if !selectedExpenseIDs.isEmpty {
                    HStack { Spacer(); Text("合计: \(CurrencyFormatter.formatDecimal(amount: selectedReimbursementTotal, fractionDigits: 2))").font(.designBodySmall).foregroundStyle(Color.designPrimaryFixedDim) }
                }
            }
        }
        .padding(.horizontal, 24).padding(.vertical, 8)
    }

    // MARK: - Lending

    private var lendingSection: some View {
        HStack(spacing: 16) {
            Text("借贷方向").font(.designBodyMedium).foregroundStyle(.secondary)
            HStack(spacing: 8) {
                ForEach([LendingDirection.lendOut, .borrowIn, .collect, .repay], id: \.self) { d in
                    Button {
                        withAnimation(.easeOut(duration: 0.15)) { lendingDirection = d }
                    } label: {
                        Text(d.displayName)
                            .font(.designBodySmall.weight(lendingDirection == d ? .semibold : .regular))
                            .padding(.horizontal, 10).padding(.vertical, 4)
                            .background(lendingDirection == d ? Color.orange.opacity(0.15) : Color.clear)
                            .clipShape(Capsule())
                            .overlay(Capsule().stroke(lendingDirection == d ? Color.orange.opacity(0.4) : Color.clear, lineWidth: 1))
                            .foregroundStyle(lendingDirection == d ? .orange : .secondary)
                    }.buttonStyle(.plain)
                }
            }
            .disabled(editing != nil)
        }
        .padding(.horizontal, 24).padding(.vertical, 8)
    }

    private var lendingSettleSection: some View {
        HStack(alignment: .top, spacing: 12) {
            Text(lendingDirection == .collect ? "关联待收" : "关联待还")
                .font(.designBodyMedium)
                .foregroundStyle(.secondary)
                .frame(width: 60, alignment: .trailing)
            VStack(spacing: 8) {
                ForEach(pendingLendingTransactions) { item in
                    Button {
                        if selectedLendingIDs.contains(item.id) { selectedLendingIDs.remove(item.id) }
                        else { selectedLendingIDs.insert(item.id) }
                        updateAmountFromSelectedLending()
                    } label: {
                        HStack {
                            Image(systemName: selectedLendingIDs.contains(item.id) ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(selectedLendingIDs.contains(item.id) ? Color.designPrimaryFixedDim : .secondary)
                            VStack(alignment: .leading) {
                                Text(item.lendingDirection?.displayName ?? "").font(.designBodySmall)
                                Text(item.date.formatted(date: .abbreviated, time: .omitted)).font(.designBodyCaption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            CurrencyText(amount: abs(item.amount), currencyCode: item.currencyCode, size: 13, foregroundColor: .secondary)
                        }
                    }.buttonStyle(.plain)
                }
                if !selectedLendingIDs.isEmpty {
                    HStack { Spacer(); Text("已选: \(CurrencyFormatter.formatDecimal(amount: pendingLendingTransactions.filter { selectedLendingIDs.contains($0.id) }.reduce(0) { $0 + max(0, abs($1.ledgerAmount) - $1.settledAmountInLedgerCurrency) }, fractionDigits: 2))").font(.designBodySmall).foregroundStyle(Color.designPrimaryFixedDim) }
                }
            }
        }
        .padding(.horizontal, 24).padding(.vertical, 8)
    }

    // MARK: - Photos

    private var photoSection: some View {
        HStack(spacing: 6) {
            PhotosPicker(selection: $selectedPhotos, maxSelectionCount: 5, matching: .images) {
                Label("附件", systemImage: "camera").font(.designBodySmall)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(Array(photoDataList.enumerated()), id: \.offset) { i, data in
                        if let nsImg = NSImage(data: data) {
                            Image(nsImage: nsImg).resizable().scaledToFill()
                                .frame(width: 32, height: 32).clipShape(RoundedRectangle(cornerRadius: 4))
                                .overlay(alignment: .topTrailing) {
                                    Button { photoDataList.remove(at: i) } label: {
                                        Image(systemName: "xmark.circle.fill").font(.system(size: 10)).foregroundStyle(.red)
                                    }.buttonStyle(.plain)
                                }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Save Button

    /// 保存前的统一校验。按钮启用态与 `save()` 共用同一套判定。
    /// 退款单沿用原交易账户，不要求表单里再选账户/转入账户。
    private var saveValidationError: String? {
        if amount == 0 { return String(localized: "请输入金额") }
        if let original = refundingOriginal, original.account == nil {
            return String(localized: "原交易账户已删除，无法退款")
        }
        if refundingOriginal == nil {
            if selectedAccount == nil { return String(localized: "请选择账户") }
            if type == .transfer || type == .lending {
                if selectedToAccount == nil { return String(localized: "请选择转入账户") }
            }
            if type == .transfer, selectedAccount?.id == selectedToAccount?.id {
                return String(localized: "转出和转入账户不能相同")
            }
            // 外币收支没有汇率时不能保存：applyCurrency 会把 convertedAmount 清 0，
            // ledgerAmount 回退成外币金额，报表按 1:1 计入。
            if type != .transfer, activeCurrency != ledgerCurrencyCode, (exchangeRate ?? 0) == 0 {
                return String(localized: "请先获取汇率")
            }
            // 拆分只对支出成立，而 `isSplit` 不随类型切换重置（Toggle 在非支出下隐藏，见
            // `toggleAndSplitRows`）。判定必须带上 `type == .expense`。
            if isSplit && type == .expense, splitTotal != amount {
                return String(localized: "拆分合计与总额不一致")
            }
            if type == .transfer, isCrossCurrencyTransfer, destAmount == 0 {
                return String(localized: "请输入转入金额")
            }
        }
        return nil
    }

    private var saveButton: some View {
        let label = editing != nil ? "更新" : "保存账单"
        return ConfirmCapsuleButton(isDisabled: saveValidationError != nil, label: label, action: save)
    }

    // MARK: - Template Apply

    private func applyTemplate(_ tpl: TransactionTemplate) {
        type = tpl.type; amount = abs(tpl.amount)
        // 模板不携带拆分状态；不清掉会把上一个表单的拆分明细带进来。
        isSplit = false
        splitItems = []
        amountString = CurrencyFormatter.formatDecimal(amount: abs(tpl.amount), fractionDigits: 2)
        note = tpl.note ?? ""; selectedAccount = tpl.account; selectedToAccount = tpl.toAccount
        selectedCategory = tpl.category; selectedMember = tpl.member
        selectedMerchant = tpl.merchant; selectedProject = tpl.project
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        if displayMode {
            if isEditing {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { cancelEditing() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { save() }
                        .disabled(saveValidationError != nil)
                        .accessibilityIdentifier("mac-add-tx-save-button")
                }
            } else {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } }
                ToolbarItemGroup(placement: .primaryAction) {
                    HStack(spacing: 12) {
                        if let t = editing, canRefund(t) { Button("退款") { showRefundSheet = true } }
                        Button("编辑") { enterEditMode() }
                        Button("删除", role: .destructive) { deleteTarget = editing }
                    }
                }
            }
        }
    }

    private func enterEditMode() { withAnimation(.easeInOut(duration: 0.2)) { isEditing = true } }
    private func cancelEditing() {
        if let t = editing {
            type = t.type; amount = abs(t.amount); amountString = String(describing: abs(t.amount))
            note = t.note ?? ""; date = t.date; selectedAccount = t.account; selectedToAccount = t.toAccount
            selectedCategory = t.category; selectedMember = t.member; selectedMerchant = t.merchant
            selectedProject = t.project; lendingDirection = t.lendingDirection ?? .lendOut
            selectedCurrencyCode = t.currencyCode ?? t.account?.currencyCode ?? ledgerCurrencyCode
            isReimbursable = t.isReimbursable
            isSplit = t.isSplitParent
            if t.isSplitParent, let children = t.splitChildren {
                splitItems = Array(children).map { child in
                    SplitItemDraft(amount: abs(child.amount), category: child.category,
                                   note: child.note ?? "", member: child.member,
                                   merchant: child.merchant, project: child.project)
                }
            } else { splitItems = [] }
            if let paths = t.photoURLs, !paths.isEmpty {
                photoDataList = PhotoStorage.load(paths: paths)
            } else { photoDataList = [] }
        }
        withAnimation(.easeInOut(duration: 0.2)) { isEditing = false }
    }

    private func canRefund(_ t: Transaction) -> Bool {
        (t.type == .expense || t.type == .income) && t.refundGroupId == nil
    }

    // MARK: - Shared Numpad Popover

    /// Reusable Mac numpad popover. Use this for all amount inputs on Mac sheets.
    /// - Parameters:
    ///   - input: 键盘的输入状态；预填态下第一次按键整串替换
    ///   - amount: parsed Decimal, written on confirm
    ///   - amountString: formatted display string, written on confirm
    ///   - show: binding controlling popover visibility
    @ViewBuilder
    private func macNumpadPopover(
        input: Binding<AmountInputState>,
        amount: Binding<Decimal>,
        amountString: Binding<String>,
        show: Binding<Bool>
    ) -> some View {
        VStack(spacing: 8) {
            NumpadGrid(
                onDigit: { input.wrappedValue.appendDigit($0) },
                onDot: { input.wrappedValue.appendDot() },
                onDelete: { input.wrappedValue.backspace() },
                onClear: { input.wrappedValue.clear() }
            )
            .frame(width: 220)

            NumpadConfirmButton {
                // 显示串带千分位（"1,234.50"）：不剥掉逗号，Decimal(string:) 会在逗号处
                // 截断成 1 —— 预填后直接确认就会把金额悄悄改小。
                if let d = Decimal(string: input.wrappedValue.text.replacing(",", with: "")), d != 0 {
                    amount.wrappedValue = d
                    amountString.wrappedValue = CurrencyFormatter.formatDecimal(amount: d, fractionDigits: 2)
                }
                withAnimation(.easeInOut(duration: 0.2)) { show.wrappedValue = false }
            }
        }
        .padding(.top, 8)
    }

    private func deleteTx(_ t: Transaction) {
        if let paths = t.photoURLs, !paths.isEmpty { PhotoStorage.delete(paths: paths) }
        do { try appContainer.transactionService.deleteTransaction(t, context: modelContext); dismiss() }
        catch { errorMessage = error.localizedDescription; showErrorAlert = true }
    }

    // MARK: - Data

    private func loadPhotoData() {
        Task {
            var datas: [Data] = []
            for item in selectedPhotos { if let data = try? await item.loadTransferable(type: Data.self) { datas.append(data) } }
            photoDataList = datas
        }
    }

    private var ledgerCurrencyCode: String { appContainer.currentLedger?.defaultCurrencyCode ?? "CNY" }
    private var activeCurrency: String { selectedCurrencyCode.isEmpty ? ledgerCurrencyCode : selectedCurrencyCode }

    private func fetchExchangeRate() {
        guard activeCurrency != ledgerCurrencyCode, let svc = appContainer.exchangeRateService else { return }
        Task {
            if let er = try? await svc.fetchRate(from: ledgerCurrencyCode, to: activeCurrency, context: modelContext) {
                exchangeRate = Decimal(er.rate); convertedAmount = amount * Decimal(er.rate)
            }
        }
    }

    private func currencyName(_ code: String) -> String {
        switch code {
        case "CNY": "人民币"; case "USD": "美元"; case "EUR": "欧元"; case "JPY": "日元"
        case "GBP": "英镑"; case "HKD": "港币"; case "AUD": "澳元"; case "CAD": "加元"
        case "KRW": "韩元"; case "TWD": "新台币"; case "SGD": "新加坡元"; case "CHF": "瑞士法郎"
        case "NZD": "新西兰元"; case "THB": "泰铢"; case "MYR": "马币"; case "INR": "印度卢比"
        default: code
        }
    }

    private func loadData() {
        guard let ledger = appContainer.currentLedger else { return }
        accounts = (try? appContainer.accountService.fetchAccounts(for: ledger, context: modelContext)) ?? []
        loadCategories()
        members = (try? appContainer.memberService.fetchMembers(for: ledger, context: modelContext))?.filter(\.isActive) ?? []
        merchants = (try? appContainer.merchantService.fetchMerchants(for: ledger, context: modelContext))?.filter(\.isActive) ?? []
        projects = (try? appContainer.projectService.fetchProjects(for: ledger, context: modelContext))?.filter(\.isActive) ?? []
        templates = (try? appContainer.templateService.fetchTemplates(for: ledger, context: modelContext)) ?? []
        if type == .income {
            let all = (try? appContainer.transactionService.fetchTransactions(for: ledger, context: modelContext, filters: nil)) ?? []
            pendingExpenses = all.filter { $0.type == .expense && $0.isReimbursable && $0.reimbursementStatus == .pending }
        }
    }

    private func loadCategories() {
        guard let ledger = appContainer.currentLedger else { return }
        categories = (try? appContainer.categoryService.fetchCategories(for: ledger, type: type, context: modelContext)) ?? []
    }

    /// 新增记账时，自动填充最近一次选择的账户、分类、成员
    private func prefillRecentSelections() {
        if let recentAccountID = UserDefaults.standard.stringArray(forKey: "recent_account")?.first,
           let account = accounts.first(where: { "\($0.id)" == recentAccountID }) {
            selectedAccount = account
        }
        if let recentCategoryID = UserDefaults.standard.stringArray(forKey: "recent_category")?.first,
           let category = categories.first(where: { "\($0.id)" == recentCategoryID }) {
            selectedCategory = category
        }
        if let recentMemberID = UserDefaults.standard.stringArray(forKey: "recent_member")?.first,
           let member = members.first(where: { "\($0.id)" == recentMemberID }) {
            selectedMember = member
        }
    }

    private func loadPendingReimbursement() {
        guard type == .income, let ledger = appContainer.currentLedger else { pendingExpenses = []; return }
        let all = (try? appContainer.transactionService.fetchTransactions(for: ledger, context: modelContext, filters: nil)) ?? []
        pendingExpenses = all.filter { $0.type == .expense && $0.isReimbursable && $0.reimbursementStatus == .pending }
    }

    private func syncReimbursementAmount() {
        guard !selectedExpenseIDs.isEmpty, editing == nil else { return }
        amount = selectedReimbursementTotal
        amountString = CurrencyFormatter.formatDecimal(amount: amount, fractionDigits: 2)
    }

    private func onTypeChange() {
        loadCategories(); loadPendingReimbursement(); destAmount = 0; destAmountString = "0.00"
    }

    private func onAccountChange() {
        loadPendingLendingTx()
        if editing == nil {
            selectedCurrencyCode = selectedAccount?.currencyCode ?? ledgerCurrencyCode
            exchangeRate = nil
            convertedAmount = nil
            if activeCurrency != ledgerCurrencyCode { fetchExchangeRate() }
        }
    }

    private func onToAccountChange() {
        if lendingDirection == .repay { loadPendingLendingTx() }
        destAmount = 0; destAmountString = "0.00"
    }

    // MARK: - Save

    private func signingAmount(isRefund: Bool = false) -> Decimal { signedAmount(amount: amount, type: type, direction: type == .lending ? lendingDirection : nil, isRefund: isRefund) }

    /// 借贷/转账不使用 分类/成员/商家/项目（见 `TransactionType.allowsTagFields`），
    /// 但表单预填或切换类型之前，这四个 selectedXxx 可能已经有值。写库时以类型为准
    /// 过滤，而不是在 `onTypeChange()` 里清空状态：`applyTemplate` 在同一个函数里先写
    /// type 再写这四个字段，而 `.onChange` 要等视图更新才触发，届时读到的已经是模板的值。
    private func save() {
        guard let ledger = appContainer.currentLedger else { return }
        // 与按钮启用态共用同一套校验；保存入口是唯一真相。
        if let error = saveValidationError {
            errorMessage = error
            showErrorAlert = true
            return
        }
        if type == .lending,
           !AccountType.isValidLendingPair(selectedAccount?.type, selectedToAccount?.type) {
            errorMessage = String(localized: "借贷交易必须有且仅有一个借贷账户参与")
            showErrorAlert = true
            return
        }
        if let existing = editing {
            // Re-fetch to ensure we're working within the correct context
            let req = NSFetchRequest<Transaction>(entityName: "Transaction")
            req.predicate = NSPredicate(format: "id == %@", existing.id as CVarArg)
            req.fetchLimit = 1
            guard let t = (try? modelContext.fetch(req))?.first else { errorMessage = String(localized: "交易未找到"); showErrorAlert = true; return }

            // 改成转账：走服务层同步对侧腿（从普通交易转过来时会新建对侧腿）。
            if type == .transfer, let from = selectedAccount, let to = selectedToAccount {
                if let oldChildren = t.splitChildren {
                    for child in Array(oldChildren) { modelContext.delete(child) }
                }
                t.isSplitParent = false
                t.category = nil
                t.member = nil
                t.merchant = nil
                t.project = nil
                t.reimbursementStatus = .none
                t.reimbursedById = nil
                t.lendingDirection = nil
                t.lendingStatus = .none
                t.settledByLendingTransactionId = nil
                t.settledAmount = nil
                do {
                    try appContainer.transactionService.updateTransferCounterpart(
                        for: t, from: from, to: to, amount: amount,
                        destAmount: isCrossCurrencyTransfer ? destAmount : nil,
                        exchangeRate: isCrossCurrencyTransfer ? exchangeRate : nil,
                        date: date, note: note.isEmpty ? nil : note, ledger: ledger, context: modelContext
                    )
                    // 两腿照片保持一致
                    if let oldPaths = t.photoURLs, !oldPaths.isEmpty { PhotoStorage.delete(paths: oldPaths) }
                    t.photoURLs = photoDataList.isEmpty ? nil : PhotoStorage.save(photoDataList, transactionId: t.id)
                    if let gid = t.transferGroupId {
                        let pairReq = NSFetchRequest<Transaction>(entityName: "Transaction")
                        pairReq.predicate = NSPredicate(format: "transferGroupId == %@ AND id != %@", gid as CVarArg, t.id as CVarArg)
                        pairReq.fetchLimit = 1
                        if let paired = try? modelContext.fetch(pairReq).first {
                            if let oldPaths = paired.photoURLs, !oldPaths.isEmpty { PhotoStorage.delete(paths: oldPaths) }
                            paired.photoURLs = photoDataList.isEmpty ? nil : PhotoStorage.save(photoDataList, transactionId: paired.id)
                        }
                    }
                    t.modifiedAt = Date.now
                    try modelContext.save()
                    isEditing = false
                    NotificationCenter.default.post(name: .transactionDidChange, object: nil)
                } catch {
                    errorMessage = error.localizedDescription
                    showErrorAlert = true
                }
                return
            }

            // 从转账改成非转账：先删掉对侧腿，避免留下孤儿/单边转账。
            if existing.type == .transfer, existing.transferGroupId != nil {
                do { try appContainer.transactionService.removeTransferCounterpart(for: t, context: modelContext) }
                catch { errorMessage = error.localizedDescription; showErrorAlert = true; return }
            }

            // Basic fields
            t.type = type
            // 退款 amount 符号约定与普通交易相反，传 isRefund 让 signedAmount 跳过符号翻转
            t.amount = signingAmount(isRefund: t.refundGroupId != nil)
            t.note = note.isEmpty ? nil : note
            t.date = date; t.account = selectedAccount
            // 转账/借贷才有转入账户；普通收支不携带旧转账残留的 toAccount。
            t.toAccount = type == .lending ? selectedToAccount : nil
            t.category = type.allowsTagFields ? selectedCategory : nil
            t.member = type.allowsTagFields ? selectedMember : nil
            t.merchant = type.allowsTagFields ? selectedMerchant : nil
            t.project = type.allowsTagFields ? selectedProject : nil
            t.modifiedAt = Date.now

            appContainer.transactionService.applyCurrency(to: t, currencyCode: activeCurrency, exchangeRate: exchangeRate, ledgerCurrencyCode: ledgerCurrencyCode)

            // Split: delete old children, recreate
            if type == .expense {
                if let oldChildren = t.splitChildren {
                    for child in Array(oldChildren) { modelContext.delete(child) }
                }
                t.isSplitParent = isSplit
                if isSplit {
                    for item in splitItems {
                        let child = Transaction(type: .expense, amount: -abs(item.amount),
                            note: item.note.isEmpty ? nil : item.note, date: date, account: selectedAccount,
                            category: item.category, member: item.member, merchant: item.merchant,
                            project: item.project, parentTransaction: t, context: modelContext)
                        child.ledger = t.ledger
                        appContainer.transactionService.applyCurrency(to: child, currencyCode: activeCurrency, exchangeRate: exchangeRate, ledgerCurrencyCode: ledgerCurrencyCode)
                    }
                }
                t.reimbursementStatus = isReimbursable ? .pending : .none
            }

            // Lending: unlink old settled, relink new
            if type == .lending {
                t.lendingDirection = lendingDirection
                // Unlink previously settled lending
                let settledReq = NSFetchRequest<Transaction>(entityName: "Transaction")
                settledReq.predicate = NSPredicate(format: "settledByLendingTransactionId == %@", t.id as CVarArg)
                if let settled = try? modelContext.fetch(settledReq) {
                    for s in settled {
                        s.settledByLendingTransactionId = nil
                        s.settledAmount = 0; s.lendingStatus = .pending
                    }
                }
                if (lendingDirection == .collect || lendingDirection == .repay) && !selectedLendingIDs.isEmpty {
                    try? linkSettled(txID: t.id)
                }
            }

            // Income: unlink old reimbursed, relink new
            if type == .income {
                let reimbursedReq = NSFetchRequest<Transaction>(entityName: "Transaction")
                reimbursedReq.predicate = NSPredicate(format: "reimbursedById == %@", t.id as CVarArg)
                if let reimbursed = try? modelContext.fetch(reimbursedReq) {
                    for exp in reimbursed { exp.reimbursementStatus = .pending; exp.reimbursedById = nil }
                }
                if !selectedExpenseIDs.isEmpty { try? linkReimbursed(txID: t.id) }
            }

            // Photos: delete old, save new
            if let oldPaths = t.photoURLs, !oldPaths.isEmpty {
                PhotoStorage.delete(paths: oldPaths)
            }
            t.photoURLs = photoDataList.isEmpty ? nil : PhotoStorage.save(photoDataList, transactionId: t.id)

            do { try modelContext.save(); isEditing = false; NotificationCenter.default.post(name: .transactionDidChange, object: nil) }
            catch { errorMessage = error.localizedDescription; showErrorAlert = true }
        } else if let refundOriginal = refundingOriginal {
            // Refund: use the dedicated service method
            do {
                _ = try appContainer.transactionService.createRefund(for: refundOriginal, amount: amount, date: date, context: modelContext)
                dismiss()
            } catch { errorMessage = error.localizedDescription; showErrorAlert = true }
        } else {
            let signed = signingAmount()
            // 同上：`isSplit` 可能是在支出下打开、之后切到别的类型残留下来的。缺这个判定
            // 会在 UI 显示收入/借贷的情况下生成一笔 `type: .expense` 的拆分父交易。
            // 判定与 iOS `save()` 的 `isSplit && !splitItems.isEmpty && type == .expense` 对齐。
            if isSplit && !splitItems.isEmpty && type == .expense {
                let parent = Transaction(type: .expense, amount: signed, note: note.isEmpty ? nil : note,
                    date: date, account: selectedAccount, isSplitParent: true, context: modelContext)
                if isReimbursable { parent.reimbursementStatus = .pending }; parent.ledger = ledger
                if !photoDataList.isEmpty { parent.photoURLs = PhotoStorage.save(photoDataList, transactionId: parent.id) }
                for item in splitItems {
                    let child = Transaction(type: .expense, amount: -abs(item.amount), note: item.note.isEmpty ? nil : item.note,
                        date: date, account: selectedAccount, category: item.category, member: item.member,
                        merchant: item.merchant, project: item.project, parentTransaction: parent, context: modelContext)
                    child.ledger = ledger
                    appContainer.transactionService.applyCurrency(to: child, currencyCode: activeCurrency, exchangeRate: exchangeRate, ledgerCurrencyCode: ledgerCurrencyCode)
                }
                try? modelContext.save()
                NotificationCenter.default.post(name: .transactionDidChange, object: nil)
                dismiss()
            } else if type == .transfer, let from = selectedAccount, let to = selectedToAccount {
                let dAmount: Decimal? = isCrossCurrencyTransfer ? destAmount : nil
                do {
                    _ = try appContainer.transactionService.createTransfer(
                        from: from, to: to, amount: abs(amount), destAmount: dAmount,
                        date: date, note: note.isEmpty ? nil : note, ledger: ledger, context: modelContext
                    )
                    dismiss()
                } catch { errorMessage = error.localizedDescription; showErrorAlert = true }
            } else {
                let tx = Transaction(type: type, amount: signed, currencyCode: activeCurrency, note: note.isEmpty ? nil : note,
                    date: date, account: selectedAccount, toAccount: selectedToAccount,
                    category: type.allowsTagFields ? selectedCategory : nil, member: type.allowsTagFields ? selectedMember : nil,
                    merchant: type.allowsTagFields ? selectedMerchant : nil, project: type.allowsTagFields ? selectedProject : nil,
                    context: modelContext)
                appContainer.transactionService.applyCurrency(to: tx, currencyCode: activeCurrency, exchangeRate: exchangeRate, ledgerCurrencyCode: ledgerCurrencyCode)
                if type == .expense && isReimbursable { tx.reimbursementStatus = .pending }
                if type == .lending { tx.lendingDirection = lendingDirection; if lendingDirection == .lendOut || lendingDirection == .borrowIn { tx.lendingStatus = .pending } }
                if !photoDataList.isEmpty { tx.photoURLs = PhotoStorage.save(photoDataList, transactionId: tx.id) }
                do {
                    try appContainer.transactionService.createTransaction(tx, ledger: ledger, context: modelContext)
                    if type == .lending && (lendingDirection == .collect || lendingDirection == .repay) && !selectedLendingIDs.isEmpty { try linkSettled(txID: tx.id) }
                    if type == .income && !selectedExpenseIDs.isEmpty { try linkReimbursed(txID: tx.id) }
                    dismiss()
                } catch { errorMessage = error.localizedDescription; showErrorAlert = true }
            }
        }
    }

    private func linkReimbursed(txID: UUID) throws {
        for exp in pendingExpenses.filter({ selectedExpenseIDs.contains($0.id) }) { exp.reimbursementStatus = .reimbursed; exp.reimbursedById = txID }
        try modelContext.save()
    }

    private func loadPendingLendingTx() {
        guard type == .lending, let ledger = appContainer.currentLedger else { return }
        let all = (try? appContainer.transactionService.fetchTransactions(for: ledger, context: modelContext, filters: nil)) ?? []
        switch lendingDirection {
        case .collect: pendingLendingTransactions = all.filter { $0.lendingDirection == .lendOut && $0.lendingStatus == .pending && $0.toAccount?.id == selectedAccount?.id }
        case .repay: pendingLendingTransactions = all.filter { $0.lendingDirection == .borrowIn && $0.lendingStatus == .pending && $0.account?.id == selectedToAccount?.id }
        default: pendingLendingTransactions = []
        }
        selectedLendingIDs = Set(pendingLendingTransactions.map(\.id))
        // Auto-fill amount from selected pending total for new transactions
        if editing == nil, lendingDirection == .collect || lendingDirection == .repay {
            let total = pendingLendingTransactions.reduce(0) { $0 + max(0, abs($1.ledgerAmount) - $1.settledAmountInLedgerCurrency) }
            if total > 0 {
                amount = total
                amountString = CurrencyFormatter.formatDecimal(amount: amount, fractionDigits: 2)
            }
        }
    }

    private func updateAmountFromSelectedLending() {
        guard editing == nil else { return }
        let total = pendingLendingTransactions.filter { selectedLendingIDs.contains($0.id) }.reduce(0) { $0 + max(0, abs($1.ledgerAmount) - $1.settledAmountInLedgerCurrency) }
        amount = total
        amountString = CurrencyFormatter.formatDecimal(amount: amount, fractionDigits: 2)
    }

    private func linkSettled(txID: UUID) throws {
        var remaining = abs(signingAmount())
        for item in pendingLendingTransactions.filter({ selectedLendingIDs.contains($0.id) }).sorted(by: { $0.date < $1.date }) {
            guard remaining > 0 else { break }
            let debt = abs(item.amount); let paid = item.settledAmount ?? 0; let owed = debt - paid
            if remaining >= owed { item.settledAmount = debt; item.lendingStatus = .settled; remaining -= owed }
            else { item.settledAmount = paid + remaining; remaining = 0 }
            if item.settledByLendingTransactionId == nil { item.settledByLendingTransactionId = txID }
        }
        try modelContext.save()
    }
}

// MARK: - Mac Sheet Frame

extension View {
    func macSheetFrame() -> some View {
        self.frame(minWidth: 440, idealWidth: 460, minHeight: 440)
    }
}

// MARK: - macOS 27 兼容桥接

struct DeleteConfirmationModifier: ViewModifier {
    @Binding var deleteTarget: Transaction?
    let onDelete: (Transaction) -> Void

    func body(content: Content) -> some View {
        content
            .modifier(DeleteConfirmationAlertModifier(deleteTarget: $deleteTarget, onDelete: onDelete))
    }
}

private struct DeleteConfirmationAlertModifier: ViewModifier {
    @Binding var deleteTarget: Transaction?
    let onDelete: (Transaction) -> Void

    func body(content: Content) -> some View {
        if #available(macOS 27, *) {
            content.confirmationDialog("确认删除", isPresented: Binding(get: { deleteTarget != nil }, set: { if !$0 { deleteTarget = nil } })) {
                Button("删除", role: .destructive) { if let t = deleteTarget { onDelete(t) }; deleteTarget = nil }
            } message: { Text("此操作不可撤销") }
        } else {
            content.alert("确认删除", isPresented: Binding(get: { deleteTarget != nil }, set: { if !$0 { deleteTarget = nil } })) {
                Button("取消", role: .cancel) { deleteTarget = nil }
                Button("删除", role: .destructive) { if let t = deleteTarget { onDelete(t) }; deleteTarget = nil }
            } message: { Text("此操作不可撤销") }
        }
    }
}
