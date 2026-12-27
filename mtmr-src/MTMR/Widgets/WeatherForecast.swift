//
//  WeatherForecast.swift
//  MTMR
//

import Cocoa

/// Today's weather as the service sends it. Only the current temperature is needed;
/// whatever else is missing or malformed is left out.
struct WeatherForecast {
    struct Hour {
        /// The clock time where the place is, read as if it were GMT.
        let time: Date
        let temperature: Double
        let code: Int?
        let isNight: Bool
        /// The chance of rain, when there is one.
        let rain: Int?
    }

    static let columns = 6

    /// The scale these temperatures were asked for in.
    var isFahrenheit = false
    let temperature: Double
    let code: Int?
    let isNight: Bool
    private let utcOffset: TimeInterval?
    private let hours: [TimeInterval: Hour]
    private let days: [String: (high: Double, low: Double)]

    private static let gmt = TimeZone(secondsFromGMT: 0)!

    private static func reader(_ format: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = gmt
        formatter.dateFormat = format
        return formatter
    }

    private static func temperature(_ value: Any?) -> Double? {
        guard let number = value as? Double, number.isFinite, abs(number) < 1000 else { return nil }
        return number
    }

    private static func whole(_ value: Any?, _ range: ClosedRange<Double>) -> Int? {
        guard let number = value as? Double, range.contains(number) else { return nil }
        return Int(number.rounded())
    }

    /// Only a plain 0 means night, so anything missing or odd counts as day.
    private static func night(_ isDay: Any?) -> Bool {
        isDay as? Double == 0
    }

    init?(_ data: Data) {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let current = json["current"] as? [String: Any],
              let now = Self.temperature(current["temperature_2m"]) else { return nil }
        temperature = now
        code = Self.whole(current["weather_code"], 0...999)
        isNight = Self.night(current["is_day"])
        utcOffset = (json["utc_offset_seconds"] as? Double).flatMap { abs($0) <= 24 * 3600 ? $0 : nil }

        func list(_ part: [String: Any], _ name: String) -> [Any] { part[name] as? [Any] ?? [] }
        func item(_ values: [Any], _ index: Int) -> Any? { values.indices.contains(index) ? values[index] : nil }

        let hourly = json["hourly"] as? [String: Any] ?? [:]
        let temperatures = list(hourly, "temperature_2m"), codes = list(hourly, "weather_code")
        let rains = list(hourly, "precipitation_probability"), daylight = list(hourly, "is_day")
        let clock = Self.reader("yyyy-MM-dd'T'HH:mm")
        var hours: [TimeInterval: Hour] = [:]
        for (index, text) in list(hourly, "time").enumerated() {
            guard let time = (text as? String).flatMap(clock.date(from:)),
                  let value = Self.temperature(item(temperatures, index)) else { continue }
            let rain = Self.whole(item(rains, index), 0...100)
            hours[time.timeIntervalSince1970] = Hour(time: time, temperature: value,
                                                     code: Self.whole(item(codes, index), 0...999),
                                                     isNight: Self.night(item(daylight, index)),
                                                     rain: rain == 0 ? nil : rain)
        }
        self.hours = hours

        let daily = json["daily"] as? [String: Any] ?? [:]
        let highs = list(daily, "temperature_2m_max"), lows = list(daily, "temperature_2m_min")
        var days: [String: (high: Double, low: Double)] = [:]
        for (index, text) in list(daily, "time").enumerated() {
            guard let day = text as? String, let high = Self.temperature(item(highs, index)),
                  let low = Self.temperature(item(lows, index)) else { continue }
            days[day] = (high, low)
        }
        self.days = days
    }

    /// Enough whole hours that the columns reach midnight.
    static func step(fromHour hour: Int) -> Int {
        max(1, (24 - hour + columns - 1) / columns)
    }

    /// Today's high and low where the place is.
    func today(_ now: Date) -> (high: Double, low: Double)? {
        guard let utcOffset else { return nil }
        return days[Self.reader("yyyy-MM-dd").string(from: now.addingTimeInterval(utcOffset))]
    }

    /// The hours to show after this one, in the place's own time zone.
    func ahead(_ now: Date) -> [Hour] {
        guard let utcOffset else { return [] }
        let hour = ((now.timeIntervalSince1970 + utcOffset) / 3600).rounded(.down)
        let ofDay = Int(hour.truncatingRemainder(dividingBy: 24))
        let step = Self.step(fromHour: (ofDay + 24) % 24)
        return (1...Self.columns).compactMap { hours[(hour + Double($0 * step)) * 3600] }
    }

    /// "3 PM" or "15", as this Mac tells the time.
    static func hourLabel(_ time: Date, locale: Locale) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = gmt
        formatter.setLocalizedDateFormatFromTemplate("j")
        return formatter.string(from: time)
    }
}

/// What the forecast pop-up shows, already in words.
struct WeatherForecastPage {
    struct Column {
        let time: String
        let symbol: String
        let temperature: String
        let rain: String?
        let spoken: String
    }
    struct Now {
        let symbol: String
        let temperature: String
        let condition: String?
        let range: String?
        let spoken: String
    }
    var place: String
    var now: Now?
    var columns: [Column] = []
    /// Loading, or what went wrong.
    var message: String?
    var canRetry = false
}

/// The place, the weather now and the hours ahead. It never takes the keyboard.
final class WeatherForecastViewController: NSViewController {
    var onRetry: () -> Void = {}
    var onClose: () -> Void = {}
    weak var host: NSPopover?

    private(set) var page = WeatherForecastPage(place: "")
    private(set) var titleLabel: NSTextField?
    private(set) var nowRow: NSView?
    private(set) var columnViews: [NSView] = []
    private(set) var status: NSTextField?
    private(set) var retryButton: FirstMouseButton?

    private var header = NSView()
    private let content = NSStackView()

    override func loadView() {
        let width = NotchPopoverStyle.compactWidth
        let inset = NotchPopoverStyle.contentInset
        let root = NSView(frame: NSRect(x: 0, y: 0, width: width, height: 140))
        header = NotchPopoverStyle.makeHeader(title: "Weather", showsDivider: true)
        titleLabel = header.subviews.compactMap { $0 as? NSStackView }.first?.arrangedSubviews.first as? NSTextField

        content.orientation = .vertical
        content.alignment = .centerX
        content.spacing = NotchPopoverStyle.sectionSpacing

        for view in [header, content] {
            view.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(view)
        }
        // Nothing holds the rows to the bottom: the pop-up takes its height from them.
        NSLayoutConstraint.activate([
            root.widthAnchor.constraint(equalToConstant: width),
            header.topAnchor.constraint(equalTo: root.topAnchor),
            header.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            content.topAnchor.constraint(equalTo: header.bottomAnchor, constant: inset),
            content.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: inset),
            content.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -inset),
        ])
        if NotchGlass.isOn {
            NotchPopoverStyle.surface(root)
            content.bottomAnchor.constraint(lessThanOrEqualTo: root.bottomAnchor, constant: -NotchPopoverStyle.bottomRoom).isActive = true
        }
        view = root
    }

    func show(_ page: WeatherForecastPage) {
        _ = view
        let before = self.page.message
        self.page = page
        titleLabel?.stringValue = page.place
        if let titleLabel {
            titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            titleLabel.toolTip = page.place
        }

        content.arrangedSubviews.forEach { $0.removeFromSuperview() }
        (nowRow, columnViews, status, retryButton) = (nil, [], nil, nil)
        if let now = page.now { add(makeNow(now), inset: NotchPopoverStyle.bareInset) }
        if !page.columns.isEmpty {
            add(NotchPopoverStyle.makeDivider(), inset: 0)
            add(makeColumns(page.columns), inset: 0)
        }
        if let message = page.message {
            let label = NSTextField(wrappingLabelWithString: message)
            label.isSelectable = false
            label.font = NotchPopoverStyle.secondaryFont
            label.textColor = NotchPopoverStyle.secondaryText
            label.preferredMaxLayoutWidth = NotchPopoverStyle.compactWidth - NotchPopoverStyle.textInset * 2
            status = label
            add(label, inset: NotchPopoverStyle.bareInset)
        }
        if page.canRetry {
            let button = NotchPopoverStyle.makeActionButton(title: "Try Again", symbolName: "arrow.clockwise", style: .secondary,
                                                            target: self, action: #selector(retry))
            retryButton = button
            // On glass it is the last row, under a hairline, like the other pop-ups' own actions.
            if NotchGlass.isOn { add(NotchPopoverStyle.makeDivider(), inset: 0) }
            add(button, inset: NotchGlass.isOn ? 0 : NotchPopoverStyle.bareInset)
            NotchPopoverStyle.plainRow(button)
        }
        fit()
        if let message = page.message, message != before { announce(message) }
    }

    private func add(_ view: NSView, inset: CGFloat) {
        content.addArrangedSubview(view)
        view.widthAnchor.constraint(equalTo: content.widthAnchor, constant: -2 * inset).isActive = true
    }

    private func symbol(_ name: String, size: CGFloat) -> NSImageView {
        let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: size, weight: .regular)) ?? NSImage()
        let view = NSImageView(image: image)
        view.contentTintColor = NotchPopoverStyle.primaryText
        view.setAccessibilityElement(false)
        return view
    }

    private func label(_ text: String, _ font: NSFont, _ color: NSColor) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = font
        label.textColor = color
        label.lineBreakMode = .byTruncatingTail
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return label
    }

    /// VoiceOver reads the whole of it as one sentence.
    private func speak(_ view: NSView, as sentence: String) {
        view.setAccessibilityElement(true)
        view.setAccessibilityRole(.staticText)
        view.setAccessibilityLabel(sentence)
        view.setAccessibilityValue(sentence)
        view.setAccessibilityChildren([])
    }

    private func makeNow(_ now: WeatherForecastPage.Now) -> NSView {
        let words = NSStackView(views: [now.condition.map { label($0, NotchPopoverStyle.bodyMediumFont, NotchPopoverStyle.primaryText) },
                                        now.range.map { label($0, NotchPopoverStyle.secondaryFont, NotchPopoverStyle.secondaryText) }]
            .compactMap { $0 })
        words.orientation = .vertical
        words.alignment = .leading
        words.spacing = 2
        let temperature = label(now.temperature, .systemFont(ofSize: 26, weight: NotchPopoverStyle.weight(.medium, glass: .medium)),
                                NotchPopoverStyle.primaryText)
        temperature.setContentCompressionResistancePriority(.required, for: .horizontal)
        let picture = symbol(now.symbol, size: 24)
        picture.widthAnchor.constraint(equalToConstant: 34).isActive = true
        let row = NSStackView(views: [picture, temperature, words])
        row.spacing = 10
        speak(row, as: now.spoken)
        nowRow = row
        return row
    }

    private func makeColumns(_ columns: [WeatherForecastPage.Column]) -> NSView {
        let rainy = columns.contains { $0.rain != nil }
        columnViews = columns.map { column in
            let time = label(column.time, NotchPopoverStyle.secondaryFont, NotchPopoverStyle.secondaryText)
            let picture = symbol(column.symbol, size: 14)
            picture.heightAnchor.constraint(equalToConstant: 18).isActive = true
            let temperature = label(column.temperature, NotchPopoverStyle.monoMetricFont, NotchPopoverStyle.primaryText)
            var parts: [NSView] = [time, picture, temperature]
            // Where any hour may rain, every column keeps the line, so they stay level.
            if rainy { parts.append(label(column.rain ?? " ", NotchPopoverStyle.hintFont, NotchPopoverStyle.secondaryText)) }
            let stack = NSStackView(views: parts)
            stack.orientation = .vertical
            stack.alignment = .centerX
            stack.spacing = 3
            speak(stack, as: column.spoken)
            return stack
        }
        let row = NSStackView(views: columnViews)
        row.distribution = .fillEqually
        row.alignment = .top
        row.spacing = 0
        row.setAccessibilityElement(true)
        row.setAccessibilityRole(.group)
        row.setAccessibilityLabel("Hours ahead")
        return row
    }

    private func fit() {
        view.layoutSubtreeIfNeeded()
        let bottom = NotchGlass.isOn ? NotchPopoverStyle.bottomRoom : NotchPopoverStyle.contentInset
        let body = content.arrangedSubviews.isEmpty ? 0 : NotchPopoverStyle.contentInset + content.fittingSize.height
        NotchPopoverStyle.resize(self, popover: host,
                                 to: NSSize(width: NotchPopoverStyle.compactWidth,
                                            height: ceil(header.fittingSize.height + body + bottom)))
    }

    private func announce(_ message: String) {
        guard let window = view.window else { return }
        NSAccessibility.post(element: window, notification: .announcementRequested,
                             userInfo: [.announcement: message, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }

    @objc private func retry() { onRetry() }

    override func cancelOperation(_: Any?) { onClose() }
}
