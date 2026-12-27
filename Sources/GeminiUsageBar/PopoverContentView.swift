import SwiftUI

public struct PopoverContentView: View {
    @ObservedObject var store: UsageStore
    @ObservedObject var updater = UpdateChecker.shared
    
    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.timeStyle = .short
        f.dateStyle = .none
        return f
    }()
    
    public init(store: UsageStore) {
        self.store = store
    }
    
    public var body: some View {
        VStack(spacing: 11) {
            headerView
            
            if let update = updater.availableUpdate {
                updateBanner(update: update)
            }
            
            Divider()
                .opacity(0.3)
            
            VStack(spacing: 10) {
                providerSection(
                    header: "ANTIGRAVITY",
                    status: store.antigravityStatus,
                    isRefreshing: store.isRefreshingAntigravity,
                    gradient: LinearGradient(
                        colors: [Color.cyan, Color.purple],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                
                providerSection(
                    header: "GEMINI",
                    status: store.geminiStatus,
                    isRefreshing: store.isRefreshingGemini,
                    gradient: LinearGradient(
                        colors: [Color(red: 0.1, green: 0.75, blue: 0.85), Color.blue],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
            }
            
            Divider()
                .opacity(0.3)
            
            footerView
        }
        .padding(13)
        .frame(width: 380)
        .fixedSize(horizontal: false, vertical: true)
        .background(.ultraThinMaterial)
    }
    
    // MARK: - Provider Sections
    
    @ViewBuilder
    private func providerSection(
        header: String,
        status: ProviderStatus,
        isRefreshing: Bool,
        gradient: LinearGradient
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(header)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(.secondary)
                
                Spacer()
                
                switch status {
                case .loaded(let plan, let account, _, _):
                    if header == "GEMINI" {
                        Button(action: {
                            Task {
                                await GeminiWebSessionManager.shared.signOut()
                                store.refresh(force: true)
                            }
                        }) {
                            Text("Sign out")
                                .font(.system(size: 9, weight: .medium))
                                .foregroundColor(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                    if let plan = plan, !plan.isEmpty {
                        pillBadge(plan)
                    } else if let account = account, !account.isEmpty {
                        pillBadge(account)
                    }
                case .tokenFallback:
                    pillBadge("Local Tokens")
                case .needsSignIn, .unavailable:
                    EmptyView()
                }
            }
            
            switch status {
            case .loaded(_, _, let groups, let note):
                ForEach(groups) { group in
                    ModelProgressBarCardView(
                        title: group.title,
                        subtitle: nil,
                        buckets: group.buckets,
                        accentGradient: gradient,
                        isRefreshing: isRefreshing
                    )
                }
                if let note = note, !note.isEmpty {
                    Text(note)
                        .font(.system(size: 9.5))
                        .foregroundColor(.secondary)
                        .padding(.horizontal, 4)
                }
                
            case .tokenFallback(let summary, let note):
                tokenFallbackCard(summary: summary, note: note)
                
            case .needsSignIn(let message):
                signInCard(message: message)
                
            case .unavailable(let reason):
                if store.isRefreshing && reason == "Loading..." {
                    loadingPlaceholderCard()
                } else {
                    unavailableCard(reason: reason)
                }
            }
        }
    }
    
    private func signInCard(message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "person.crop.circle.badge.checkmark")
                .font(.system(size: 13))
                .foregroundColor(.accentColor)
            
            Text(message)
                .font(.system(size: 10.5))
                .foregroundColor(.secondary)
            
            Spacer()
            
            Button(action: {
                GeminiWebSessionManager.shared.showSignInWindow {
                    store.refresh(force: true)
                }
            }) {
                Text("Sign in")
                    .font(.system(size: 10, weight: .bold))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Color.accentColor)
                    .foregroundColor(.white)
                    .cornerRadius(6)
            }
            .buttonStyle(.plain)
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.45))
        )
    }
    
    private func pillBadge(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 9, weight: .semibold))
            .foregroundColor(.secondary)
            .lineLimit(1)
            .truncationMode(.middle)
            .padding(.horizontal, 6)
            .padding(.vertical, 1.5)
            .background(
                Capsule()
                    .fill(Color.primary.opacity(0.06))
            )
    }
    
    private func tokenFallbackCard(summary: TokenUsageSummary, note: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Today")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundColor(.primary.opacity(0.85))
                Spacer()
                Text("\(formatTokens(summary.todayTokens)) tokens (\(summary.todayRequests) turns)")
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundColor(.secondary)
            }
            
            HStack {
                Text("7-Day Total")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundColor(.primary.opacity(0.85))
                Spacer()
                Text("\(formatTokens(summary.weeklyTokens)) tokens (\(summary.weeklyRequests) turns)")
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundColor(.secondary)
            }
            
            Text(note)
                .font(.system(size: 9.5))
                .foregroundColor(.secondary.opacity(0.85))
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.45))
        )
    }
    
    private func loadingPlaceholderCard() -> some View {
        HStack(spacing: 8) {
            ProgressView()
                .controlSize(.small)
            Text("Checking usage...")
                .font(.system(size: 11))
                .foregroundColor(.secondary)
            Spacer()
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.45))
        )
    }
    
    private func unavailableCard(reason: String) -> some View {
        HStack(spacing: 7) {
            Image(systemName: "info.circle")
                .font(.system(size: 11))
                .foregroundColor(.secondary)
            Text(reason)
                .font(.system(size: 10.5))
                .foregroundColor(.secondary)
            Spacer()
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.35))
        )
    }
    
    private func formatTokens(_ count: Int) -> String {
        if count >= 1_000_000 {
            return String(format: "%.1fM", Double(count) / 1_000_000.0)
        } else if count >= 1_000 {
            return String(format: "%.1fK", Double(count) / 1_000.0)
        }
        return "\(count)"
    }
    
    // MARK: - Update Notification Banner
    
    private func updateBanner(update: ReleaseInfo) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "arrow.triangle.2.circlepath.circle.fill")
                .foregroundColor(.cyan)
                .font(.system(size: 15))
            
            VStack(alignment: .leading, spacing: 1) {
                Text("Update Available: \(update.version)")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(.primary)
                Text(updater.updateStatusMessage ?? "Click to upgrade seamlessly")
                    .font(.system(size: 9.5))
                    .foregroundColor(.secondary)
            }
            
            Spacer()
            
            if updater.isUpdating {
                ProgressView()
                    .controlSize(.small)
            } else {
                Button(action: {
                    Task {
                        await updater.performInAppUpdate(release: update)
                    }
                }) {
                    Text("Update Now")
                        .font(.system(size: 10, weight: .bold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3.5)
                        .background(Color.accentColor)
                        .foregroundColor(.white)
                        .cornerRadius(6)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.accentColor.opacity(0.12))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(Color.accentColor.opacity(0.3), lineWidth: 1)
                )
        )
    }
    
    // MARK: - Header
    
    private var headerView: some View {
        HStack {
            HStack(spacing: 6) {
                Text("Google AI Monitor")
                    .font(.system(size: 13, weight: .bold))
                Text("v\(UpdateChecker.currentVersion)")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background(Capsule().fill(Color.primary.opacity(0.06)))
            }
            
            Spacer()
            
            if store.isRefreshing {
                HStack(spacing: 5) {
                    ProgressView()
                        .controlSize(.small)
                        .scaleEffect(0.75)
                    Text("Refreshing...")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            } else if let updated = store.lastUpdated {
                TimelineView(.periodic(from: .now, by: 1.0)) { context in
                    let remaining = store.cooldownSecondsRemaining(at: context.date)
                    HStack(spacing: 5) {
                        Circle()
                            .fill(Color.green)
                            .frame(width: 7, height: 7)
                        if remaining > 0 {
                            Text("Updated \(Self.timeFormatter.string(from: updated)) · \(remaining)s")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        } else {
                            Text("Updated \(Self.timeFormatter.string(from: updated))")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                    }
                }
            } else {
                HStack(spacing: 5) {
                    Circle()
                        .fill(Color.secondary.opacity(0.5))
                        .frame(width: 7, height: 7)
                    Text("Ready")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }
        }
    }
    
    // MARK: - Footer
    
    private var footerView: some View {
        HStack {
            Button(action: {
                store.toggleLaunchAtLogin()
            }) {
                HStack(spacing: 5) {
                    Image(systemName: store.launchAtLogin ? "checkmark.square.fill" : "square")
                        .font(.system(size: 11))
                        .foregroundColor(store.launchAtLogin ? .accentColor : .secondary)
                    Text("Launch at Login")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            .buttonStyle(.plain)
            
            Spacer()
            
            Text("Right-click icon for options")
                .font(.system(size: 10))
                .foregroundColor(.secondary.opacity(0.7))
        }
    }
}
