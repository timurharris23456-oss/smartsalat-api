//
//  SalatWidgetsBundle.swift
//  SalatWidgets
//
//  All ten SmartSalat widgets.
//

import WidgetKit
import SwiftUI

@main
struct SalatWidgetsBundle: WidgetBundle {
    @WidgetBundleBuilder
    var body: some Widget {
        NextPrayerWidget()
        StreakWidget()
        TodayWidget()
        MarkWidget()
        LeaderboardWidget()
        FullDayWidget()
        LockStreakWidget()
        LockNextPrayerWidget()
        LockInlineWidget()
        LockTodayWidget()
    }
}
