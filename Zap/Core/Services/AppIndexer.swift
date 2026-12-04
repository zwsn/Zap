import Foundation

public actor AppIndexer {
    public static let shared = AppIndexer()

    private let launchCountsKey = "zap.appLaunchCounts"
    private var cachedApps: [AppItem] = []
    private var launchCounts: [String: Int] = [:]
    private var directorySources: [DispatchSourceFileSystemObject] = []
    private var debounceTask: Task<Void, Never>?
    private var onAppsDidChange: (@Sendable () -> Void)?

    private init() {
        self.launchCounts = UserDefaults.standard.dictionary(forKey: "zap.appLaunchCounts") as? [String: Int] ?? [:]
    }

    public func setOnAppsDidChange(_ handler: (@Sendable () -> Void)?) {
        self.onAppsDidChange = handler
    }

    public func start() async {
        await refresh()
        setupWatchers()
    }

    public func snapshot() -> (apps: [AppItem], launchCounts: [String: Int]) {
        (cachedApps, launchCounts)
    }

    public func recordLaunch(appID: String) {
        launchCounts[appID, default: 0] += 1
        UserDefaults.standard.set(launchCounts, forKey: launchCountsKey)
    }

    public func refresh() async {
        let scanned = await Task.detached(priority: .utility) {
            Self.scanApplications()
        }.value
        cachedApps = scanned
        onAppsDidChange?()
    }

    private func setupWatchers() {
        stopWatchers()
        let homeApps = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications").path
        let watchedDirs = ["/Applications", homeApps]

        for dir in watchedDirs {
            let fd = open(dir, O_EVTONLY)
            guard fd >= 0 else { continue }
            let source = DispatchSource.makeFileSystemObjectSource(
                fileDescriptor: fd,
                eventMask: [.write, .rename, .delete],
                queue: DispatchQueue.global(qos: .utility)
            )
            source.setEventHandler { [weak self] in
                guard let self else { return }
                Task { await self.scheduleDebouncedRefresh() }
            }
            source.setCancelHandler {
                close(fd)
            }
            source.resume()
            directorySources.append(source)
        }
    }

    private func stopWatchers() {
        for source in directorySources {
            source.cancel()
        }
        directorySources.removeAll()
    }

    private func scheduleDebouncedRefresh() {
        debounceTask?.cancel()
        debounceTask = Task {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            await refresh()
        }
    }

    private static func scanApplications() -> [AppItem] {
        let fm = FileManager.default
        let homeApps = fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications").path

        let roots: [(path: String, maxDepth: Int)] = [
            ("/Applications", 2),
            ("/System/Applications", 2),
            ("/System/Applications/Utilities", 1),
            ("/System/Library/CoreServices/Applications", 1),
            (homeApps, 2)
        ]

        var seenPaths = Set<String>()
        var items: [AppItem] = []

        func collect(dirPath: String, depth: Int, maxDepth: Int) {
            guard depth <= maxDepth else { return }
            guard let entries = try? fm.contentsOfDirectory(atPath: dirPath) else { return }

            for entry in entries {
                if entry.hasPrefix(".") { continue }
                let fullPath = (dirPath as NSString).appendingPathComponent(entry)

                if entry.hasSuffix(".app") {
                    let resolved = (fullPath as NSString).resolvingSymlinksInPath
                    guard !seenPaths.contains(resolved) else { continue }
                    seenPaths.insert(resolved)
                    if let item = buildAppItem(atPath: fullPath) {
                        items.append(item)
                    }
                } else if depth < maxDepth {
                    var isDir: ObjCBool = false
                    if fm.fileExists(atPath: fullPath, isDirectory: &isDir), isDir.boolValue {
                        collect(dirPath: fullPath, depth: depth + 1, maxDepth: maxDepth)
                    }
                }
            }
        }

        for root in roots {
            collect(dirPath: root.path, depth: 0, maxDepth: root.maxDepth)
        }

        // Essential CoreServices apps
        let coreApps = [
            "/System/Library/CoreServices/Finder.app"
        ]
        for path in coreApps where fm.fileExists(atPath: path) && !seenPaths.contains(path) {
            seenPaths.insert(path)
            if let item = buildAppItem(atPath: path) {
                items.append(item)
            }
        }

        items.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        return items
    }

    private static func buildAppItem(atPath path: String) -> AppItem? {
        let fm = FileManager.default
        let url = URL(fileURLWithPath: path)
        let rawFileName = url.deletingPathExtension().lastPathComponent
        let rawDisplayName = fm.displayName(atPath: path)
        let localizedName = rawDisplayName.lowercased().hasSuffix(".app")
            ? String(rawDisplayName.dropLast(4))
            : rawDisplayName

        let infoPlistURL = url.appendingPathComponent("Contents/Info.plist")
        let plist = NSDictionary(contentsOf: infoPlistURL)
        let bundleID = plist?["CFBundleIdentifier"] as? String
        let bundleDisplayName = plist?["CFBundleDisplayName"] as? String
        let bundleName = plist?["CFBundleName"] as? String

        let displayName = localizedName.isEmpty ? (bundleDisplayName ?? bundleName ?? rawFileName) : localizedName
        let englishName = rawFileName

        var primarySet: [String] = []
        var acronymSet: [String] = []

        func addPrimary(_ s: String?) {
            guard let s else { return }
            let lowered = s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !lowered.isEmpty && !primarySet.contains(lowered) {
                primarySet.append(lowered)
            }
        }

        func addAcronym(_ s: String) {
            let lowered = s.lowercased()
            if lowered.count >= 1 && !acronymSet.contains(lowered) {
                acronymSet.append(lowered)
            }
        }

        addPrimary(displayName)
        addPrimary(englishName)
        addPrimary(bundleDisplayName)
        addPrimary(bundleName)

        // Generate Latin/Pinyin keys and acronyms for each distinct candidate name
        let candidateNames = Array(Set([displayName, englishName, bundleDisplayName ?? "", bundleName ?? ""].filter { !$0.isEmpty }))
        for candidate in candidateNames {
            // Word & CamelCase acronyms (e.g. "Visual Studio Code" -> "vsc", "ActivityMonitor" -> "am")
            let acronym = extractEnglishAcronym(candidate)
            if !acronym.isEmpty {
                addAcronym(acronym)
            }

            // Pinyin for Chinese characters (e.g. "微信" -> full: "weixin", initials: "wx")
            if containsChinese(candidate) {
                let (pinyinFull, pinyinInitials) = convertToPinyin(candidate)
                addPrimary(pinyinFull)
                if !pinyinInitials.isEmpty {
                    addAcronym(pinyinInitials)
                }
            }
        }

        return AppItem(
            name: displayName,
            englishName: englishName,
            bundleIdentifier: bundleID,
            path: path,
            primaryKeys: primarySet,
            acronymKeys: acronymSet
        )
    }

    private static func extractEnglishAcronym(_ text: String) -> String {
        var result = ""
        let chars = Array(text)
        for i in 0..<chars.count {
            let ch = chars[i]
            guard ch.isLetter || ch.isNumber else { continue }
            if i == 0 {
                result.append(ch)
            } else {
                let prev = chars[i - 1]
                let isAfterSeparator = !prev.isLetter && !prev.isNumber
                let isCamelTransition = prev.isLowercase && ch.isUppercase
                if isAfterSeparator || isCamelTransition {
                    result.append(ch)
                }
            }
        }
        return result.lowercased()
    }

    private static func containsChinese(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            (0x4E00...0x9FFF).contains(scalar.value) || (0x3400...0x4DBF).contains(scalar.value)
        }
    }

    private static func convertToPinyin(_ text: String) -> (full: String, initials: String) {
        let mutable = NSMutableString(string: text) as CFMutableString
        CFStringTransform(mutable, nil, kCFStringTransformToLatin, false)
        CFStringTransform(mutable, nil, kCFStringTransformStripCombiningMarks, false)
        let latin = (mutable as String).lowercased()

        let syllables = latin
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
        let full = syllables.joined()
        let initials = String(syllables.compactMap(\.first))
        return (full, initials)
    }
}
