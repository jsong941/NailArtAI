import StoreKit
import SwiftUI
import Combine
import Security

@MainActor
class SubscriptionManager: ObservableObject {

    static let shared = SubscriptionManager()

    // MARK: - Constants

    static let proMonthlyID   = "com.nominail.pro.monthly2"
    static let starterPackID  = "com.nominail.starter.pack"
    static let valuePackID    = "com.nominail.value.pack"

    static let monthlyLimit   = 40
    static let freeLimit      = 5
    static let starterPackGen = 5
    static let valuePackGen   = 15

    private static let keychainService  = "com.nominail.app"
    private static let freeGenKey       = "freeGenerationsUsed"
    private static let packBalanceKey   = "packGenerationsBalance"
    private static let monthlyUsedKey   = "monthlyGenerationsUsed"
    private static let cycleMonthKey    = "cycleMonth"
    private static let cycleYearKey     = "cycleYear"
    private static let creditedTransactionsKey = "creditedTransactionIDs"

    // MARK: - Published State

    @Published var isSubscribed = false
    @Published var products: [Product] = []
    @Published var isPurchasing = false
    @Published var purchaseMessage: String?

    // MARK: - Persistent Counters

    // freeGenerationsUsed is stored in Keychain so it survives app deletion/reinstall
    var freeGenerationsUsed: Int {
        get { keychainReadInt(Self.freeGenKey) ?? 0 }
        set {
            objectWillChange.send()
            keychainWriteInt(Self.freeGenKey, value: newValue)
        }
    }

    var packGenerationsBalance: Int {
        get { keychainReadInt(Self.packBalanceKey) ?? 0 }
        set { objectWillChange.send(); keychainWriteInt(Self.packBalanceKey, value: newValue) }
    }

    var monthlyGenerationsUsed: Int {
        get { keychainReadInt(Self.monthlyUsedKey) ?? 0 }
        set { objectWillChange.send(); keychainWriteInt(Self.monthlyUsedKey, value: newValue) }
    }

    var cycleMonth: Int {
        get { keychainReadInt(Self.cycleMonthKey) ?? Calendar.current.component(.month, from: Date()) }
        set { keychainWriteInt(Self.cycleMonthKey, value: newValue) }
    }

    var cycleYear: Int {
        get { keychainReadInt(Self.cycleYearKey) ?? Calendar.current.component(.year, from: Date()) }
        set { keychainWriteInt(Self.cycleYearKey, value: newValue) }
    }

    // MARK: - Lifecycle

    private var transactionListenerTask: Task<Void, Never>?

    init() {
        // One-time migration: move all counters from UserDefaults → Keychain
        // so they survive app deletion and reinstall.
        let migrations: [(String, String)] = [
            ("freeGenerationsUsed",    Self.freeGenKey),
            ("packGenerationsBalance", Self.packBalanceKey),
            ("monthlyGenerationsUsed", Self.monthlyUsedKey),
            ("cycleMonth",             Self.cycleMonthKey),
            ("cycleYear",              Self.cycleYearKey)
        ]
        for (udKey, kcKey) in migrations {
            if keychainReadInt(kcKey) == nil {
                let legacy = UserDefaults.standard.integer(forKey: udKey)
                keychainWriteInt(kcKey, value: legacy)
            }
        }

        transactionListenerTask = listenForTransactions()
        Task {
            await loadProducts()
            await refreshSubscriptionStatus()
        }
    }

    deinit {
        transactionListenerTask?.cancel()
    }

    // MARK: - Generation Access

    var canGenerate: Bool {
        if isSubscribed {
            resetCycleIfNeeded()
            return monthlyGenerationsUsed < Self.monthlyLimit || packGenerationsBalance > 0
        }
        return freeGenerationsUsed < Self.freeLimit || packGenerationsBalance > 0
    }

    var generationsRemaining: Int {
        if isSubscribed {
            resetCycleIfNeeded()
            return max(0, Self.monthlyLimit - monthlyGenerationsUsed) + packGenerationsBalance
        }
        let freeLeft = max(0, Self.freeLimit - freeGenerationsUsed)
        return freeLeft + packGenerationsBalance
    }

    func recordGeneration() {
        if isSubscribed && monthlyGenerationsUsed < Self.monthlyLimit {
            monthlyGenerationsUsed += 1
        } else if !isSubscribed && freeGenerationsUsed < Self.freeLimit {
            freeGenerationsUsed += 1
        } else if packGenerationsBalance > 0 {
            packGenerationsBalance -= 1
        }
    }

    // MARK: - Cycle Reset

    private func resetCycleIfNeeded() {
        let now   = Date()
        let month = Calendar.current.component(.month, from: now)
        let year  = Calendar.current.component(.year,  from: now)
        if month != cycleMonth || year != cycleYear {
            monthlyGenerationsUsed = 0
            cycleMonth = month
            cycleYear  = year
        }
    }

    // MARK: - StoreKit

    func loadProducts() async {
        do {
            products = try await Product.products(for: [
                Self.proMonthlyID,
                Self.starterPackID,
                Self.valuePackID
            ])
        } catch {
            print("[StoreKit] Failed to load products: \(error)")
        }
    }

    func product(for id: String) -> Product? {
        products.first { $0.id == id }
    }

    /// Returns true once the purchase is complete and credited.
    func purchase(productID: String) async -> Bool {
        isPurchasing = true
        purchaseMessage = nil
        defer { isPurchasing = false }
        if product(for: productID) == nil { await loadProducts() }
        guard let product = product(for: productID) else {
            purchaseMessage = "Couldn't reach the App Store. Check your connection and try again."
            return false
        }
        do {
            switch try await product.purchase() {
            case .success(let verification):
                await complete(try checkVerified(verification))
                return true
            case .pending:
                purchaseMessage = "Your purchase is waiting for approval. It will be added automatically once it's approved."
            case .userCancelled:
                break
            @unknown default:
                break
            }
        } catch StoreKitError.userCancelled {
        } catch {
            print("[StoreKit] Purchase failed: \(error)")
            purchaseMessage = "Your purchase couldn't be completed. Please try again."
        }
        return false
    }

    func restorePurchases() async {
        do {
            try await AppStore.sync()
        } catch StoreKitError.userCancelled {
            return
        } catch {
            print("[StoreKit] Restore failed: \(error)")
            purchaseMessage = "Couldn't restore purchases. Please try again."
            return
        }
        await refreshSubscriptionStatus()
        if !isSubscribed {
            purchaseMessage = "No active subscription found. Generation packs can't be restored."
        }
    }

    // Credits before finishing: StoreKit redelivers unfinished transactions, so an
    // interruption can't lose a paid pack, and the saved IDs stop it being credited twice.
    private func complete(_ transaction: StoreKit.Transaction) async {
        if transaction.revocationDate == nil {
            creditPack(transaction)
        }
        await transaction.finish()
        await refreshSubscriptionStatus()
    }

    private func creditPack(_ transaction: StoreKit.Transaction) {
        let generations: Int
        switch transaction.productID {
        case Self.starterPackID: generations = Self.starterPackGen
        case Self.valuePackID:   generations = Self.valuePackGen
        default: return
        }
        let id = String(transaction.id)
        var credited = UserDefaults.standard.stringArray(forKey: Self.creditedTransactionsKey) ?? []
        guard !credited.contains(id) else { return }
        packGenerationsBalance += generations * transaction.purchasedQuantity
        credited.append(id)
        UserDefaults.standard.set(credited, forKey: Self.creditedTransactionsKey)
    }

    func refreshSubscriptionStatus() async {
        var found = false
        for await result in Transaction.currentEntitlements {
            if let transaction = try? checkVerified(result),
               transaction.productID == Self.proMonthlyID,
               transaction.revocationDate == nil {
                found = true
                break
            }
        }
        isSubscribed = found
    }

    // MARK: - Transaction Listener

    private func listenForTransactions() -> Task<Void, Never> {
        Task { [weak self] in
            for await result in Transaction.updates {
                guard let self else { return }
                if let transaction = try? self.checkVerified(result) {
                    await self.complete(transaction)
                }
            }
        }
    }

    // MARK: - Verification

    nonisolated private func checkVerified<T>(_ result: VerificationResult<T>) throws -> T {
        switch result {
        case .unverified:
            throw StoreKitError.unknown
        case .verified(let value):
            return value
        }
    }

    // MARK: - Keychain Helpers

    private func keychainReadInt(_ key: String) -> Int? {
        let query: [String: Any] = [
            kSecClass as String:       kSecClassGenericPassword,
            kSecAttrService as String: Self.keychainService,
            kSecAttrAccount as String: key,
            kSecReturnData as String:  true,
            kSecMatchLimit as String:  kSecMatchLimitOne
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data,
              let str  = String(data: data, encoding: .utf8),
              let value = Int(str) else { return nil }
        return value
    }

    private func keychainWriteInt(_ key: String, value: Int) {
        let data = Data(String(value).utf8)
        let query: [String: Any] = [
            kSecClass as String:       kSecClassGenericPassword,
            kSecAttrService as String: Self.keychainService,
            kSecAttrAccount as String: key
        ]
        let attributes: [String: Any] = [kSecValueData as String: data]
        if SecItemUpdate(query as CFDictionary, attributes as CFDictionary) == errSecItemNotFound {
            var addQuery = query
            addQuery[kSecValueData as String] = data
            SecItemAdd(addQuery as CFDictionary, nil)
        }
    }
}
