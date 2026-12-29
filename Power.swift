import Foundation

enum Source: String, Equatable {
    case ac = "-c", battery = "-b", ups = "-u"

    init?(_ output: String) {
        guard let first = output.split(whereSeparator: \.isNewline).first else { return nil }
        if first.contains("'AC Power'") { self = .ac }
        else if first.contains("'Battery Power'") { self = .battery }
        else if first.contains("'UPS Power'") { self = .ups }
        else { return nil }
    }

#if !POWER_HELPER
    var label: StringKey {
        switch self {
        case .ac: return .ac
        case .battery: return .battery
        case .ups: return .ups
        }
    }
    var symbol: String {
        switch self {
        case .ac: return "powerplug"
        case .battery: return "battery.75"
        case .ups: return "bolt.batteryblock"
        }
    }
#endif
}

enum Setting: String, CaseIterable, Hashable {
    case display = "displaysleep", mac = "sleep"
#if !POWER_HELPER
    var label: StringKey { self == .display ? .display : .mac }
    var symbol: String { self == .display ? "display" : "moon.zzz.fill" }
#endif
}

struct Times: Equatable {
    var display: Int
    var mac: Int

    subscript(_ key: Setting) -> Int {
        get { key == .display ? display : mac }
        set { if key == .display { display = newValue } else { mac = newValue } }
    }
    init(display: Int, mac: Int) {
        self.display = display
        self.mac = mac
    }
    init?(_ text: String) {
        var minutes = [Setting:Int]()
        for line in text.split(whereSeparator: \.isNewline) {
            let fields = line.split(whereSeparator: \.isWhitespace)
            guard fields.count >= 2, let k = Setting(rawValue:String(fields[0])),
                  let n = Int(fields[1]), n >= 0 else { continue }
            minutes[k] = n
        }
        guard let d = minutes[.display], let s = minutes[.mac] else { return nil }
        self.init(display:d, mac:s)
    }
    var sleepsFirst: Bool { mac > 0 && (display == 0 || mac < display) }
    var limitingDisplay: Times { sleepsFirst ? Times(display:mac,mac:mac) : self }
}

struct Profile: Equatable {
    let source: Source
    let times: Times

    static func read() -> Self? {
        guard let source = Source(query("ps")), let times = Times(query("live")),
              Source(query("ps")) == source else { return nil }
        return Self(source:source, times:times)
    }
    private static func query(_ kind: String) -> String {
        let task = Process(), pipe = Pipe()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        task.arguments = ["-g", kind]
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        do { try task.run() } catch { return "" }
        let result = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        return task.terminationStatus == 0 ? String(decoding:result, as:UTF8.self) : ""
    }
    // Only enumerated pmset options and validated integers reach the privileged command.
    func arguments(to desired: Times) -> [String]? {
        guard !desired.sleepsFirst else { return nil }
        var args = [source.rawValue]
        for key in Setting.allCases where times[key] != desired[key] {
            guard (0...1440).contains(desired[key]) else { return nil }
            args += [key.rawValue, String(desired[key])]
        }
        return args.count > 1 ? args : nil
    }
}

#if !POWER_HELPER
import IOKit.pwr_mgt

enum Outcome { case applied, cancelled, failed, unavailable, stale }

// No timeout. The display stays awake for the lifetime of this assertion.
final class DisplayHold {
    static let name = "SleepBar Temporary Display Hold"
    private let id: IOPMAssertionID

    init?() {
        var token: IOPMAssertionID = 0
        guard IOPMAssertionCreateWithName(kIOPMAssertPreventUserIdleDisplaySleep as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn), Self.name as CFString, &token) == kIOReturnSuccess
            else { return nil }
        id = token
    }

    deinit { IOPMAssertionRelease(id) }
}

// One-shot display sleep, separate from the privileged settings writer.
enum DisplaySleep {
    static let executable = URL(fileURLWithPath:"/usr/bin/pmset")
    static let arguments = ["displaysleepnow"]
    static func run() -> Bool {
        let task = Process()
        task.executableURL = executable
        task.arguments = arguments
        task.standardOutput = FileHandle.nullDevice
        task.standardError = FileHandle.nullDevice
        do { try task.run() } catch { return false }
        task.waitUntilExit()
        return task.terminationStatus == 0
    }
}
#endif
