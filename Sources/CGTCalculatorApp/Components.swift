import SwiftUI
import AppKit
import CGTEngine

// MARK: - Accessible semantic colours
// System green/orange/red are too light for text on light backgrounds (below WCAG 4.5:1).
// These use darker shades in light mode and the system shades in dark mode.

extension Color {
    static func dynamic(light: NSColor, dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
        })
    }
    private static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> NSColor {
        NSColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: 1)
    }
    /// Gains, success, "done".
    static let positive = dynamic(light: rgb(23, 115, 58), dark: rgb(70, 210, 110))
    /// Losses, errors.
    static let negative = dynamic(light: rgb(190, 38, 28), dark: rgb(255, 110, 100))
    /// Warnings, amounts still to pay.
    static let caution = dynamic(light: rgb(154, 77, 0), dark: rgb(255, 170, 60))
    /// Informational accents (e.g. user-set values).
    static let info = dynamic(light: rgb(0, 95, 190), dark: rgb(100, 170, 255))
}

// MARK: - ISO date picker

/// Date picker that always shows YYYY-MM-DD (or YYYY-MM-DD HH:mm) in the given time zone (Irish by default),
/// with a calendar pop-over for picking by mouse.
struct ISODatePicker: View {
    let label: String
    @Binding var date: Date
    var includeTime = false
    var timeZone: TimeZone = IrishDates.dublin
    @State private var showCalendar = false

    var body: some View {
        HStack(spacing: 6) {
            DatePicker(label, selection: $date, displayedComponents: includeTime ? [.date, .hourAndMinute] : [.date])
                .labelsHidden()
                .datePickerStyle(.field)
                .environment(\.locale, Locale(identifier: "sv_SE")) // ISO 8601 order: 2026-12-29 14:30
                .environment(\.timeZone, timeZone)
                .accessibilityLabel(label)
            Button { showCalendar.toggle() } label: {
                Image(systemName: "calendar").frame(width: 22, height: 22).contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .help("Pick from a calendar")
            .accessibilityLabel("Choose \(label.lowercased()) from a calendar")
            .popover(isPresented: $showCalendar, arrowEdge: .bottom) {
                DatePicker(label, selection: $date, displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .labelsHidden()
                    .environment(\.timeZone, timeZone)
                    .padding()
            }
        }
    }
}

// MARK: - Card container

/// Titled rounded card used for grouped content (matches the Home and Dashboard cards).
struct CardSection<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content
    init(_ title: String, @ViewBuilder content: @escaping () -> Content) { self.title = title; self.content = content }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).appFont(.title3)
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 14))
    }
}
