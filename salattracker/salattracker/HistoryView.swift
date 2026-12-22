//
//  HistoryView.swift
//  salattracker
//
//  Prayer history: a month calendar coloured by how complete each day was, with
//  month stats, and a day editor for fixing a day you forgot to mark. Editing a
//  day uses the app's normal marking path (store.toggleFard), so it updates the
//  streak, syncs to the backend and refreshes the widgets exactly like marking
//  on the main screen.
//

import SwiftUI

struct HistoryView: View {
    @ObservedObject var store: PrayerStore

    @State private var month: Date = Calendar.current.startOfDay(
        for: Calendar.current.date(from: Calendar.current.dateComponents([.year, .month], from: Date()))!)
    @State private var editingDay: Date?

    private let cal = Calendar.current
    private let missedRed = Color.adaptive(light: 0xDC2626, dark: 0xF87171)

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                monthHeader
                weekdayHeader
                calendarGrid
                legend
                statCards
                Text("Tap a day to fix a missed prayer")
                    .font(Theme.font(.footnote))
                    .foregroundStyle(Theme.subtle)
            }
            .padding()
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle("Prayer history")
        .navigationBarTitleDisplayMode(.inline)
        .overlay {
            if let day = editingDay {
                dayEditorOverlay(day)
            }
        }
        .animation(Theme.motion, value: editingDay)
    }

    // MARK: - Month header

    private var monthHeader: some View {
        HStack {
            Button { changeMonth(-1) } label: {
                Image(systemName: "chevron.left").font(.headline)
            }
            .disabled(!canGoBackMonth)
            .opacity(canGoBackMonth ? 1 : 0.3)
            Spacer()
            Text(month.formatted(.dateTime.month(.wide).year()))
                .font(Theme.font(.headline))
                .foregroundStyle(Theme.text)
            Spacer()
            Button { changeMonth(1) } label: {
                Image(systemName: "chevron.right").font(.headline)
            }
            .disabled(!canGoForwardMonth)
            .opacity(canGoForwardMonth ? 1 : 0.3)
        }
        .foregroundStyle(Theme.primary)
        .padding(.horizontal, 4)
    }

    private var weekdayHeader: some View {
        HStack(spacing: 6) {
            ForEach(Array(weekdaySymbols.enumerated()), id: \.offset) { _, symbol in
                Text(symbol)
                    .font(Theme.font(.caption2, .semibold))
                    .foregroundStyle(Theme.subtle)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    // MARK: - Calendar grid

    private var calendarGrid: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 7)
        return LazyVGrid(columns: columns, spacing: 6) {
            ForEach(Array(gridDays.enumerated()), id: \.offset) { _, day in
                if let day {
                    dayCell(day)
                } else {
                    Color.clear.frame(height: 40)
                }
            }
        }
    }

    private func dayCell(_ date: Date) -> some View {
        let style = cellStyle(for: date)
        return Button {
            if style.tappable { editingDay = cal.startOfDay(for: date) }
        } label: {
            Text("\(cal.component(.day, from: date))")
                .font(Theme.monoNumber(.subheadline, .semibold))
                .foregroundStyle(style.textColor)
                .frame(maxWidth: .infinity)
                .frame(height: 40)
                .background(style.fill, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .strokeBorder(style.ring, lineWidth: 2)
                )
        }
        .buttonStyle(.plain)
        .disabled(!style.tappable)
        .accessibilityLabel(accessibilityLabel(for: date, style: style))
    }

    private struct CellStyle {
        var fill: Color
        var textColor: Color
        var ring: Color
        var tappable: Bool
    }

    private func cellStyle(for date: Date) -> CellStyle {
        let today = cal.startOfDay(for: Date())
        let day = cal.startOfDay(for: date)
        let count = store.record(for: day).fard.count

        // Future days: not tracked yet, faint, not tappable.
        if day > today {
            return CellStyle(fill: .clear, textColor: Theme.subtle.opacity(0.4),
                             ring: .clear, tappable: false)
        }
        // Today: orange ring (matches the legend), filled green only when done.
        if cal.isDate(day, inSameDayAs: today) {
            return CellStyle(fill: count == 5 ? Theme.accent : Theme.subtle.opacity(0.14),
                             textColor: count == 5 ? .white : Theme.text,
                             ring: Theme.primary, tappable: true)
        }
        // Before the user started: not tracked — no colour, but still fixable.
        if day < cal.startOfDay(for: store.startDate) {
            return CellStyle(fill: .clear, textColor: Theme.subtle.opacity(0.55),
                             ring: .clear, tappable: true)
        }
        // Days since the user started are coloured by how complete they were.
        switch count {
        case 5:  return CellStyle(fill: Theme.accent, textColor: .white, ring: .clear, tappable: true)
        case 4:  return CellStyle(fill: Theme.primary, textColor: .white, ring: .clear, tappable: true)
        default: return CellStyle(fill: missedRed, textColor: .white, ring: .clear, tappable: true)
        }
    }

    // MARK: - Legend + stats

    private var legend: some View {
        HStack(spacing: 14) {
            legendItem(Theme.accent, "All 5")
            legendItem(Theme.primary, "Missed 1")
            legendItem(missedRed, "Missed more")
            legendItem(.clear, "Today", ring: Theme.primary)
        }
        .font(Theme.font(.caption2, .medium))
        .foregroundStyle(Theme.subtle)
        .frame(maxWidth: .infinity)
    }

    private func legendItem(_ color: Color, _ label: String, ring: Color = .clear) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(color)
                .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(ring, lineWidth: 2))
                .frame(width: 14, height: 14)
            Text(label)
        }
    }

    private var statCards: some View {
        HStack(spacing: 12) {
            statCard(title: "THIS MONTH", value: "\(monthDone)/\(monthPossible)")
            statCard(title: "STREAK", value: "🔥 \(store.streak)")
        }
    }

    private func statCard(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(Theme.font(.caption2, .semibold))
                .foregroundStyle(Theme.subtle)
            Text(value)
                .font(Theme.monoNumber(.title3, .bold))
                .foregroundStyle(Theme.text)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .softCard()
    }

    // MARK: - Day editor

    @ViewBuilder
    private func dayEditorOverlay(_ day: Date) -> some View {
        ZStack {
            Color.black.opacity(0.45)
                .ignoresSafeArea()
                .onTapGesture { editingDay = nil }
            DayEditorCard(
                store: store,
                day: day,
                canGoPrev: canEdit(cal.date(byAdding: .day, value: -1, to: day)),
                canGoNext: canEdit(cal.date(byAdding: .day, value: 1, to: day)),
                onPrev: { if let d = cal.date(byAdding: .day, value: -1, to: day) { editingDay = d } },
                onNext: { if let d = cal.date(byAdding: .day, value: 1, to: day) { editingDay = d } },
                onClose: { editingDay = nil }
            )
            .padding(.horizontal, 16)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    // MARK: - Derived

    private var weekdaySymbols: [String] {
        let formatter = DateFormatter()
        formatter.calendar = cal
        let symbols = formatter.veryShortStandaloneWeekdaySymbols ?? ["S", "M", "T", "W", "T", "F", "S"]
        let first = cal.firstWeekday - 1
        return Array(symbols[first...] + symbols[..<first])
    }

    /// Calendar cells for `month`: leading nils for the first-week offset, then
    /// one date per day of the month.
    private var gridDays: [Date?] {
        guard let range = cal.range(of: .day, in: .month, for: month),
              let firstOfMonth = cal.date(from: cal.dateComponents([.year, .month], from: month))
        else { return [] }
        let weekday = cal.component(.weekday, from: firstOfMonth)
        let leading = (weekday - cal.firstWeekday + 7) % 7
        var cells: [Date?] = Array(repeating: nil, count: leading)
        for day in range {
            cells.append(cal.date(byAdding: .day, value: day - 1, to: firstOfMonth))
        }
        return cells
    }

    private var isCurrentMonth: Bool {
        cal.isDate(month, equalTo: Date(), toGranularity: .month)
    }

    private var daysElapsedInMonth: Int {
        if isCurrentMonth { return cal.component(.day, from: Date()) }
        return cal.range(of: .day, in: .month, for: month)?.count ?? 30
    }

    private var monthDone: Int {
        guard let firstOfMonth = cal.date(from: cal.dateComponents([.year, .month], from: month))
        else { return 0 }
        var total = 0
        for i in 0..<daysElapsedInMonth {
            if let d = cal.date(byAdding: .day, value: i, to: firstOfMonth) {
                total += store.record(for: d).fard.count
            }
        }
        return total
    }

    private var monthPossible: Int { daysElapsedInMonth * 5 }

    private var canGoBackMonth: Bool { month > startMonth }

    private var startMonth: Date {
        cal.date(from: cal.dateComponents([.year, .month], from: store.startDate))
            ?? month
    }

    private var canGoForwardMonth: Bool { !isCurrentMonth }

    private func changeMonth(_ delta: Int) {
        if let m = cal.date(byAdding: .month, value: delta, to: month) {
            withAnimation(Theme.motion) { month = m }
        }
    }

    /// A day is editable if it isn't in the future.
    private func canEdit(_ date: Date?) -> Bool {
        guard let date else { return false }
        return cal.startOfDay(for: date) <= cal.startOfDay(for: Date())
    }

    private func accessibilityLabel(for date: Date, style: CellStyle) -> String {
        let count = store.record(for: date).fard.count
        let dayNum = cal.component(.day, from: date)
        if !style.tappable { return "Day \(dayNum), upcoming" }
        return "Day \(dayNum), \(count) of 5 prayed"
    }
}

// MARK: - Day editor card

private struct DayEditorCard: View {
    @ObservedObject var store: PrayerStore
    let day: Date
    let canGoPrev: Bool
    let canGoNext: Bool
    let onPrev: () -> Void
    let onNext: () -> Void
    let onClose: () -> Void

    @State private var pending: Set<Prayer>
    private let service = PrayerTimeService()

    init(store: PrayerStore, day: Date, canGoPrev: Bool, canGoNext: Bool,
         onPrev: @escaping () -> Void, onNext: @escaping () -> Void, onClose: @escaping () -> Void) {
        self.store = store
        self.day = day
        self.canGoPrev = canGoPrev
        self.canGoNext = canGoNext
        self.onPrev = onPrev
        self.onNext = onNext
        self.onClose = onClose
        _pending = State(initialValue: store.record(for: day).fard)
    }

    private var isFriday: Bool { IslamicDay.isFriday(day, in: .current) }

    private var times: [Prayer: Date] {
        guard let p = service.prayers(on: day, at: store.currentCoordinate,
                                      timeZone: store.displayTimeZone) else { return [:] }
        return [.fajr: p.fajr, .dhuhr: p.dhuhr, .asr: p.asr,
                .maghrib: p.maghrib, .isha: p.isha]
    }

    var body: some View {
        VStack(spacing: 14) {
            header
            VStack(spacing: 8) {
                ForEach(Prayer.allCases) { prayer in
                    row(prayer)
                }
            }
            Button(action: save) {
                Text("Save")
                    .font(Theme.font(.headline))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(Theme.primary, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .buttonStyle(PressableStyle())
        }
        .padding(18)
        .background(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(Theme.surface)
                .shadow(color: Theme.shadow.opacity(0.25), radius: 24, y: 10)
        )
        // Re-seed pending whenever the ‹ › navigation swaps the day.
        .onChange(of: day) { _, newDay in
            pending = store.record(for: newDay).fard
        }
    }

    private var header: some View {
        HStack {
            Button(action: onPrev) { Image(systemName: "chevron.left") }
                .disabled(!canGoPrev).opacity(canGoPrev ? 1 : 0.3)
            Spacer()
            VStack(spacing: 2) {
                Text(day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                    .font(Theme.font(.headline))
                    .foregroundStyle(Theme.text)
                Text("\(pending.count) of 5 prayed · tap to change")
                    .font(Theme.font(.caption))
                    .foregroundStyle(Theme.subtle)
            }
            Spacer()
            Button(action: onNext) { Image(systemName: "chevron.right") }
                .disabled(!canGoNext).opacity(canGoNext ? 1 : 0.3)
        }
        .font(.headline)
        .foregroundStyle(Theme.primary)
    }

    private func row(_ prayer: Prayer) -> some View {
        let on = pending.contains(prayer)
        return Button {
            if on { pending.remove(prayer) } else { pending.insert(prayer) }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: prayer.symbolName)
                    .font(.system(size: 15))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(iconGradient(prayer), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                Text(prayer.displayName(friday: isFriday))
                    .font(Theme.font(.subheadline, .semibold))
                    .foregroundStyle(Theme.text)
                Text(prayer.displayArabicName(friday: isFriday))
                    .font(Theme.font(.caption))
                    .foregroundStyle(Theme.subtle)
                Spacer()
                if let t = times[prayer] {
                    Text(t.formatted(Date.FormatStyle(date: .omitted, time: .shortened,
                                                      timeZone: store.displayTimeZone)))
                        .font(Theme.monoNumber(.caption, .medium))
                        .foregroundStyle(Theme.subtle)
                }
                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 26))
                    .foregroundStyle(on ? Theme.accent : Theme.subtle.opacity(0.4))
                    .contentTransition(.symbolEffect(.replace))
            }
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.impact(weight: .light), trigger: on)
        .accessibilityLabel("\(prayer.name), \(on ? "prayed" : "not prayed")")
    }

    /// Apply only the prayers that changed, via the normal marking path.
    private func save() {
        let original = store.record(for: day).fard
        for prayer in Prayer.allCases where pending.contains(prayer) != original.contains(prayer) {
            store.toggleFard(prayer, on: day)
        }
        onClose()
    }

    private func iconGradient(_ prayer: Prayer) -> LinearGradient {
        let colors: [Color] = switch prayer {
        case .fajr: [Color(hex: 0x6366F1), Color(hex: 0xF59E0B)]
        case .dhuhr: [Color(hex: 0xFBBF24), Color(hex: 0xF97316)]
        case .asr: [Color(hex: 0xFB923C), Color(hex: 0xEF4444)]
        case .maghrib: [Color(hex: 0xF472B6), Color(hex: 0x7C3AED)]
        case .isha: [Color(hex: 0x4F46E5), Color(hex: 0x1E1B4B)]
        }
        return LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}
