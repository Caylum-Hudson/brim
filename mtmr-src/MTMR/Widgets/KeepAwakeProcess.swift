import Cocoa
import Darwin

/// Keeps the Mac awake from outside Brim, so a session carries on when Brim
/// quits, crashes or updates.
///
/// A small shell script runs `caffeinate` and ends the session itself: on time,
/// at low battery, or when the watched app closes. Its arguments describe the
/// session, so a newly opened Brim finds it by reading the process list. There
/// is no saved process ID that could later belong to something else.
struct KeepAwakeProcess: Equatable {
    struct Rules: Equatable {
        /// nil when the session runs until it's turned off.
        var end: Date?
        var minutes = 0
        var stopsAtLowBattery = false
        var watchedApp: String?
        var startedByWatchedApp = false
    }

    let pid: pid_t
    let rules: Rules
    private let started: Int

    static func == (one: Self, other: Self) -> Bool { one.pid == other.pid && one.started == other.started }

    static let lowBatteryPercent = 20
    private static let marker = "brim-keep-awake"
#if STUDIO_SELF_TEST
    /// Lets the checks stand in for `pmset` and `lsappinfo`, and wait less.
    static var toolPath = "/usr/bin:/bin:/usr/sbin:/sbin"
    static var checkSeconds = 30
#else
    private static let toolPath = "/usr/bin:/bin:/usr/sbin:/sbin"
    private static let checkSeconds = 30
#endif

    /// Left behind when low battery ends a session. It holds the battery percentage.
    private static var noteURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/TouchBarStudio/keep-awake-stopped")
    }

    /// While Brim is closed nobody can see the session, so low battery always ends it.
    /// Logging out ends it too.
    private static let script = """
    cd /
    note=$1 brim=$2 end=$4 low=$6 app=$7 seen=$8
    caffeinate -di -w $$ &
    awake=$!
    while kill -0 $awake 2>/dev/null; do
      left=$CHECK_SECONDS
      if [ "$end" -gt 0 ]; then
        now=$(date +%s)
        [ "$now" -ge "$end" ] && break
        [ $((end - now)) -lt "$left" ] && left=$((end - now))
      fi
      pgrep -aqx -u "$(id -u)" loginwindow || break
      if [ -n "$app" ]; then
        if [ -n "$(lsappinfo find bundleid="$app")" ]; then seen=1
        elif [ "$seen" = 1 ]; then break; fi
      fi
      if [ "$low" = 1 ] || [ -z "$(lsappinfo find bundleid="$brim")" ]; then
        battery=$(pmset -g batt)
        case $battery in *"'Battery Power'"*InternalBattery*%*)
          percent=${battery#*InternalBattery}
          percent=${percent%%%*}
          percent=${percent##*[!0-9]}
          if [ "${percent:-100}" -le \(lowBatteryPercent) ]; then
            echo "$percent" > "$note"
            break
          fi
        esac
      fi
      sleep "$left"
    done
    kill $awake 2>/dev/null
    """

    static func start(_ rules: Rules) -> KeepAwakeProcess? {
        let now = Int(Date().timeIntervalSince1970)
        let arguments = [
            "/bin/sh", "-c", script, marker, noteURL.path, Bundle.main.bundleIdentifier ?? "", String(now),
            String(rules.end.map { Int($0.timeIntervalSince1970.rounded(.up)) } ?? 0), String(rules.minutes),
            rules.stopsAtLowBattery ? "1" : "0", rules.watchedApp ?? "", rules.startedByWatchedApp ? "1" : "0",
        ]
        try? FileManager.default.createDirectory(at: noteURL.deletingLastPathComponent(), withIntermediateDirectories: true)

        // Its own session and none of Brim's files, so nothing that ends Brim reaches it.
        var attributes: posix_spawnattr_t?
        var files: posix_spawn_file_actions_t?
        posix_spawnattr_init(&attributes)
        posix_spawn_file_actions_init(&files)
        defer {
            posix_spawnattr_destroy(&attributes)
            posix_spawn_file_actions_destroy(&files)
        }
        var none = sigset_t(), all = sigset_t()
        sigemptyset(&none)
        sigfillset(&all)
        posix_spawnattr_setsigmask(&attributes, &none)
        posix_spawnattr_setsigdefault(&attributes, &all)
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETSID | POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_SETSIGDEF))
        for descriptor in 0...2 as ClosedRange<Int32> {
            posix_spawn_file_actions_addopen(&files, descriptor, "/dev/null", O_RDWR, 0)
        }

        func copy(_ text: String) -> UnsafeMutablePointer<CChar>? { strdup(text) }
        var argv = arguments.map(copy) + [nil]
        var environment = ["PATH=\(toolPath)", "CHECK_SECONDS=\(checkSeconds)"].map(copy) + [nil]
        defer { (argv + environment).forEach { free($0) } }
        var pid: pid_t = 0
        guard posix_spawn(&pid, "/bin/sh", &files, &attributes, &argv, &environment) == 0 else { return nil }
        return KeepAwakeProcess(pid: pid, rules: rules, started: now)
    }

    /// Every session this copy of Brim started that is still running, newest first.
    static func running() -> [KeepAwakeProcess] {
        var query = [CTL_KERN, KERN_PROC, KERN_PROC_UID, Int32(bitPattern: getuid())]
        var size = 0
        guard sysctl(&query, 4, nil, &size, nil, 0) == 0 else { return [] }
        size += 32 * MemoryLayout<kinfo_proc>.stride
        var list = [kinfo_proc](repeating: kinfo_proc(), count: size / MemoryLayout<kinfo_proc>.stride)
        guard sysctl(&query, 4, &list, &size, nil, 0) == 0 else { return [] }
        return list.prefix(size / MemoryLayout<kinfo_proc>.stride)
            .compactMap { KeepAwakeProcess(running: $0.kp_proc.p_pid) }
            .sorted { ($0.started, $0.pid) > ($1.started, $1.pid) }
    }

    /// Only succeeds for a session this copy of Brim started. The script's own
    /// short-lived subshells carry the same arguments, but don't lead a group.
    private init?(running pid: pid_t) {
        guard getpgid(pid) == pid, let arguments = Self.arguments(of: pid), arguments.count == 12,
              arguments[1] == "-c", arguments[3] == Self.marker, arguments[4] == Self.noteURL.path,
              arguments[5] == Bundle.main.bundleIdentifier ?? "",
              let started = Int(arguments[6]), let end = Int(arguments[7]), let minutes = Int(arguments[8]) else { return nil }
        self.init(pid: pid, rules: Rules(end: end > 0 ? Date(timeIntervalSince1970: TimeInterval(end)) : nil, minutes: minutes,
                                         stopsAtLowBattery: arguments[9] == "1",
                                         watchedApp: arguments[10].isEmpty ? nil : arguments[10],
                                         startedByWatchedApp: arguments[11] == "1"), started: started)
    }

    private init(pid: pid_t, rules: Rules, started: Int) {
        self.pid = pid
        self.rules = rules
        self.started = started
    }

    /// Only ever stops a session Brim started, even if its process ID has been reused.
    func stop() {
        // Zero means it's a child of this Brim and still running, so the ID is certainly ours.
        switch waitpid(pid, nil, WNOHANG) {
        case 0: break
        case -1 where Self(running: pid)?.started == started: break
        default: return
        }
        // The script leads its own group, which also holds caffeinate.
        kill(-pid, SIGTERM)
        let pid = pid
        DispatchQueue.global(qos: .utility).async { waitpid(pid, nil, 0) }
    }

    /// The percentage at which low battery ended a session, reported once.
    static func takeLowBatteryNote() -> Int? {
        guard let text = try? String(contentsOf: noteURL, encoding: .utf8) else { return nil }
        try? FileManager.default.removeItem(at: noteURL)
        return Int(text.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private static func arguments(of pid: pid_t) -> [String]? {
        var query = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&query, 3, nil, &size, nil, 0) == 0, size > 4 else { return nil }
        var bytes = [UInt8](repeating: 0, count: size)
        guard sysctl(&query, 3, &bytes, &size, nil, 0) == 0, size > 4 else { return nil }
        // The argument count, the program's path, padding, then each argument.
        let count = bytes.withUnsafeBytes { Int($0.loadUnaligned(as: Int32.self)) }
        var rest = bytes[4..<size].drop { $0 != 0 }.drop { $0 == 0 }
        var found: [String] = []
        while found.count < count, let end = rest.firstIndex(of: 0) {
            found.append(String(decoding: rest[..<end], as: UTF8.self))
            rest = rest[(end + 1)...]
        }
        return found.count == count ? found : nil
    }
}

#if STUDIO_SELF_TEST
extension KeepAwakeProcess {
    /// The same session after its process ID has gone to something else.
    func reused(by pid: pid_t) -> KeepAwakeProcess { KeepAwakeProcess(pid: pid, rules: rules, started: started) }
}
#endif
