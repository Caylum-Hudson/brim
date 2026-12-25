#if STUDIO_SELF_TEST
import Cocoa

/// Runs real Keep Awake sessions, with stand-ins for the battery and the list of open apps.
enum KeepAwakeChecks {
    static func run() {
        let files = FileManager.default
        let tools = files.temporaryDirectory.appendingPathComponent("brim-keep-awake-\(UUID().uuidString)")
        try! files.createDirectory(at: tools, withIntermediateDirectories: true)
        let realPath = KeepAwakeProcess.toolPath, realSeconds = KeepAwakeProcess.checkSeconds
        KeepAwakeProcess.toolPath = "\(tools.path):\(realPath)"
        KeepAwakeProcess.checkSeconds = 1
        defer {
            KeepAwakeProcess.running().forEach { $0.stop() }
            KeepAwakeProcess.toolPath = realPath
            KeepAwakeProcess.checkSeconds = realSeconds
            try? files.removeItem(at: tools)
        }
        func write(_ name: String, _ text: String) { try! text.write(to: tools.appendingPathComponent(name), atomically: true, encoding: .utf8) }
        func tool(_ name: String, _ text: String) {
            write(name, "#!/bin/sh\n\(text)\n")
            try! files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tools.appendingPathComponent(name).path)
        }
        func battery(_ percent: Int, _ source: String = "Battery Power") {
            write("battery", "Now drawing from '\(source)'\n -InternalBattery-0 (id=7471203)\t\(percent)%; discharging; 3:07 remaining present: true\n")
        }
        func open(_ apps: String...) { write("apps", apps.map { "bundleid=\($0)\n" }.joined()) }
        tool("pmset", "cat '\(tools.path)/battery'")
        tool("lsappinfo", "grep -Fx \"$2\" '\(tools.path)/apps'")
        let brim = Bundle.main.bundleIdentifier ?? ""
        battery(80)
        open()

        func wait(_ seconds: Double, until done: () -> Bool) -> Bool {
            let end = Date().addingTimeInterval(seconds)
            while !done() {
                if Date() > end { return false }
                RunLoop.current.run(until: Date().addingTimeInterval(0.05))
            }
            return true
        }
        func isRunning(_ session: KeepAwakeProcess) -> Bool { KeepAwakeProcess.running().contains(session) }
        @discardableResult func output(_ command: String) -> String {
            let shell = Process(), pipe = Pipe()
            shell.executableURL = URL(fileURLWithPath: "/bin/sh")
            shell.arguments = ["-c", command]
            shell.standardOutput = pipe
            try! shell.run()
            return String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        func start(_ rules: KeepAwakeProcess.Rules) -> KeepAwakeProcess {
            let session = KeepAwakeProcess.start(rules)!
            precondition(wait(3) { isRunning(session) }, "A session must be found by its arguments")
            return session
        }
        precondition(wait(3) { KeepAwakeProcess.running().isEmpty }, "No session may be left over")

        // Reopening Brim finds the session and can turn it off.
        let first = KeepAwakeSession.reopened()
        precondition(!first.isAwakeActive && first.activate(durationMinutes: 30), "Keep Awake must start")
        let session = KeepAwakeProcess.running()[0]
        precondition(wait(3) { output("/usr/bin/pmset -g assertions").contains("Process ID \(session.pid)") }, "macOS must be told to stay awake")
        precondition(getsid(session.pid) == session.pid, "The session must not share Brim's process group")
        let second = KeepAwakeSession.reopened()
        precondition(second.isAwakeActive && second.activeDurationMinutes == 30 && abs(second.expiresAt!.timeIntervalSinceNow - 1800) < 10,
                     "A reopened Brim must show the session as on")
        second.deactivate()
        precondition(wait(3) { !isRunning(session) && !first.isAwakeActive }, "A reopened Brim must be able to turn it off")
        precondition(wait(3) { !output("/usr/bin/pmset -g assertions").contains("Process ID \(session.pid)") }, "The Mac must be free to sleep again")

        // A crash while the rules change can leave two. Only the newest is kept.
        let older = start(.init()), newer = start(.init(minutes: 5))
        let reopened = KeepAwakeSession.reopened()
        precondition(reopened.isAwakeActive && wait(3) { KeepAwakeProcess.running().count == 1 }, "Only one session may stay")
        reopened.widgetWasRemoved()
        precondition(wait(3) { !isRunning(older) && !isRunning(newer) }, "Removing the widget must end a session from an earlier Brim")

        // A changed rule reaches the running session.
        precondition(first.activate(durationMinutes: nil))
        let watched = first.watchedAppBundleID
        first.watchedAppBundleID = "example.changed"
        precondition(wait(3) { KeepAwakeProcess.running().map(\.rules.watchedApp) == ["example.changed"] }, "A running session must follow a new rule")
        first.watchedAppBundleID = watched
        first.deactivate()
        precondition(wait(3) { KeepAwakeProcess.running().isEmpty })

        // Making the widget, as Studio does to show or carry it, starts nothing. A layout in use does.
        let rule = UserDefaults.standard.string(forKey: KeepAwakeSession.watchAppBundleIDKey)
        UserDefaults.standard.set("com.apple.finder", forKey: KeepAwakeSession.watchAppBundleIDKey)
        let shared = KeepAwakeSession.shared
        let shown = NotchKeepAwakeBarItem(identifier: .init("checks.keepAwake"))
        precondition(!shown.isAwakeActive, "A widget that is only shown must not start a session")
        shared.widgetDidAppear()
        precondition(shown.isAwakeActive, "The open app must start a session")
        shared.widgetWasRemoved()
        UserDefaults.standard.set(rule, forKey: KeepAwakeSession.watchAppBundleIDKey)
        precondition(wait(3) { KeepAwakeProcess.running().isEmpty })

        // Somebody else's process is never stopped.
        let stranger = pid_t(output("sleep 60 >/dev/null 2>&1 & echo $!"))!
        let gone = start(.init())
        gone.stop()
        precondition(wait(3) { !isRunning(gone) })
        gone.reused(by: stranger).stop()
        precondition(kill(stranger, 0) == 0, "A reused process ID must not be stopped")
        kill(stranger, SIGKILL)

        // Everything below ends without Brim doing anything.
        let timed = start(.init(end: Date().addingTimeInterval(2), minutes: 1))
        precondition(wait(5) { !isRunning(timed) }, "A timed session must end on time")

        battery(20)
        let closed = start(.init())
        precondition(wait(4) { !isRunning(closed) }, "Low battery must end every session while Brim is closed")
        precondition(KeepAwakeSession.reopened().lowBatteryStatusMessage == "Auto-stopped at 20% battery", "Brim must say why it ended")
        precondition(KeepAwakeSession.reopened().lowBatteryStatusMessage == nil, "The reason is given once")

        open(brim)
        let ruled = start(.init(stopsAtLowBattery: true))
        precondition(wait(4) { !isRunning(ruled) }, "The battery rule must also hold while Brim is open")
        _ = KeepAwakeProcess.takeLowBatteryNote()
        let unruled = start(.init())
        precondition(!wait(2.5) { !isRunning(unruled) }, "With Brim open and the rule off, the session carries on")
        open()
        battery(9, "AC Power")
        precondition(!wait(2.5) { !isRunning(unruled) }, "A charging Mac stays awake")
        battery(21)
        precondition(!wait(2.5) { !isRunning(unruled) }, "21% is not low yet")
        battery(20)
        precondition(wait(4) { !isRunning(unruled) }, "20% is low")
        _ = KeepAwakeProcess.takeLowBatteryNote()

        battery(80)
        open("example.app")
        let following = start(.init(watchedApp: "example.app"))
        precondition(!wait(2.5) { !isRunning(following) }, "The session lasts while the watched app is open")
        open()
        precondition(wait(4) { !isRunning(following) }, "The session must end when the watched app closes")
        let waiting = start(.init(watchedApp: "example.app"))
        precondition(!wait(2.5) { !isRunning(waiting) }, "A watched app that was never open doesn't end the session")
        output("pkill -P \(waiting.pid) caffeinate")
        precondition(wait(4) { !isRunning(waiting) }, "A session that no longer keeps the Mac awake must not look active")
    }
}
#endif
