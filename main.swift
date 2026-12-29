import AppKit
import SwiftUI
import Combine

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let model = Model()
    lazy var surface = Surface(model:model)
    let status = NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
    var timer: Timer?
    var loading = false
    var generation = 0
    var layoutUpdate: AnyCancellable?
    var displayCommand: @Sendable () -> Bool = DisplaySleep.run
    private var pendingSleep = false
    private var normalIcon: NSImage?
    private let holdIcon = NSImage(systemSymbolName:"sun.max.fill", accessibilityDescription:nil)

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if !SELF_TEST
        if let id = Bundle.main.bundleIdentifier,
           let other = NSRunningApplication.runningApplications(withBundleIdentifier:id).first(where:{
               $0.processIdentifier != ProcessInfo.processInfo.processIdentifier && !$0.isTerminated
           }) {
            NSWorkspace.shared.openApplication(at:other.bundleURL ?? Bundle.main.bundleURL,
                                               configuration:.init())
            NSApp.terminate(nil)
            return
        }
        #endif
        guard let button = status.button else { NSApp.terminate(nil); return }
        let icon = NSImage(named:"SleepBarTemplate") ?? NSImage(systemSymbolName:"moon.zzz",accessibilityDescription:nil)
        icon?.size = NSSize(width:22,height:18)
        icon?.isTemplate = true
        normalIcon = icon
        holdIcon?.size = NSSize(width:22,height:18)
        holdIcon?.isTemplate = true
        button.image = icon
        button.imagePosition = .imageOnly
        button.target = self
        button.action = #selector(toggle)
        button.toolTip = "SleepBar"
        button.setAccessibilityLabel("SleepBar")
        model.onUpdate = { [weak self] in self?.updateButton() }
        model.onBusy = { [weak self] busy in
            guard let self, !busy, surface.isVisible else { return }
            surface.makeKeyAndOrderFront(nil)
        }
        model.onDisplaySleep = { [weak self] in self?.turnOffDisplay() }
        surface.delegate = self
        layoutUpdate = model.objectWillChange.sink { [weak self] in
            DispatchQueue.main.async { [weak self] in
                if let self, self.surface.isVisible { self.surface.fit() }
            }
        }
        model.load(model.reader())
        let timer = Timer(timeInterval:60, target:self, selector:#selector(refresh), userInfo:nil, repeats:true)
        timer.tolerance = 6
        RunLoop.main.add(timer, forMode:.common)
        self.timer = timer
        NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(refresh),name:NSWorkspace.didWakeNotification,object:nil)
        NotificationCenter.default.addObserver(self,selector:#selector(refresh),name:.NSProcessInfoPowerStateDidChange,object:nil)
        #if SELF_TEST
        Task { await runTests(self) }
        #endif
    }
    func applicationWillTerminate(_ notification: Notification) {
        model.setHolding(false)
    }
    func updateButton() {
        guard let button = status.button else { return }
        let times = model.current?.times.limitingDisplay
        let strings = model.strings
        let holding = model.isHolding
        button.image = holding ? (holdIcon ?? normalIcon) : normalIcon
        let hint = holding ? strings[.holdDisplay] : times.map { strings.summary($0) } ?? strings[.readFailed]
        button.toolTip = "SleepBar · " + hint
        button.setAccessibilityLabel("SleepBar · " + hint)
        if model.showTimes, let times {
            button.imagePosition = .imageLeading
            button.title = " " + strings.summary(times, short:true)
        } else {
            button.title = ""
            button.imagePosition = .imageOnly
        }
    }
    @objc func refresh() {
        guard !surface.isVisible, !loading, !model.busy else { return }
        loading = true
        let previous = generation
        Task {
            let profile = await Task.detached(priority:.utility) { Profile.read() }.value
            loading = false
            if !surface.isVisible && previous == generation && !model.busy && profile != model.current {
                model.load(profile)
            }
        }
    }
    @objc func toggle() {
        guard !model.busy, !pendingSleep, let button = status.button else { return }
        if surface.isVisible { surface.orderOut(nil); return }
        generation += 1
        model.load(model.reader())
        surface.present(at:button)
    }
    func turnOffDisplay() {
        guard !pendingSleep, !model.busy else { return }
        pendingSleep = true
        surface.orderOut(nil)
        let command = displayCommand
        Task {
            let ok = await Task.detached(priority:.userInitiated) { command() }.value
            pendingSleep = false
            if !ok, let button = status.button {
                model.notice = .displayFailed
                surface.present(at:button)
            }
        }
    }
    func windowDidResignKey(_ notification:Notification) {
        guard !model.busy else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.model.busy, self.surface.isVisible, !self.surface.isKeyWindow else { return }
            self.surface.orderOut(nil)
        }
    }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool) -> Bool {
        if !surface.isVisible { toggle() }
        return true
    }
}
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = AppDelegate()
app.delegate = delegate
app.run()
