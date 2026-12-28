import ActivityKit
import SwiftUI
import WidgetKit

/// NAVITIMEの停車駅案内の見た目を再現する表示。
/// ロック画面: 白地・黒文字。Dynamic Island拡大: 黒地・白文字。
/// 表示部品は Shared/TransitViews.swift（アプリ内プレビューと共用）。
struct TransitLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TransitActivityAttributes.self) { context in
            LockScreenContentView(state: context.state,
                                  finalStation: context.attributes.finalStation,
                                  palette: .light)
                .activityBackgroundTint(.white)
                .activitySystemActionForegroundColor(.black)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.center) {
                    ExpandedContentView(state: context.state, palette: .dark)
                }
            } compactLeading: {
                Image(systemName: "tram.fill")
                    .foregroundStyle(Color.green)
            } compactTrailing: {
                HStack(spacing: 2) {
                    Text("あと").font(.caption2.bold())
                        .foregroundStyle(Color.white)
                    Text(context.state.arrivalDate, style: .timer)
                        .font(.caption.heavy)
                        .monospacedDigit()
                        .foregroundStyle(Color.white)
                }
            } minimal: {
                Image(systemName: "tram.fill")
                    .foregroundStyle(Color.green)
            }
            .widgetURL(URL(string: context.attributes.routeURL))
        }
    }
}
