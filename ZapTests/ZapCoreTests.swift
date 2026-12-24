import AppKit
import Foundation
import XCTest
@testable import Zap

final class ZapCoreTests: XCTestCase {

    // MARK: - MathEvaluator

    func testMathEvaluatorBasicAndPrecedence() {
        let eval = MathEvaluator.evaluate("(12.5 + 30) * 2")
        XCTAssertNotNil(eval)
        XCTAssertEqual(eval?.formattedResult, "85")
        XCTAssertEqual(eval?.copyText, "(12.5 + 30) × 2 = 85")
    }

    func testMathEvaluatorDecimalPrecisionAndFullWidth() {
        XCTAssertEqual(MathEvaluator.evaluate("0.1 + 0.2")?.formattedResult, "0.3")
        XCTAssertEqual(MathEvaluator.evaluate("（1,000 ＋ 500） ÷ 3")?.formattedResult, "500")
        XCTAssertEqual(MathEvaluator.evaluate("200 * 15%")?.formattedResult, "30")
        XCTAssertEqual(MathEvaluator.evaluate("-50%")?.formattedResult, "-0.5")
    }

    func testMathEvaluatorRejectsInvalidAndDivisionByZero() {
        XCTAssertNil(MathEvaluator.evaluate("42"))          // plain number, no operator
        XCTAssertNil(MathEvaluator.evaluate("10 / 0"))      // division by zero
        XCTAssertNil(MathEvaluator.evaluate("hello + 1"))
        // Exceeds Decimal.greatestFiniteMagnitude (~3.4e165) -> must safely return nil without crashing
        let huge = Array(repeating: "10000000000000000000000000000000000000", count: 5).joined(separator: "*")
        XCTAssertNil(MathEvaluator.evaluate(huge))
    }

    // MARK: - URLDetector

    func testURLDetectorRecognizesCommonFormats() {
        let github = URLDetector.detect("github.com/apple/swift")
        XCTAssertEqual(github?.url.absoluteString, "https://github.com/apple/swift")

        let local = URLDetector.detect("localhost:3000/api")
        XCTAssertEqual(local?.url.absoluteString, "http://localhost:3000/api")

        let ipv4 = URLDetector.detect("192.168.1.1:8080")
        XCTAssertEqual(ipv4?.url.absoluteString, "http://192.168.1.1:8080")

        let intranet = URLDetector.detect("nas.local:5000")
        XCTAssertEqual(intranet?.url.absoluteString, "http://nas.local:5000")

        let explicit = URLDetector.detect("https://claude.ai/chat")
        XCTAssertEqual(explicit?.url.absoluteString, "https://claude.ai/chat")
        XCTAssertEqual(explicit?.displayTitle, "claude.ai/chat")
    }

    func testURLDetectorRejectsNonURLs() {
        XCTAssertNil(URLDetector.detect("hello world"))
        XCTAssertNil(URLDetector.detect("1+2"))
        XCTAssertNil(URLDetector.detect("3.14"))
        XCTAssertNil(URLDetector.detect("javascript:alert(1)"))
        XCTAssertNil(URLDetector.detect("safari"))
    }

    // MARK: - FuzzyMatcher

    func testFuzzyMatcherRankingAndPinyin() {
        let apps = [
            AppItem(
                name: "微信",
                englishName: "WeChat",
                bundleIdentifier: "com.tencent.xinWeChat",
                path: "/Applications/WeChat.app",
                primaryKeys: ["微信", "wechat", "weixin"],
                acronymKeys: ["wx", "wc"]
            ),
            AppItem(
                name: "Visual Studio Code",
                englishName: "Visual Studio Code",
                bundleIdentifier: "com.microsoft.VSCode",
                path: "/Applications/Visual Studio Code.app",
                primaryKeys: ["visual studio code"],
                acronymKeys: ["vsc"]
            ),
            AppItem(
                name: "Safari",
                englishName: "Safari",
                bundleIdentifier: "com.apple.Safari",
                path: "/Applications/Safari.app",
                primaryKeys: ["safari"],
                acronymKeys: ["s"]
            )
        ]

        XCTAssertEqual(FuzzyMatcher.search(query: "wx", apps: apps, launchCounts: [:]).first?.name, "微信")
        XCTAssertEqual(FuzzyMatcher.search(query: "weixin", apps: apps, launchCounts: [:]).first?.name, "微信")
        XCTAssertEqual(FuzzyMatcher.search(query: "vsc", apps: apps, launchCounts: [:]).first?.name, "Visual Studio Code")
        XCTAssertTrue(FuzzyMatcher.search(query: "zzzznotfound", apps: apps, launchCounts: [:]).isEmpty)
    }

    // MARK: - WebSearchRule

    func testWebSearchRuleEncodingAndFallback() {
        let rule = WebSearchRule(name: "Google", keyword: " GG ", urlTemplate: "https://www.google.com/search?q={query}")
        XCTAssertEqual(rule.keyword, "gg")
        let url = rule.buildURL(for: "swift a&b=c")
        XCTAssertEqual(url?.absoluteString, "https://www.google.com/search?q=swift%20a%26b%3Dc")

        let noPlaceholder = WebSearchRule(name: "", keyword: "docs", urlTemplate: "https://example.com/q=")
        XCTAssertEqual(noPlaceholder.displayTitle, "example.com")
        XCTAssertEqual(noPlaceholder.buildURL(for: "abc")?.absoluteString, "https://example.com/q=abc")
    }

    // MARK: - LauncherEngine (including "gg " bugfix & Chrome Google fallback)

    func testWebSearchTrailingSpaceEntersActiveSearchMode() {
        let sampleApps = [
            AppItem(
                name: "Google Chrome",
                englishName: "Google Chrome",
                bundleIdentifier: "com.google.Chrome",
                path: "/Applications/Google Chrome.app",
                primaryKeys: ["google chrome"],
                acronymKeys: ["gc"]
            )
        ]

        // Trailing space after keyword must activate dedicated web search prompt without mixing apps
        let activePrompt = LauncherEngine.evaluateNonCurrency(
            rawInput: "gg ",
            apps: sampleApps,
            launchCounts: [:],
            webSearchRules: WebSearchRule.defaults
        )
        XCTAssertEqual(activePrompt.count, 1)
        if case .webSearch(let rule, let query) = activePrompt[0].kind {
            XCTAssertEqual(rule.keyword, "gg")
            XCTAssertEqual(query, "")
            XCTAssertTrue(activePrompt[0].title.contains("在 Google 中搜索"))
        } else {
            XCTFail("Expected .webSearch result for 'gg '")
        }

        // With search terms
        let withTerms = LauncherEngine.evaluateNonCurrency(
            rawInput: "gg swift concurrency",
            apps: sampleApps,
            launchCounts: [:],
            webSearchRules: WebSearchRule.defaults
        )
        XCTAssertEqual(withTerms.count, 1)
        if case .webSearch(let rule, let query) = withTerms[0].kind {
            XCTAssertEqual(rule.keyword, "gg")
            XCTAssertEqual(query, "swift concurrency")
        } else {
            XCTFail("Expected .webSearch result for 'gg swift concurrency'")
        }
    }

    func testFallbackGoogleSearchTriggersOnlyWhenNothingMatches() {
        let apps = [
            AppItem(
                name: "Safari",
                englishName: "Safari",
                bundleIdentifier: "com.apple.Safari",
                path: "/Applications/Safari.app",
                primaryKeys: ["safari"],
                acronymKeys: ["s"]
            )
        ]

        // Unmatched long query -> triggers Chrome Google Search fallback
        let unmatched = LauncherEngine.evaluateNonCurrency(
            rawInput: "如何排查 macOS NSPanel 阴影裁剪问题",
            apps: apps,
            launchCounts: [:],
            webSearchRules: WebSearchRule.defaults
        )
        XCTAssertEqual(unmatched.count, 1)
        if case .fallbackGoogleSearch(let query, let url) = unmatched[0].kind {
            XCTAssertEqual(query, "如何排查 macOS NSPanel 阴影裁剪问题")
            XCTAssertTrue(url.absoluteString.hasPrefix("https://www.google.com/search?q="))
        } else {
            XCTFail("Expected .fallbackGoogleSearch when nothing matches")
        }

        // Matched app -> must NOT include fallback Google search
        let matchedApp = LauncherEngine.evaluateNonCurrency(
            rawInput: "safari",
            apps: apps,
            launchCounts: [:],
            webSearchRules: WebSearchRule.defaults
        )
        XCTAssertFalse(matchedApp.contains {
            if case .fallbackGoogleSearch = $0.kind { return true }
            return false
        })

        // Matched calculator -> must NOT include fallback Google search
        let matchedCalc = LauncherEngine.evaluateNonCurrency(
            rawInput: "12 * 34",
            apps: apps,
            launchCounts: [:],
            webSearchRules: WebSearchRule.defaults
        )
        XCTAssertFalse(matchedCalc.contains {
            if case .fallbackGoogleSearch = $0.kind { return true }
            return false
        })
    }

    func testCurrencyParsingAndPlainCopyText() {
        XCTAssertEqual(LauncherEngine.parseCurrencyQuery("usd")?.currency, .usd)
        XCTAssertNil(LauncherEngine.parseCurrencyQuery("usd")?.amount)
        XCTAssertEqual(LauncherEngine.parseCurrencyQuery("usd 1000")?.amount, 1000)
        XCTAssertEqual(LauncherEngine.parseCurrencyQuery("usdt25.5")?.amount, 25.5)
        XCTAssertNil(LauncherEngine.parseCurrencyQuery("usd hello"))

        let query = LauncherEngine.parseCurrencyQuery("usd 1000")!
        let quote = ExchangeRateQuote(base: .usd, target: "CNY", rate: 7.25, source: "Test", updatedAt: Date())
        let results = LauncherEngine.buildCurrencyResults(query: query, quote: quote, isLoading: false, refreshFailed: true)
        XCTAssertEqual(results.count, 3)
        XCTAssertTrue(results[0].subtitle.contains("刷新失败"))
        // Display has grouping comma, copyText has NO grouping comma
        XCTAssertEqual(results[1].title, "7,250.00 CNY")
        if case .currency(_, let copyText) = results[1].kind {
            XCTAssertEqual(copyText, "7250.00")
        } else {
            XCTFail("Expected .currency result")
        }
    }

    // MARK: - ClipboardStore

    func testClipboardStoreSaveDedupPaginationCapAndCleanup() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ZapTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = ClipboardStore(directoryURL: tempDir, maxItemsCap: 5)

        // Blank text rejected
        let blankSaved = await store.saveText("   \n\t ")
        XCTAssertFalse(blankSaved)

        // Save 6 distinct items -> cap at 5
        for i in 1...6 {
            let ok = await store.saveText("item-\(i)")
            XCTAssertTrue(ok)
            try await Task.sleep(for: .milliseconds(5))
        }
        let total = await store.itemCount()
        XCTAssertEqual(total, 5)

        // Dedup bumps existing item to top without increasing count
        let dedup = await store.saveText("item-2")
        XCTAssertTrue(dedup)
        let afterDedupCount = await store.itemCount()
        XCTAssertEqual(afterDedupCount, 5)

        // Pagination check
        let page1 = await store.fetchPage(limit: 2, offset: 0)
        XCTAssertEqual(page1.totalMatchingCount, 5)
        XCTAssertTrue(page1.hasMore)
        XCTAssertEqual(page1.items.count, 2)
        XCTAssertEqual(page1.items.first?.textContent, "item-2")

        let page3 = await store.fetchPage(limit: 2, offset: 4)
        XCTAssertEqual(page3.items.count, 1)
        XCTAssertFalse(page3.hasMore)

        // Wildcard search escaping check
        let wildcardSaved = await store.saveText("100%_literal\\test")
        XCTAssertTrue(wildcardSaved)
        let wildcardMatches = await store.fetchItems(query: "100%_")
        XCTAssertEqual(wildcardMatches.count, 1)
        XCTAssertEqual(wildcardMatches.first?.textContent, "100%_literal\\test")

        // Image save + delete removes disk files
        let pngData = makeOneByOnePNG()
        let imgSaved = await store.saveImageData(pngData, isPNG: true)
        XCTAssertTrue(imgSaved)
        let images = await store.fetchItems(filter: .image)
        XCTAssertEqual(images.count, 1)
        let imgItem = try XCTUnwrap(images.first)
        let imgPath = store.imageURL(for: try XCTUnwrap(imgItem.imageFileName))
        XCTAssertTrue(FileManager.default.fileExists(atPath: imgPath.path))

        await store.deleteItem(id: imgItem.id)
        XCTAssertFalse(FileManager.default.fileExists(atPath: imgPath.path))

        // Oversized text rejected
        let oversized = String(repeating: "a", count: ClipboardStore.maxTextBytes + 10)
        let oversizedSaved = await store.saveText(oversized)
        XCTAssertFalse(oversizedSaved)
    }

    func testClipboardStoreSearchRanksExactPrefixBoundaryBeforeMiddle() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ZapTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = ClipboardStore(directoryURL: tempDir)
        let entriesInOrder = [
            "ABC",              // Tier 0 (older)
            "  abc\n",          // Tier 0 (newer)
            "ABC_older",        // Tier 1 (older)
            "ABC_newer",        // Tier 1 (newer)
            "foo_ABC_bar",      // Tier 2 (older)
            "hello ABC world",  // Tier 2 (newer)
            "xxABCyy"           // Tier 3 (newest)
        ]

        for entry in entriesInOrder {
            let saved = await store.saveText(entry)
            XCTAssertTrue(saved)
            try await Task.sleep(for: .milliseconds(5))
        }

        let expectedRanked = [
            "  abc\n",
            "ABC",
            "ABC_newer",
            "ABC_older",
            "hello ABC world",
            "foo_ABC_bar",
            "xxABCyy"
        ]

        let ranked = await store.fetchItems(query: "ABC").compactMap(\.textContent)
        XCTAssertEqual(ranked, expectedRanked)

        // Verify pagination preserves exact ranked order across pages
        let page1 = await store.fetchPage(query: "ABC", limit: 3, offset: 0)
        let page2 = await store.fetchPage(query: "ABC", limit: 3, offset: 3)
        let page3 = await store.fetchPage(query: "ABC", limit: 3, offset: 6)
        XCTAssertEqual(page1.totalMatchingCount, 7)
        XCTAssertEqual(page2.totalMatchingCount, 7)
        XCTAssertEqual(page3.totalMatchingCount, 7)
        XCTAssertTrue(page1.hasMore)
        XCTAssertTrue(page2.hasMore)
        XCTAssertFalse(page3.hasMore)
        let combined = (page1.items + page2.items + page3.items).compactMap(\.textContent)
        XCTAssertEqual(combined, expectedRanked)

        // Empty query keeps pure reverse-chronological order
        let unsearched = await store.fetchItems(query: "").compactMap(\.textContent)
        XCTAssertEqual(unsearched.first, "xxABCyy")
        XCTAssertEqual(unsearched.last, "ABC")

        // Literal LIKE wildcard characters rank exact > prefix > middle correctly
        let wildcardEntries = [
            "100%_",
            "100%_extra",
            "foo100%_bar"
        ]
        for entry in wildcardEntries {
            let saved = await store.saveText(entry)
            XCTAssertTrue(saved)
            try await Task.sleep(for: .milliseconds(5))
        }
        let wildcardRanked = await store.fetchItems(query: "100%_").compactMap(\.textContent)
        XCTAssertEqual(wildcardRanked, ["100%_", "100%_extra", "foo100%_bar"])
    }

    // MARK: - InputSourceSwitcher & FloatingPanel Input Session

    func testInputSourceSwitcherHandlesEnabledOrIMEOnlyEnvironment() {
        // When an ASCII keyboard layout is enabled, returns its non-empty ID;
        // when only a bilingual IME (e.g. Rime/Squirrel) is enabled, safely returns nil instead of failing.
        if let asciiID = InputSourceSwitcher.preferredASCIIInputSourceID() {
            XCTAssertFalse(asciiID.isEmpty)
        }
    }

    func testFloatingPanelResetInputSessionCreatesFreshFieldEditorAndInputContext() {
        let panel = FloatingPanel(contentRect: NSRect(x: 0, y: 0, width: 400, height: 80))
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 380, height: 40))
        panel.contentView?.addSubview(field)

        XCTAssertTrue(panel.makeFirstResponder(field))
        let firstEditor = panel.fieldEditor(false, for: field) as? NSTextView
        XCTAssertNotNil(firstEditor)
        let firstEditorID = firstEditor.map(ObjectIdentifier.init)
        let firstContextID = firstEditor?.inputContext.map(ObjectIdentifier.init)

        panel.resetInputSession()
        XCTAssertNil(panel.fieldEditor(false, for: field))

        XCTAssertTrue(panel.makeFirstResponder(field))
        let secondEditor = panel.fieldEditor(false, for: field) as? NSTextView
        XCTAssertNotNil(secondEditor)
        XCTAssertNotEqual(secondEditor.map(ObjectIdentifier.init), firstEditorID)
        if let firstContextID, let secondContextID = secondEditor?.inputContext.map(ObjectIdentifier.init) {
            XCTAssertNotEqual(secondContextID, firstContextID)
        }
        panel.resetInputSession()
    }

    // MARK: - UpdateChecker

    func testUpdateCheckerVersionComparison() {
        XCTAssertTrue(UpdateChecker.isNewerVersion("1.5", than: "1.4"))
        XCTAssertTrue(UpdateChecker.isNewerVersion("v1.10", than: "1.9"))
        XCTAssertTrue(UpdateChecker.isNewerVersion("V2.0", than: "1.99"))
        XCTAssertTrue(UpdateChecker.isNewerVersion("1.4.1", than: "1.4"))
        XCTAssertFalse(UpdateChecker.isNewerVersion("1.4", than: "1.4"))
        XCTAssertFalse(UpdateChecker.isNewerVersion("v1.4.0", than: "1.4"))
        XCTAssertFalse(UpdateChecker.isNewerVersion("1.3", than: "1.4"))
    }

    // MARK: - Panel Recent Session Memory

    func testLauncherViewModelPreservesQueryWithinTimeoutAndClearsAfter() {
        let vm = LauncherViewModel()
        vm.query = "12 * 34"
        XCTAssertFalse(vm.results.isEmpty)

        let hideTime = Date(timeIntervalSince1970: 1_000)
        vm.markHidden(at: hideTime)

        // Within 5s window -> preserved & auto-selected
        vm.prepareForDisplay(now: hideTime.addingTimeInterval(3.0), preserveEnabled: true, preserveDuration: 5.0)
        XCTAssertEqual(vm.query, "12 * 34")
        XCTAssertFalse(vm.results.isEmpty)
        XCTAssertTrue(vm.selectAllOnFocus)

        // Disabled -> cleared immediately even within 1s
        vm.markHidden(at: hideTime)
        vm.prepareForDisplay(now: hideTime.addingTimeInterval(1.0), preserveEnabled: false, preserveDuration: 5.0)
        XCTAssertEqual(vm.query, "")
        XCTAssertTrue(vm.results.isEmpty)
        XCTAssertFalse(vm.selectAllOnFocus)

        // Custom 15s window -> 10s preserved, 16s cleared
        vm.query = "100 + 50"
        vm.markHidden(at: hideTime)
        vm.prepareForDisplay(now: hideTime.addingTimeInterval(10.0), preserveEnabled: true, preserveDuration: 15.0)
        XCTAssertEqual(vm.query, "100 + 50")
        XCTAssertTrue(vm.selectAllOnFocus)

        vm.markHidden(at: hideTime)
        vm.prepareForDisplay(now: hideTime.addingTimeInterval(16.0), preserveEnabled: true, preserveDuration: 15.0)
        XCTAssertEqual(vm.query, "")
        XCTAssertTrue(vm.results.isEmpty)
        XCTAssertFalse(vm.selectAllOnFocus)
    }

    func testClipboardViewModelPreservesFilterAndQueryWithinTimeout() {
        let vm = ClipboardViewModel()
        vm.searchQuery = "docker"
        vm.filter = .text

        let hideTime = Date(timeIntervalSince1970: 2_000)
        vm.markHidden(at: hideTime)

        // Within 5s -> preserved
        vm.prepareForDisplay(now: hideTime.addingTimeInterval(4.5), preserveEnabled: true, preserveDuration: 5.0)
        XCTAssertEqual(vm.searchQuery, "docker")
        XCTAssertEqual(vm.filter, .text)
        XCTAssertTrue(vm.selectAllOnFocus)

        // Past 5s -> reset
        vm.markHidden(at: hideTime)
        vm.prepareForDisplay(now: hideTime.addingTimeInterval(5.5), preserveEnabled: true, preserveDuration: 5.0)
        XCTAssertEqual(vm.searchQuery, "")
        XCTAssertEqual(vm.filter, .all)
        XCTAssertFalse(vm.selectAllOnFocus)
    }

    private func makeOneByOnePNG() -> Data {
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: 2,
            pixelsHigh: 2,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )!
        rep.setColor(.systemBlue, atX: 0, y: 0)
        return rep.representation(using: .png, properties: [:])!
    }
}
