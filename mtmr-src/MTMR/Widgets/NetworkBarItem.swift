//
//  NetworkBarItem.swift
//  MTMR
//
//  Created by Anton Palgunov on 23/02/2019.
//  Copyright © 2019 Anton Palgunov. All rights reserved.
//

import Cocoa

class NetworkBarItem: CustomButtonTouchBarItem, Widget {
    private var speeds = (down: "—", up: "—")
    override var notchReadout: NotchReadout {
        var readout = baseReadout()
        let rows = [(symbol: "arrow.down", text: speeds.down), (symbol: "arrow.up", text: speeds.up)]
        readout.kind = .rows(flip ? rows.reversed() : rows)
        readout.detail = "\(speeds.down) down, \(speeds.up) up"
        return readout
    }

    static var name: String = "network"
    static var identifier: String = "com.toxblh.mtmr.network"

    private let flip: Bool
    private let units: String
    private var timer: Timer?
    private var activeObserver: NSObjectProtocol?
    private var previous: (down: UInt64, up: UInt64, time: TimeInterval)?

    init(identifier: NSTouchBarItem.Identifier, flip: Bool = false, units: String) {
        self.flip = flip
        self.units = units
        super.init(identifier: identifier, title: " ")
        activeObserver = NotificationCenter.default.addObserver(
            forName: BrimActivityGate.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.start() }
        start()
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        timer?.invalidate()
        if let activeObserver { NotificationCenter.default.removeObserver(activeObserver) }
    }

    /// Reads the counters once a second, and only while someone can see them.
    private func start() {
        guard timer == nil else { return }
        previous = nil
        update()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            guard BrimActivityGate.shared.shouldPoll() else {
                self?.timer?.invalidate()
                self?.timer = nil
                return
            }
            self?.update()
        }
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func update() {
        guard let now = Self.byteCounters() else { return }
        let time = ProcessInfo.processInfo.systemUptime
        defer { previous = (now.down, now.up, time) }
        guard let previous, time > previous.time else { return }
        let elapsed = time - previous.time
        // Counters restart when an interface goes away; show nothing rather than a spike.
        let down = now.down >= previous.down ? UInt64(Double(now.down - previous.down) / elapsed) : 0
        let up = now.up >= previous.up ? UInt64(Double(now.up - previous.up) / elapsed) : 0
        setTitle(up: getHumanizeSize(speed: up), down: getHumanizeSize(speed: down))
    }

    /// Total bytes through the Mac's Wi-Fi and Ethernet interfaces (en0, en1, …).
    static func byteCounters() -> (down: UInt64, up: UInt64)? {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var length = 0
        guard sysctl(&mib, UInt32(mib.count), nil, &length, nil, 0) == 0, length > 0 else { return nil }
        var buffer = [UInt8](repeating: 0, count: length)
        guard sysctl(&mib, UInt32(mib.count), &buffer, &length, nil, 0) == 0 else { return nil }
        var down: UInt64 = 0
        var up: UInt64 = 0
        buffer.withUnsafeBytes { raw in
            var offset = 0
            while offset + MemoryLayout<if_msghdr>.size <= length {
                let header = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr.self)
                guard header.ifm_msglen > 0 else { return }
                if Int32(header.ifm_type) == RTM_IFINFO2, offset + MemoryLayout<if_msghdr2>.size <= length {
                    let info = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                    var name = [CChar](repeating: 0, count: Int(IF_NAMESIZE))
                    if if_indextoname(UInt32(info.ifm_index), &name) != nil, String(cString: name).hasPrefix("en") {
                        down += info.ifm_data.ifi_ibytes
                        up += info.ifm_data.ifi_obytes
                    }
                }
                offset += Int(header.ifm_msglen)
            }
        }
        return (down, up)
    }

    func getHumanizeSize(speed: UInt64) -> String {
        switch units {
        case "B/s":
            return String(format: "%llu B/s", speed)
        case "KB/s":
            return String(format: "%.1f KB/s", Double(speed) / 1024)
        case "MB/s":
            return String(format: "%.1f MB/s", Double(speed) / (1024 * 1024))
        case "GB/s":
            return String(format: "%.2f GB/s", Double(speed) / (1024 * 1024 * 1024))
        default:
            if speed < 1024 {
                return String(format: "%llu B/s", speed)
            } else if speed < (1024 * 1024) {
                return String(format: "%.1f KB/s", Double(speed) / 1024)
            } else if speed < (1024 * 1024 * 1024) {
                return String(format: "%.1f MB/s", Double(speed) / (1024 * 1024))
            } else {
                return String(format: "%.2f GB/s", Double(speed) / (1024 * 1024 * 1024))
            }
        }
    }

    func appendUpSpeed(appendString: NSMutableAttributedString, up: String, titleFont: NSFont, newStr: Bool = false) {
        appendString.append(NSMutableAttributedString(
            string: newStr ? "\n↑" : "↑",
            attributes: [
                .foregroundColor: NSColor.systemBlue,
                .font: titleFont,
            ]
        ))

        appendString.append(NSMutableAttributedString(
            string: up,
            attributes: [
                .font: titleFont,
            ]
        ))
    }

    func appendDownSpeed(appendString: NSMutableAttributedString, down: String, titleFont: NSFont, newStr: Bool = false) {
        appendString.append(NSMutableAttributedString(
            string: newStr ? "\n↓" : "↓",
            attributes: [
                .foregroundColor: NSColor.systemRed,
                .font: titleFont,
            ]
        ))

        appendString.append(NSMutableAttributedString(
            string: down,
            attributes: [
                .font: titleFont,
            ]
        ))
    }

    func setTitle(up: String, down: String) {
        speeds = (down, up)
        let titleFont = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .light)
        let newTitle = NSMutableAttributedString(string: "")

        if flip {
            appendUpSpeed(appendString: newTitle, up: up, titleFont: titleFont)
            appendDownSpeed(appendString: newTitle, down: down, titleFont: titleFont, newStr: true)
        } else {
            appendDownSpeed(appendString: newTitle, down: down, titleFont: titleFont)
            appendUpSpeed(appendString: newTitle, up: up, titleFont: titleFont, newStr: true)
        }

        attributedTitle = newTitle
    }
}
