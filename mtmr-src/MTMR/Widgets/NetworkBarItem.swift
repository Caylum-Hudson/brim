//
//  NetworkBarItem.swift
//  MTMR
//
//  Created by Anton Palgunov on 23/02/2019.
//  Copyright © 2019 Anton Palgunov. All rights reserved.
//

import Cocoa

class NetworkBarItem: CustomButtonTouchBarItem, Widget {
    static var name: String = "network"
    static var identifier: String = "com.toxblh.mtmr.network"

    private let flip: Bool
    private let units: String
    private var pipe: Pipe?
    private var outputHandle: FileHandle?
    private var bandwidthProcess: Process?
    private var terminationObserver: NSObjectProtocol?
    private let stateLock = NSLock()
    private var pendingOutput = Data()
    private var isStopped = false

    init(identifier: NSTouchBarItem.Identifier, flip: Bool = false, units: String) {
        self.flip = flip
        self.units = units
        super.init(identifier: identifier, title: " ")
        startMonitoringProcess()
    }

    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func startMonitoringProcess() {
        let pipe = Pipe()
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/netstat")
        process.arguments = ["-w1", "-l", "en0"]
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        let outputHandle = pipe.fileHandleForReading

        stateLock.lock()
        isStopped = false
        pendingOutput.removeAll(keepingCapacity: true)
        self.pipe = pipe
        self.outputHandle = outputHandle
        self.bandwidthProcess = process
        stateLock.unlock()

        terminationObserver = NotificationCenter.default.addObserver(
            forName: Process.didTerminateNotification,
            object: process,
            queue: .main
        ) { [weak self] _ in
            self?.stopMonitoringProcess(terminate: false)
        }

        // readabilityHandler executes off the main thread so pipe reads never block UI rendering.
        outputHandle.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard let self else {
                handle.readabilityHandler = nil
                return
            }
            if data.isEmpty {
                handle.readabilityHandler = nil
                self.stopMonitoringProcess(terminate: true)
                return
            }
            self.processNetworkData(data)
        }

        do {
            try process.run()
        } catch {
            stopMonitoringProcess(terminate: false)
            NSLog("Could not start network monitor: %@", error.localizedDescription)
        }
    }

    private func processNetworkData(_ data: Data) {
        var latestSample: (up: String, down: String)?

        stateLock.lock()
        guard !isStopped else {
            stateLock.unlock()
            return
        }
        pendingOutput.append(data)
        // netstat emits a header and one row per interval. Process complete
        // lines only, and cap retained data if an unexpected producer floods
        // the pipe without line breaks.
        if pendingOutput.count > 16_384 {
            pendingOutput.removeAll(keepingCapacity: true)
        } else if let text = String(data: pendingOutput, encoding: .utf8),
                  let lastNewline = text.lastIndex(of: "\n") {
            let complete = text[..<lastNewline]
            pendingOutput = Data(text[text.index(after: lastNewline)...].utf8)
            for line in complete.split(whereSeparator: \.isNewline) {
                let columns = line.split(whereSeparator: \.isWhitespace)
                if columns.count >= 6, let down = UInt64(columns[2]), let up = UInt64(columns[5]) {
                    latestSample = (up: getHumanizeSize(speed: up), down: getHumanizeSize(speed: down))
                }
            }
        }
        stateLock.unlock()

        if let sample = latestSample {
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.stateLock.lock()
                let stopped = self.isStopped
                self.stateLock.unlock()
                guard !stopped else { return }
                self.setTitle(up: sample.up, down: sample.down)
            }
        }
    }

    private func stopMonitoringProcess(terminate: Bool) {
        stateLock.lock()
        if isStopped {
            stateLock.unlock()
            return
        }
        isStopped = true
        let handle = outputHandle
        let process = bandwidthProcess
        let observer = terminationObserver
        outputHandle = nil
        pipe = nil
        bandwidthProcess = nil
        terminationObserver = nil
        pendingOutput.removeAll(keepingCapacity: false)
        stateLock.unlock()

        handle?.readabilityHandler = nil
        if let observer {
            NotificationCenter.default.removeObserver(observer)
        }
        if terminate, let process, process.isRunning {
            process.terminate()
        }
        try? handle?.close()
    }

    deinit {
        stopMonitoringProcess(terminate: true)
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
