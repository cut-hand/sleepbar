import AppKit
import SwiftUI

@MainActor
final class Model: ObservableObject {
    @Published var current: Profile?
    @Published var draft = Times(display:0,mac:0)
    @Published var inputs = [Setting:String]()
    @Published var notice: StringKey?
    private static let languageKey = "interfaceLanguage"
    @Published var language: AppLanguage? {
        didSet {
            UserDefaults.standard.set(language?.rawValue, forKey: Self.languageKey)
            strings = Strings(language)
            onUpdate?()
        }
    }
    private(set) var strings: Strings

    init() {
        let saved = UserDefaults.standard.string(forKey: Self.languageKey).flatMap(AppLanguage.init(rawValue:))
        language = saved
        strings = Strings(saved)
    }
    @Published var success = false
    @Published var busy = false
    @Published var showTimes: Bool = (UserDefaults.standard.object(forKey:"showTimes") as? Bool) ?? false {
        didSet {
            UserDefaults.standard.set(showTimes, forKey:"showTimes")
            onUpdate?()
        }
    }
    @Published private(set) var listing = false
    @Published private(set) var entries: [SleepEntry]?
    @Published private(set) var listFailed = false
    private var scanning: Task<Void,Never>?

    func startListing() {
        guard !busy else { return }
        listing = true
        refreshListing()
    }
    func refreshListing() {
        guard listing else { return }
        scanning?.cancel()
        scanning = Task { [weak self] in
            while !Task.isCancelled {
                let sample = await Task.detached(priority:.utility) { SleepRequest.read() }.value
                guard !Task.isCancelled, self?.listing == true else { return }
                self?.listFailed = sample == nil
                if let self {
                    self.entries = sample.map { SleepEntry.entries($0, strings: self.strings) }
                }
                try? await Task.sleep(nanoseconds:3_000_000_000)
            }
        }
    }
    func stopListing() {
        guard listing else { return }
        scanning?.cancel()
        scanning = nil
        listing = false
        entries = nil
        listFailed = false
    }
    var onUpdate: (() -> Void)?
    var onBusy: ((Bool) -> Void)?
    var onDisplaySleep: (() -> Void)?
    @Published private var hold: DisplayHold?
    var isHolding: Bool { hold != nil }

    func setHolding(_ enabled: Bool) {
        guard enabled != isHolding else { return }
        if enabled {
            guard !busy else { return }
            guard let assertion = DisplayHold() else {
                notice = .holdFailed
                return
            }
            hold = assertion
        } else {
            hold = nil
        }
        if notice == .holdFailed { notice = nil }
        onUpdate?()
    }

    func sleepNow() {
        guard !busy else { return }
        setHolding(false)
        onDisplaySleep?()
    }

    var reader: () -> Profile? = Profile.read
    var writer: @MainActor (Profile, Times) async -> Outcome = { await TimerClient().save($0, $1) }
    var isApproved: () -> Bool = { HelperAccess.approved }
    var manageAccess: @MainActor (Bool, Strings) -> Outcome = { HelperAccess.manage(remove:$0, strings:$1) }
    @Published var serviceInstalled = HelperAccess.installed

    private func configure(remove: Bool) -> Bool {
        let result = manageAccess(remove, strings)
        serviceInstalled = HelperAccess.installed
        switch result {
        case .applied: return true
        case .cancelled: notice = .cancelled
        default: notice = .setupFailed
        }
        return false
    }

    func manageService(remove: Bool) {
        guard !busy else { return }
        clearNotice()
        busy = true
        onBusy?(true)
        defer { busy = false; onBusy?(false) }
        if configure(remove:remove) { notice = remove ? .removed : .authorized }
    }

    func minutes(_ key: Setting) -> Int? {
        guard let input = inputs[key] else { return draft[key] }
        guard !input.isEmpty, input.utf8.allSatisfy({ (48...57).contains($0) }),
              let value = Int(input), (1...1440).contains(value) else { return nil }
        return value
    }

    @discardableResult
    func finishEditing(_ key: Setting) -> Bool {
        guard inputs[key] != nil, let n = minutes(key) else { return false }
        choose(key,n)
        return true
    }

    // Preview the limit while typing, without committing the first digit of a longer time.
    var entered: Times? {
        guard let display = minutes(.display), let mac = minutes(.mac) else { return nil }
        return Times(display:display,mac:mac)
    }
    var desired: Times? { entered?.limitingDisplay }
    func canChoose(_ key: Setting, _ value: Int) -> Bool {
        guard key == .display, let mac = minutes(.mac) else { return true }
        return !Times(display:value,mac:mac).sleepsFirst
    }
    var canSave: Bool {
        guard let current, let desired else { return false }
        return !busy && desired != current.times
    }
    func load(_ profile: Profile?) {
        current = profile
        // Keep the actual system values in current for change detection and pmset.
        if let profile { draft = profile.times.limitingDisplay }
        inputs.removeAll()
        clearNotice()
        if profile?.times.sleepsFirst == true { notice = .displayLimit }
        onUpdate?()
    }
    func clearNotice() {
        notice = nil
        success = false
    }
    func choose(_ key: Setting, _ value: Int?) {
        clearNotice()
        if let value {
            inputs[key] = nil
            draft[key] = value
            if let times = entered, times.sleepsFirst {
                draft.display = times.mac
                if inputs[.display] != nil { inputs[.display] = String(times.mac) }
                notice = .displayLimit
            }
        } else {
            let minutes = (desired ?? draft)[key]
            inputs[key] = minutes > 0 ? String(minutes) : ""
        }
    }
    func apply() async {
        guard canSave, let baseline = current, let value = desired,
              baseline.arguments(to:value) != nil else { return }
        guard reader() == baseline else {
            load(reader())
            notice = .changed
            return
        }
        clearNotice()
        busy = true
        onBusy?(true)
        defer { busy = false; onBusy?(false) }
        if !isApproved() {
            guard configure(remove:false) else { return }
        }
        let result = await writer(baseline,value)
        let actual = reader()
        if result == .unavailable && actual == baseline {
            notice = .unavailable
            return
        }
        if result == .stale {
            load(actual)
            notice = .changed
            return
        }
        if result != .applied && actual == baseline {
            notice = .failed
            return
        }
        load(actual)
        guard actual?.source == baseline.source, actual?.times == value else {
            notice = .mismatch
            return
        }
        success = true
    }
}
