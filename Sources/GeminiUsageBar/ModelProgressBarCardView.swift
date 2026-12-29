import SwiftUI

public struct ModelProgressBarCardView: View {
    let title: String
    let subtitle: String?
    let buckets: [QuotaBucket]
    let accentGradient: LinearGradient
    let isRefreshing: Bool
    
    public init(
        title: String,
        subtitle: String? = nil,
        buckets: [QuotaBucket],
        accentGradient: LinearGradient,
        isRefreshing: Bool = false
    ) {
        self.title = title
        self.subtitle = subtitle
        self.buckets = buckets
        self.accentGradient = accentGradient
        self.isRefreshing = isRefreshing
    }
    
    private func barGradient(for percent: Double) -> LinearGradient {
        if percent >= 90 {
            return LinearGradient(colors: [.red, .orange], startPoint: .leading, endPoint: .trailing)
        } else if percent >= 75 {
            return LinearGradient(colors: [.orange, .yellow], startPoint: .leading, endPoint: .trailing)
        } else {
            return accentGradient
        }
    }
    
    private func maxUsedPercent(at now: Date) -> Double {
        buckets.map { $0.effectiveUsedPercent(at: now) }.max() ?? 0
    }
    
    public var body: some View {
        TimelineView(.periodic(from: .now, by: 1.0)) { context in
            cardBody(at: context.date)
        }
    }
    
    @ViewBuilder
    private func cardBody(at now: Date) -> some View {
        VStack(spacing: 8) {
            HStack(alignment: .center) {
                HStack(spacing: 6) {
                    Text(title)
                        .font(.system(size: 12.5, weight: .bold))
                        .foregroundColor(.primary)
                    
                    if let subtitle = subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundColor(.secondary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(
                                Capsule()
                                    .fill(Color.primary.opacity(0.06))
                            )
                    }
                }
                
                Spacer()
                
                if maxUsedPercent(at: now) >= 95 {
                    Text("LIMIT REACHED")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundColor(.red)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(
                            Capsule()
                                .fill(Color.red.opacity(0.12))
                        )
                }
            }
            
            VStack(spacing: 7) {
                ForEach(buckets) { bucket in
                    metricRow(bucket: bucket, at: now)
                }
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.45))
        )
    }
    
    @ViewBuilder
    private func metricRow(bucket: QuotaBucket, at now: Date) -> some View {
        let expired = bucket.isResetExpired(at: now)
        let displayedPercent = bucket.effectiveUsedPercent(at: now)
        
        VStack(spacing: 3) {
            HStack(spacing: 6) {
                Text(bucket.label)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundColor(.primary.opacity(0.85))
                    .lineLimit(1)
                    .truncationMode(.middle)
                
                Spacer()
                
                if expired {
                    if isRefreshing {
                        Text("Refreshing...")
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundColor(.secondary)
                    }
                } else if let countdown = bucket.resetCountdownText(from: now) {
                    Text(countdown)
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundColor(.secondary)
                }
                
                Text(String(format: "%.0f%% used", displayedPercent))
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundColor(displayedPercent >= 90 ? .red : (displayedPercent >= 75 ? .orange : .primary))
                    .frame(minWidth: 56, alignment: .trailing)
            }
            
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.primary.opacity(0.07))
                        .frame(height: 5.5)
                    
                    Capsule()
                        .fill(barGradient(for: displayedPercent))
                        .frame(
                            width: displayedPercent <= 0.1
                                ? 0
                                : max(5.5, geo.size.width * CGFloat(min(max(displayedPercent / 100.0, 0.0), 1.0))),
                            height: 5.5
                        )
                        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: displayedPercent)
                }
            }
            .frame(height: 5.5)
        }
    }
}
