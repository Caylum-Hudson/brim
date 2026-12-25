import Cocoa

class TimeTouchBarItem: CustomButtonTouchBarItem {
    private static func printsTime(_ format: String) -> Bool {
        format.components(separatedBy: "'").enumerated().contains { $0.offset % 2 == 0 && $0.element.contains { "HhKkms".contains($0) } }
    }

    override var notchReadout: NotchReadout {
        var readout = baseReadout()
        let showsTime = Self.printsTime(dateFormatter.dateFormat ?? "")
        readout.symbol = showsTime ? "clock.fill" : "calendar"
        readout.name = showsTime ? dayFormatter.string(from: Date()) : "Date"
        readout.kind = .value(title.trimmingCharacters(in: .whitespacesAndNewlines))
        return readout
    }

    private let dateFormatter = DateFormatter()
    private lazy var dayFormatter: DateFormatter = {
        let day = DateFormatter()
        day.locale = dateFormatter.locale
        day.timeZone = dateFormatter.timeZone
        day.setLocalizedDateFormatFromTemplate("EEE d MMM")
        return day
    }()
    private let step: TimeInterval
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []

    init(identifier: NSTouchBarItem.Identifier, formatTemplate: String, timeZone: String? = nil, locale: String? = nil) {
        step = Self.showsSeconds(formatTemplate) ? 1 : 60
        dateFormatter.dateFormat = formatTemplate
        if let locale = locale {
            dateFormatter.locale = Locale(identifier: locale)
        }
        if let abbr = timeZone {
            dateFormatter.timeZone = TimeZone(identifier: abbr) ?? TimeZone(abbreviation: abbr)
        }
        super.init(identifier: identifier, title: " ")
        isBordered = false
        for name in [BrimActivityGate.didBecomeActiveNotification, .NSSystemClockDidChange, .NSSystemTimeZoneDidChange] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.updateAndSchedule()
            })
        }
        updateAndSchedule()
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        timer?.invalidate()
        observers.forEach(NotificationCenter.default.removeObserver)
    }

    /// Whether the format prints seconds or fractions, ignoring quoted text.
    static func showsSeconds(_ format: String) -> Bool {
        let unquoted = format.components(separatedBy: "'").enumerated().filter { $0.offset % 2 == 0 }.map(\.element).joined()
        return unquoted.contains { "sSA".contains($0) }
    }

    /// Ticks exactly when the text can change, and stops while it can't be seen.
    private func updateAndSchedule() {
        updateTime()
        timer?.invalidate()
        timer = nil
        guard BrimActivityGate.shared.shouldPoll() else { return }
        let now = Date().timeIntervalSinceReferenceDate
        let next = (floor(now / step) + 1) * step
        let timer = Timer(fire: Date(timeIntervalSinceReferenceDate: next), interval: 0, repeats: false) { [weak self] _ in
            self?.updateAndSchedule()
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    @objc func updateTime() {
        let text = dateFormatter.string(from: Date())
        if title != text { title = text }
    }
}
