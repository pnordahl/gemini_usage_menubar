import Foundation
import AppKit
import WebKit

@MainActor
public final class GeminiWebSessionManager: NSObject, WKNavigationDelegate, NSWindowDelegate {
    public static let shared = GeminiWebSessionManager()
    
    private static let usageURL = URL(string: "https://gemini.google.com/usage")!
    private static let signInURL: URL = {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "accounts.google.com"
        components.path = "/ServiceLogin"
        components.queryItems = [
            URLQueryItem(name: "continue", value: usageURL.absoluteString)
        ]
        return components.url!
    }()
    
    private var signInWindow: NSWindow?
    private var signInWebView: WKWebView?
    private var signInCompletion: (() -> Void)?
    
    private var probeWebView: WKWebView?
    private var probeContinuation: CheckedContinuation<ProviderStatus, Never>?
    private var probeTimeoutTask: Task<Void, Never>?
    private var probePollTask: Task<Void, Never>?
    
    // Preserve last known reset times across transitions (e.g. when quota hits 100%
    // and the page temporarily omits or rephrases the reset line).
    private var lastKnownResetTimes: [String: Date] = [:]
    private var lastKnownResetLabels: [String: String] = [:]
    
    private override init() {
        super.init()
    }
    
    // MARK: - Sign In / Sign Out Window
    
    public func showSignInWindow(onComplete: @escaping () -> Void) {
        if let existing = signInWindow {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        
        self.signInCompletion = onComplete
        
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 520, height: 680), configuration: config)
        webView.navigationDelegate = self
        
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 680),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Sign in to Gemini"
        window.center()
        window.contentView = webView
        window.delegate = self
        window.isReleasedWhenClosed = false
        
        self.signInWebView = webView
        self.signInWindow = window
        
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        
        webView.load(URLRequest(url: Self.signInURL))
    }
    
    public func signOut() async {
        lastKnownResetTimes.removeAll()
        lastKnownResetLabels.removeAll()
        let store = WKWebsiteDataStore.default()
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        let records = await store.dataRecords(ofTypes: types)
        let googleRecords = records.filter {
            $0.displayName.contains("google") || $0.displayName.contains("gemini")
        }
        if !googleRecords.isEmpty {
            await store.removeData(ofTypes: types, for: googleRecords)
        }
    }
    
    public func hasSessionCookies() async -> Bool {
        let cookies = await WKWebsiteDataStore.default().httpCookieStore.allCookies()
        return cookies.contains { cookie in
            let domain = cookie.domain.lowercased()
            return (domain.contains("gemini.google.com") || domain == ".google.com")
                && (cookie.name == "SID" || cookie.name == "__Secure-1PSID" || cookie.name == "__Secure-3PSID")
        }
    }
    
    // MARK: - Background Usage Probe
    
    public func fetchUsage() async -> ProviderStatus {
        guard await hasSessionCookies() else {
            return .needsSignIn(message: "Sign in to Gemini to view 5-hour & weekly usage")
        }
        
        // Cancel any lingering probe
        finishProbe(with: .unavailable(reason: "Cancelled"))
        
        return await withCheckedContinuation { continuation in
            self.probeContinuation = continuation
            
            let config = WKWebViewConfiguration()
            config.websiteDataStore = .default()
            
            let hookScript = """
            (function() {
                window.__geminiUsagePayloads = [];
                const origFetch = window.fetch;
                window.fetch = async function(...args) {
                    const resp = await origFetch.apply(this, args);
                    try {
                        const url = (typeof args[0] === 'string') ? args[0] : (args[0] && args[0].url) || '';
                        if (url.includes('executeQuery') || url.includes('UsagePageQuery') || url.includes('GetUsageInfo')) {
                            const clone = resp.clone();
                            clone.text().then(t => {
                                if (t.includes('GXU_') || t.includes('remaining') || t.includes('used')) {
                                    window.__geminiUsagePayloads.push(t);
                                }
                            }).catch(() => {});
                        }
                    } catch (e) {}
                    return resp;
                };
            })();
            """
            let userScript = WKUserScript(source: hookScript, injectionTime: .atDocumentStart, forMainFrameOnly: false)
            config.userContentController.addUserScript(userScript)
            
            let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600), configuration: config)
            webView.navigationDelegate = self
            self.probeWebView = webView
            
            webView.load(URLRequest(url: Self.usageURL))
            
            self.probeTimeoutTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 9_000_000_000)
                await MainActor.run {
                    self?.finishProbe(with: .unavailable(reason: "Timed out loading Gemini usage"))
                }
            }
            
            self.probePollTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 800_000_000)
                for _ in 0..<32 {
                    if Task.isCancelled { return }
                    guard let self = self, let wv = self.probeWebView else { return }
                    if let result = await self.inspectProbeWebView(wv) {
                        self.finishProbe(with: result)
                        return
                    }
                    try? await Task.sleep(nanoseconds: 250_000_000)
                }
            }
        }
    }
    
    private func inspectProbeWebView(_ webView: WKWebView) async -> ProviderStatus? {
        if let host = webView.url?.host?.lowercased(), host.contains("accounts.google.com") {
            return .needsSignIn(message: "Gemini session expired — sign in again")
        }
        
        // 1. Check intercepted GraphQL payloads
        if let payloads = try? await webView.evaluateJavaScript("window.__geminiUsagePayloads || []") as? [String] {
            for raw in payloads {
                if let status = Self.parseGraphQLPayload(raw) {
                    return applyCachedResets(to: status)
                }
            }
        }
        
        // 2. Fallback: parse rendered DOM text on gemini.google.com/usage
        if let text = try? await webView.evaluateJavaScript("document.body ? document.body.innerText : ''") as? String,
           let status = Self.parseRenderedUsageText(text) {
            return applyCachedResets(to: status)
        }
        
        return nil
    }
    
    private func applyCachedResets(to status: ProviderStatus) -> ProviderStatus {
        guard case .loaded(let plan, let account, let groups, let note) = status else {
            return status
        }
        let now = Date()
        let updatedGroups = groups.map { group -> QuotaGroup in
            let updatedBuckets = group.buckets.map { bucket -> QuotaBucket in
                var resolvedDate = bucket.resetTime
                var resolvedLabel = bucket.resetLabel
                
                if let date = resolvedDate {
                    lastKnownResetTimes[bucket.id] = date
                    if let label = resolvedLabel {
                        lastKnownResetLabels[bucket.id] = label
                    } else {
                        lastKnownResetLabels.removeValue(forKey: bucket.id)
                    }
                } else if let label = resolvedLabel {
                    lastKnownResetLabels[bucket.id] = label
                    if let cachedDate = lastKnownResetTimes[bucket.id],
                       cachedDate > now.addingTimeInterval(-900) {
                        resolvedDate = cachedDate
                    }
                } else {
                    if let cachedDate = lastKnownResetTimes[bucket.id],
                       cachedDate > now.addingTimeInterval(-900) {
                        resolvedDate = cachedDate
                    }
                    if resolvedDate == nil, let cachedLabel = lastKnownResetLabels[bucket.id] {
                        resolvedLabel = cachedLabel
                    }
                }
                
                return QuotaBucket(
                    id: bucket.id,
                    label: bucket.label,
                    usedPercent: bucket.usedPercent,
                    resetTime: resolvedDate,
                    resetLabel: resolvedLabel
                )
            }
            return QuotaGroup(id: group.id, title: group.title, buckets: updatedBuckets)
        }
        return .loaded(plan: plan, account: account, groups: updatedGroups, note: note)
    }
    
    private func finishProbe(with status: ProviderStatus) {
        probeTimeoutTask?.cancel()
        probeTimeoutTask = nil
        probePollTask?.cancel()
        probePollTask = nil
        probeWebView?.stopLoading()
        probeWebView?.navigationDelegate = nil
        probeWebView = nil
        
        if let cont = probeContinuation {
            probeContinuation = nil
            cont.resume(returning: status)
        }
    }
    
    // MARK: - WKNavigationDelegate & NSWindowDelegate
    
    public func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if webView === signInWebView {
            guard let url = webView.url,
                  let host = url.host?.lowercased(),
                  host.contains("gemini.google.com") else {
                return
            }
            // Only auto-close once Google session cookies are actually present
            Task { @MainActor [weak self] in
                guard let self = self, await self.hasSessionCookies() else { return }
                try? await Task.sleep(nanoseconds: 600_000_000)
                self.closeSignInWindowAndNotify()
            }
        } else if webView === probeWebView {
            if let host = webView.url?.host?.lowercased(), host.contains("accounts.google.com") {
                finishProbe(with: .needsSignIn(message: "Gemini session expired — sign in again"))
            }
        }
    }
    
    public func windowWillClose(_ notification: Notification) {
        if (notification.object as? NSWindow) === signInWindow {
            signInWebView?.navigationDelegate = nil
            signInWebView = nil
            signInWindow = nil
            let cb = signInCompletion
            signInCompletion = nil
            cb?()
        }
    }
    
    private func closeSignInWindowAndNotify() {
        let win = signInWindow
        let cb = signInCompletion
        signInCompletion = nil
        signInWebView?.navigationDelegate = nil
        signInWebView = nil
        signInWindow = nil
        win?.close()
        cb?()
    }
    
    // MARK: - Parsers
    
    private static func parseGraphQLPayload(_ raw: String) -> ProviderStatus? {
        guard let data = raw.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) else {
            return nil
        }
        
        var fiveHourPercent: Double?
        var fiveHourReset: Date?
        var weeklyPercent: Double?
        var weeklyReset: Date?
        var planName: String?
        
        func walk(_ node: Any) {
            if let dict = node as? [String: Any] {
                let typeStr = (dict["windowType"] as? String)
                    ?? (dict["quotaWindow"] as? String)
                    ?? (dict["type"] as? String)
                    ?? (dict["id"] as? String)
                    ?? ""
                
                if let p = (dict["planName"] as? String) ?? (dict["tier"] as? String), !p.isEmpty {
                    planName = p
                }
                
                let percentUsed: Double? = {
                    if let pct = dict["percentUsed"] as? Double { return pct }
                    if let pct = dict["usedPercent"] as? Double { return pct }
                    if let pct = dict["percentUsed"] as? Int { return Double(pct) }
                    if let pct = dict["usedPercent"] as? Int { return Double(pct) }
                    if let frac = dict["usedFraction"] as? Double { return frac * 100.0 }
                    if let frac = dict["usedFraction"] as? Int { return Double(frac) * 100.0 }
                    if let rem = dict["remainingFraction"] as? Double { return (1.0 - rem) * 100.0 }
                    if let rem = dict["remainingFraction"] as? Int { return Double(1 - rem) * 100.0 }
                    return nil
                }()
                
                let resetDate: Date? = {
                    for key in ["resetTime", "resetsAt", "resetAt", "nextResetTime", "refreshTime", "resetTimestamp", "nextResetAt", "limitResetTime"] {
                        if let str = dict[key] as? String, let d = parseISO8601(str) { return d }
                        if let ts = dict[key] as? Double {
                            return Date(timeIntervalSince1970: ts > 1e12 ? ts / 1000.0 : ts)
                        }
                        if let ts = dict[key] as? Int {
                            let d = Double(ts)
                            return Date(timeIntervalSince1970: d > 1e12 ? d / 1000.0 : d)
                        }
                    }
                    return nil
                }()
                
                let upper = typeStr.uppercased()
                if upper.contains("GXU_FIVE_HOURLY") || upper.contains("FIVE_HOUR") {
                    if let pct = percentUsed { fiveHourPercent = pct }
                    if let r = resetDate { fiveHourReset = r }
                } else if upper.contains("GXU_WEEKLY") || upper.contains("WEEKLY") {
                    if let pct = percentUsed { weeklyPercent = pct }
                    if let r = resetDate { weeklyReset = r }
                }
                
                for (_, val) in dict {
                    walk(val)
                }
            } else if let arr = node as? [Any] {
                for item in arr {
                    walk(item)
                }
            }
        }
        
        walk(json)
        
        var buckets: [QuotaBucket] = []
        if let five = fiveHourPercent {
            buckets.append(QuotaBucket(
                id: "gemini-app-5h",
                label: "5-Hour",
                usedPercent: five,
                resetTime: fiveHourReset
            ))
        }
        if let week = weeklyPercent {
            buckets.append(QuotaBucket(
                id: "gemini-app-weekly",
                label: "Weekly",
                usedPercent: week,
                resetTime: weeklyReset
            ))
        }
        
        guard !buckets.isEmpty else { return nil }
        let group = QuotaGroup(id: "gemini-app", title: "Usage Limits", buckets: buckets)
        return .loaded(plan: planName, account: nil, groups: [group])
    }
    
    private static func parseRenderedUsageText(_ text: String) -> ProviderStatus? {
        let lower = text.lowercased()
        guard lower.contains("% used") || lower.contains("limit reached") || lower.contains("reached your limit") else { return nil }
        
        let lines = text
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        
        var fiveHourPercent: Double?
        var fiveHourResetDate: Date?
        var fiveHourResetLabel: String?
        var weeklyPercent: Double?
        var weeklyResetDate: Date?
        var weeklyResetLabel: String?
        var planName: String?
        var activeSection: String? = nil
        
        for (i, line) in lines.enumerated() {
            let l = line.lowercased()
            if l == "pro" || l == "ultra" || l == "plus" || l == "google ai pro" || l == "google ai ultra" {
                planName = line
            }
            if l.contains("weekly") {
                activeSection = "weekly"
            } else if l.contains("current") || l.contains("5-hour") || l.contains("5 hour") {
                activeSection = "5h"
            }
            
            if let pct = extractPercentUsed(from: line) {
                let context = (i > 0 ? lines[i - 1].lowercased() : "") + " " + l
                if context.contains("weekly") || activeSection == "weekly" {
                    weeklyPercent = pct
                    activeSection = "weekly"
                } else if context.contains("current") || context.contains("5-hour") || context.contains("5 hour") || fiveHourPercent == nil {
                    fiveHourPercent = pct
                    activeSection = "5h"
                } else if weeklyPercent == nil {
                    weeklyPercent = pct
                    activeSection = "weekly"
                }
            }
            
            let isResetLine = l.contains("reset")
                || l.contains("refresh")
                || l.contains("available again")
                || l.contains("try again")
            
            if isResetLine {
                let parsedDate = parseResetPhrase(line)
                if parsedDate != nil || l.contains("reset") || l.contains("refresh") {
                    if activeSection == "weekly" && weeklyResetDate == nil && weeklyResetLabel == nil {
                        weeklyResetDate = parsedDate
                        weeklyResetLabel = line
                    } else if fiveHourResetDate == nil && fiveHourResetLabel == nil {
                        fiveHourResetDate = parsedDate
                        fiveHourResetLabel = line
                    } else if weeklyResetDate == nil && weeklyResetLabel == nil {
                        weeklyResetDate = parsedDate
                        weeklyResetLabel = line
                    }
                }
            }
        }
        
        var buckets: [QuotaBucket] = []
        if let five = fiveHourPercent {
            buckets.append(QuotaBucket(
                id: "gemini-app-5h",
                label: "5-Hour",
                usedPercent: five,
                resetTime: fiveHourResetDate,
                resetLabel: fiveHourResetLabel
            ))
        }
        if let week = weeklyPercent {
            buckets.append(QuotaBucket(
                id: "gemini-app-weekly",
                label: "Weekly",
                usedPercent: week,
                resetTime: weeklyResetDate,
                resetLabel: weeklyResetLabel
            ))
        }
        
        guard !buckets.isEmpty else { return nil }
        let group = QuotaGroup(id: "gemini-app", title: "Usage Limits", buckets: buckets)
        return .loaded(plan: planName, account: nil, groups: [group])
    }
    
    private static func parseResetPhrase(_ line: String, now: Date = Date()) -> Date? {
        let lower = line.lowercased()
        
        // 1. Relative durations (e.g. "Resets in 2d 5h", "Resets in 1h 45m", "in 30 minutes")
        let relPatterns: [(String, Double)] = [
            (#"(\d+)\s*d(?:ay)?s?"#, 86400),
            (#"(\d+)\s*h(?:our|r)?s?"#, 3600),
            (#"(\d+)\s*m(?:inute|in)?s?"#, 60)
        ]
        if lower.contains(" in ") || lower.hasPrefix("in ") {
            var totalSeconds: Double = 0
            var matchedAny = false
            for (pattern, multiplier) in relPatterns {
                if let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
                   let match = regex.firstMatch(in: lower, range: NSRange(lower.startIndex..., in: lower)),
                   let range = Range(match.range(at: 1), in: lower),
                   let val = Double(lower[range]) {
                    totalSeconds += val * multiplier
                    matchedAny = true
                }
            }
            if matchedAny && totalSeconds > 0 {
                return now.addingTimeInterval(totalSeconds)
            }
        }
        
        // 2. Strip common leading phrases and try exact date/time formats
        var cleaned = line.trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in [
            "Resets at ", "Resets on ", "Resets ", "resets at ", "resets on ", "resets ",
            "Refreshes at ", "Refreshes on ", "Refreshes ", "refreshes at ", "refreshes on ", "refreshes ",
            "Available again at ", "Available again on ", "available again at ", "available again on ",
            "Try again at ", "try again at "
        ] {
            if let range = cleaned.range(of: prefix, options: .caseInsensitive) {
                cleaned = String(cleaned[range.upperBound...]).trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: ".,;:")))
                break
            }
        }
        
        let calendar = Calendar.current
        let timeFormats = ["h:mm a", "h:mma", "HH:mm"]
        for fmt in timeFormats {
            let df = DateFormatter()
            df.locale = Locale(identifier: "en_US_POSIX")
            df.dateFormat = fmt
            if let parsedTime = df.date(from: cleaned) {
                let comps = calendar.dateComponents([.hour, .minute], from: parsedTime)
                if var candidate = calendar.date(bySettingHour: comps.hour ?? 0, minute: comps.minute ?? 0, second: 0, of: now) {
                    if candidate <= now {
                        candidate = calendar.date(byAdding: .day, value: 1, to: candidate) ?? candidate
                    }
                    return candidate
                }
            }
        }
        
        let dateTimeFormats = [
            "MMM d 'at' h:mm a",
            "MMMM d 'at' h:mm a",
            "MMM d, h:mm a",
            "MMMM d, h:mm a",
            "MMM d h:mm a",
            "EEE 'at' h:mm a",
            "EEEE 'at' h:mm a"
        ]
        let currentYear = calendar.component(.year, from: now)
        for fmt in dateTimeFormats {
            let df = DateFormatter()
            df.locale = Locale(identifier: "en_US_POSIX")
            df.defaultDate = now
            df.dateFormat = fmt
            if let parsed = df.date(from: cleaned) {
                var comps = calendar.dateComponents([.month, .day, .hour, .minute], from: parsed)
                comps.year = currentYear
                if var candidate = calendar.date(from: comps) {
                    if candidate < now.addingTimeInterval(-86400) {
                        comps.year = currentYear + 1
                        candidate = calendar.date(from: comps) ?? candidate
                    }
                    return candidate
                }
            }
        }
        
        // 3. Last resort: extract an inline clock time like "10:30 AM" inside a longer sentence
        let inlineTimePattern = #"\b(\d{1,2}:\d{2}\s*[APap][Mm])\b"#
        if let regex = try? NSRegularExpression(pattern: inlineTimePattern),
           let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
           let range = Range(match.range(at: 1), in: line) {
            let timeStr = String(line[range]).replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            let df = DateFormatter()
            df.locale = Locale(identifier: "en_US_POSIX")
            df.dateFormat = "h:mm a"
            if let parsedTime = df.date(from: timeStr) {
                let comps = calendar.dateComponents([.hour, .minute], from: parsedTime)
                if var candidate = calendar.date(bySettingHour: comps.hour ?? 0, minute: comps.minute ?? 0, second: 0, of: now) {
                    if candidate <= now {
                        candidate = calendar.date(byAdding: .day, value: 1, to: candidate) ?? candidate
                    }
                    return candidate
                }
            }
        }
        
        return nil
    }
    
    private static func extractPercentUsed(from line: String) -> Double? {
        let pattern = #"(\d+(?:\.\d+)?)\s*%\s*used"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
              let range = Range(match.range(at: 1), in: line) else {
            return nil
        }
        return Double(line[range])
    }
    
    private static func parseISO8601(_ str: String) -> Date? {
        let f1 = ISO8601DateFormatter()
        f1.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f1.date(from: str) { return d }
        let f2 = ISO8601DateFormatter()
        f2.formatOptions = [.withInternetDateTime]
        return f2.date(from: str)
    }
}
