import SwiftUI

/// A month of day cells with arrows to move between months. The caller draws each day.
struct MonthGrid<Cell: View>: View {
    @Binding var month: Date
    @ViewBuilder var cell: (_ day: String, _ number: Int) -> Cell

    private var calendar: Calendar { Day.calendar }

    /// The month's days in grid order, with nil for the empty squares before the 1st.
    private var squares: [String?] {
        let parts = calendar.dateComponents([.year, .month], from: month)
        guard let first = calendar.date(from: DateComponents(year: parts.year, month: parts.month, day: 1, hour: 12)),
              let count = calendar.range(of: .day, in: .month, for: first)?.count else { return [] }
        let weekday = calendar.component(.weekday, from: first)
        let lead = (weekday - calendar.firstWeekday + 7) % 7
        var result: [String?] = Array(repeating: nil, count: lead)
        for offset in 0..<count {
            if let date = calendar.date(byAdding: .day, value: offset, to: first) {
                result.append(Day.key(date))
            }
        }
        return result
    }

    private var weekdayNames: [String] {
        let names = calendar.veryShortStandaloneWeekdaySymbols
        let shift = calendar.firstWeekday - 1
        return Array(names[shift...] + names[..<shift])
    }

    private func move(_ months: Int) {
        if let moved = calendar.date(byAdding: .month, value: months, to: month) { month = moved }
    }

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Button { move(-1) } label: { Image(systemName: "chevron.left") }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Previous month")
                Spacer()
                Text(month.formatted(.dateTime.month(.wide).year())).font(.headline)
                Spacer()
                Button { move(1) } label: { Image(systemName: "chevron.right") }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Next month")
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 4) {
                ForEach(Array(weekdayNames.enumerated()), id: \.offset) { _, name in
                    Text(name).font(.caption).foregroundStyle(.secondary)
                }
                ForEach(Array(squares.enumerated()), id: \.offset) { _, day in
                    if let day, let number = Int(day.suffix(2)) {
                        cell(day, number)
                    } else {
                        Color.clear.frame(height: 44)
                    }
                }
            }
        }
    }
}

enum Months {
    /// Noon on the 1st of the month that holds `date`.
    static func start(of date: Date) -> Date {
        let parts = Day.calendar.dateComponents([.year, .month], from: date)
        return Day.calendar.date(from: DateComponents(year: parts.year, month: parts.month, day: 1, hour: 12)) ?? date
    }
}

/// The calendar: each day shows how many products were used and whether it has a reaction note. A tap opens the day.
struct CalendarScreen: View {
    @EnvironmentObject private var store: Store
    @State private var month = Months.start(of: Date())

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                MonthGrid(month: $month) { day, number in
                    NavigationLink(value: Route.day(day)) {
                        DaySquare(number: number,
                                  count: store.days[day]?.productIDs.count ?? 0,
                                  hasReaction: !(store.days[day]?.reaction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true),
                                  isToday: day == Day.today)
                    }
                    .buttonStyle(.plain)
                }
                HStack(spacing: 16) {
                    Label("Products used", systemImage: "circle.fill").foregroundStyle(Color.accentColor)
                    Label("Reaction note", systemImage: "exclamationmark.circle.fill").foregroundStyle(.orange)
                }
                .font(.caption)
            }
            .padding()
        }
        .navigationTitle("Calendar")
    }
}

struct DaySquare: View {
    let number: Int
    let count: Int
    let hasReaction: Bool
    let isToday: Bool

    var body: some View {
        VStack(spacing: 2) {
            Text("\(number)")
                .fontWeight(isToday ? .bold : .regular)
            HStack(spacing: 3) {
                if count > 0 {
                    Text("\(count)")
                        .font(.caption2)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Color.accentColor.opacity(0.25)))
                }
                if hasReaction {
                    Image(systemName: "exclamationmark.circle.fill")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                }
            }
            .frame(height: 16)
        }
        .frame(maxWidth: .infinity, minHeight: 44)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.secondary.opacity(isToday ? 0.22 : 0.08)))
        .contentShape(Rectangle())
    }
}
