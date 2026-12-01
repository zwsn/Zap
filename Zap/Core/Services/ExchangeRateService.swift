import Foundation

public nonisolated enum CurrencyCode: String, Codable, Sendable {
    case usd = "USD"
    case usdt = "USDT"
}

public nonisolated struct ExchangeRateQuote: Codable, Equatable, Sendable {
    public let base: CurrencyCode
    public let target: String // "CNY"
    public let rate: Double
    public let source: String
    public let updatedAt: Date
}

public actor ExchangeRateService {
    public static let shared = ExchangeRateService()

    private let ttl: TimeInterval = 5 * 60 // 5 minutes
    private let session: URLSession
    private let cacheURL: URL
    private var memoryCache: [CurrencyCode: ExchangeRateQuote] = [:]
    private var inFlight: [CurrencyCode: Task<ExchangeRateQuote?, Never>] = [:]

    private init() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 6
        config.timeoutIntervalForResource = 8
        config.waitsForConnectivity = false
        self.session = URLSession(configuration: config)

        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("Zap", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.cacheURL = dir.appendingPathComponent("rates_cache.json")

        if let data = try? Data(contentsOf: cacheURL),
           let decoded = try? JSONDecoder().decode([CurrencyCode: ExchangeRateQuote].self, from: data) {
            self.memoryCache = decoded
        }
    }

    public func cachedQuote(for currency: CurrencyCode) -> ExchangeRateQuote? {
        memoryCache[currency]
    }

    public func isStale(_ quote: ExchangeRateQuote?) -> Bool {
        guard let quote else { return true }
        return Date().timeIntervalSince(quote.updatedAt) > ttl
    }

    public func fetchLatest(for currency: CurrencyCode, force: Bool = false) async -> ExchangeRateQuote? {
        if !force, let cached = memoryCache[currency], !isStale(cached) {
            return cached
        }
        if let existing = inFlight[currency] {
            return await existing.value
        }

        let task = Task<ExchangeRateQuote?, Never> {
            let fetched: ExchangeRateQuote?
            switch currency {
            case .usd:
                fetched = await fetchUSDCNY()
            case .usdt:
                fetched = await fetchUSDTCNY()
            }
            if let fetched {
                self.storeQuote(fetched)
                return fetched
            }
            return self.cachedQuote(for: currency)
        }

        inFlight[currency] = task
        let result = await task.value
        inFlight[currency] = nil
        return result
    }

    private func storeQuote(_ quote: ExchangeRateQuote) {
        memoryCache[quote.base] = quote
        if let data = try? JSONEncoder().encode(memoryCache) {
            try? data.write(to: cacheURL, options: .atomic)
        }
    }

    // MARK: - USD -> CNY

    private func fetchUSDCNY() async -> ExchangeRateQuote? {
        // Primary: open.er-api.com
        if let rate = await fetchOpenERAPI() {
            return ExchangeRateQuote(base: .usd, target: "CNY", rate: rate, source: "ExchangeRate-API", updatedAt: Date())
        }
        // Fallback: frankfurter.dev
        if let rate = await fetchFrankfurter() {
            return ExchangeRateQuote(base: .usd, target: "CNY", rate: rate, source: "Frankfurter", updatedAt: Date())
        }
        return nil
    }

    private func fetchOpenERAPI() async -> Double? {
        guard let url = URL(string: "https://open.er-api.com/v6/latest/USD") else { return nil }
        guard let (data, response) = try? await session.data(from: url),
              let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else { return nil }
        struct Payload: Decodable {
            let rates: [String: Double]?
        }
        let decoded = try? JSONDecoder().decode(Payload.self, from: data)
        return decoded?.rates?["CNY"]
    }

    private func fetchFrankfurter() async -> Double? {
        guard let url = URL(string: "https://api.frankfurter.dev/v1/latest?from=USD&to=CNY") else { return nil }
        guard let (data, response) = try? await session.data(from: url),
              let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else { return nil }
        struct Payload: Decodable {
            let rates: [String: Double]?
        }
        let decoded = try? JSONDecoder().decode(Payload.self, from: data)
        return decoded?.rates?["CNY"]
    }

    // MARK: - USDT -> CNY

    private func fetchUSDTCNY() async -> ExchangeRateQuote? {
        // Primary: CoinGecko
        if let rate = await fetchCoinGeckoUSDT() {
            return ExchangeRateQuote(base: .usdt, target: "CNY", rate: rate, source: "CoinGecko", updatedAt: Date())
        }
        // Fallback 1: CryptoCompare
        if let rate = await fetchCryptoCompareUSDT() {
            return ExchangeRateQuote(base: .usdt, target: "CNY", rate: rate, source: "CryptoCompare", updatedAt: Date())
        }
        // Fallback 2: USD/CNY reference if crypto APIs are blocked on network
        if let usdQuote = await fetchUSDCNY() {
            return ExchangeRateQuote(
                base: .usdt,
                target: "CNY",
                rate: usdQuote.rate,
                source: "\(usdQuote.source) (USD参考)",
                updatedAt: usdQuote.updatedAt
            )
        }
        return nil
    }

    private func fetchCoinGeckoUSDT() async -> Double? {
        guard let url = URL(string: "https://api.coingecko.com/api/v3/simple/price?ids=tether&vs_currencies=cny") else {
            return nil
        }
        guard let (data, response) = try? await session.data(from: url),
              let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else { return nil }
        struct Payload: Decodable {
            let tether: [String: Double]?
        }
        let decoded = try? JSONDecoder().decode(Payload.self, from: data)
        return decoded?.tether?["cny"]
    }

    private func fetchCryptoCompareUSDT() async -> Double? {
        guard let url = URL(string: "https://min-api.cryptocompare.com/data/price?fsym=USDT&tsyms=CNY") else {
            return nil
        }
        guard let (data, response) = try? await session.data(from: url),
              let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else { return nil }
        let decoded = try? JSONDecoder().decode([String: Double].self, from: data)
        return decoded?["CNY"]
    }
}
