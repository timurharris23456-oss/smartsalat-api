//
//  WidgetReloader.swift
//  salattracker
//
//  Thin wrapper so the app (and the widget's own intent) can refresh every
//  widget timeline whenever shared data changes — marking a prayer, a streak or
//  friends refresh, or a settings/location change.
//

import WidgetKit

enum WidgetReloader {
    static func reload() {
        WidgetCenter.shared.reloadAllTimelines()
    }
}
