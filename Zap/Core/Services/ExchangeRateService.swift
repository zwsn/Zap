import Foundation
import OSLog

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

public nonisolated struct ExchangeRateFetchResult: Equatable, Sendable {
    public let quote: ExchangeRateQuote?
    public let didFailRefresh: Bool
}

public actor ExchangeRateService {
    public static let shared = ExchangeRateService()

    private let logger = Logger(subsystem: "com.h3r4.zap", category: "ExchangeRate")
    private let ttl: TimeInterval = 5 * 60 // 5 minutes
    private let session: URLSession
    private let cacheURL: URL
    private var memoryCache: [CurrencyCode: ExchangeRateQuote] = [:]
    private var inFlight: [CurrencyCode: Task<ExchangeRateFetchResult, Never>] = [:]

    private init() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 4
        config.timeoutIntervalForResource = 5
        config.waitsForConnectivity = false
        self.session = URLSession(configuration: config)

        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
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

    public func fetchLatest(for currency: CurrencyCode, force: Bool = false) async -> ExchangeRateFetchResult {
        if !force, let cached = memoryCache[currency], !isStale(cached) {
            return ExchangeRateFetchResult(quote: cached, didFailRefresh: false)
        }
        if let existing = inFlight[currency] {
            return await existing.value
        }

        let task = Task<ExchangeRateFetchResult, Never> {
            let fetched: ExchangeRateQuote?
            switch currency {
            case .usd:
                fetched = await fetchUSDCNY()
            case .usdt:
                fetched = await fetchUSDTCNY()
            }
            if let fetched {
                self.storeQuote(fetched)
                return ExchangeRateFetchResult(quote: fetched, didFailRefresh: false)
            }
            self.logger.warning("Failed to refresh \(currency.rawValue, privacy: .public) exchange rate; falling back to cache")
            return ExchangeRateFetchResult(quote: self.cachedQuote(for: currency), didFailRefresh: true)
        }

        inFlight[currency] = task
        let result = await task.value
        inFlight[currency] = nil
        return result
    }

    private func storeQuote(_ quote: ExchangeRateQuote) {
        memoryCache[quote.base] = quote
        do {
            let data = try JSONEncoder().encode(memoryCache)
            try data.write(to: cacheURL, options: .atomic)
        } catch {
            logger.error("Failed to persist exchange rate cache: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: - Concurrent Race Helper

    private func firstValidQuote(from providers: [@Sendable () async -> ExchangeRateQuote?]) async -> ExchangeRateQuote? {
        await withTaskGroup(of: ExchangeRateQuote?.self) { group in
            for provider in providers {
                group.addTask {
                    await provider()
                }
            }
            for await result in group {
                if let quote = result, quote.rate.isFinite, quote.rate > 0 {
                    group.cancelAll()
                    return quote
                }
            }
            return nil
        }
    }

    // MARK: - USD -> CNY

    private func fetchUSDCNY() async -> ExchangeRateQuote? {
        let session = self.session
        return await firstValidQuote(from: [
            {
                guard let rate = await Self.fetchOpenERAPI(session: session) else { return nil }
                return ExchangeRateQuote(base: .usd, target: "CNY", rate: rate, source: "ExchangeRate-API", updatedAt: Date())
            },
            {
                guard let rate = await Self.fetchFrankfurter(session: session) else { return nil }
                return ExchangeRateQuote(base: .usd, target: "CNY", rate: rate, source: "Frankfurter", updatedAt: Date())
            }
        ])
    }

    private static func fetchOpenERAPI(session: URLSession) async -> Double? {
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

    private static func fetchFrankfurter(session: URLSession) async -> Double? {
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
        let session = self.session
        // Race dedicated crypto price sources first in parallel
        if let cryptoQuote = await firstValidQuote(from: [
            {
                guard let rate = await Self.fetchCoinGeckoUSDT(session: session) else { return nil }
                return ExchangeRateQuote(base: .usdt, target: "CNY", rate: rate, source: "CoinGecko", updatedAt: Date())
            },
            {
                guard let rate = await Self.fetchCryptoCompareUSDT(session: session) else { return nil }
                return ExchangeRateQuote(base: .usdt, target: "CNY", rate: rate, source: "CryptoCompare", updatedAt: Date())
            }
        ]) {
            return cryptoQuote
        }

        // Fallback: USD/CNY reference if crypto APIs are unreachable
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

    private static func fetchCoinGeckoUSDT(session: URLSession) async -> Double? {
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

    private static func fetchCryptoCompareUSDT(session: URLSession) async -> Double? {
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
