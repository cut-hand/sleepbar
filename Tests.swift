import AppKit
import SwiftUI

@MainActor
func runTests(_ delegate: AppDelegate) async {
    let model = delegate.model
    let strings = Strings(.simplified)
    precondition(AppLanguage.preferred(["zh-HK"]) == .traditional)
    precondition(AppLanguage.preferred(["zh-CN"]) == .simplified)
    precondition(AppLanguage.preferred(["es-MX"]) == .es)
    precondition(AppLanguage.preferred(["pt-PT"]) == .brazilian)
    precondition(AppLanguage.preferred(["ar"]) == .en)
    for language in AppLanguage.allCases {
        let localized = Strings(language)
        let path = Bundle.main.resourceURL!.appendingPathComponent("\(language.rawValue).lproj/Localizable.strings")
        let data = try! Data(contentsOf: path)
        let table = try! PropertyListSerialization.propertyList(from:data,format:nil) as! [String:String]
        precondition(Set(table.keys) == Set(StringKey.allCases.map(\.rawValue)))
        for key in StringKey.allCases {
            precondition(!localized[key].isEmpty && localized[key] == table[key.rawValue], "\(language): \(key)")
        }
        precondition(localized.time(0) == localized[.never] && localized.time(0,short:true) == "∞")
        for short in [true,false] {
            let summary = localized.summary(Times(display:17,mac:120),short:short)
            precondition(summary.contains("17") && summary.contains("2") && !summary.contains("%"))
        }
        precondition(localized.format(.grouped,"42").contains("42"))
        precondition(localized.format(.displayLimit,localized.time(17)).contains("17"))
        precondition(localized.format(.heldBy,"powerd").contains("powerd"))
    }
    print("Verified all localizations and time formats")
    let sampleStart = Date(timeIntervalSince1970:1000)
    let testRequest: [String:Any] = ["AssertType":"PreventUserIdleSystemSleep","Process Name":"coreaudiod","AssertStartWhen":sampleStart,"ResourcesUsed":["audio-in","TestDevice"],"AssertionOnBehalfOfPID":NSNumber(value:ProcessInfo.processInfo.processIdentifier)]
    let request = SleepRequest(testRequest,owner:123)!
    precondition(request.reason(strings) == "使用音频输入" && request.scope == .mac)
    precondition(request.client == ProcessInfo.processInfo.processIdentifier)
    var later = testRequest
    later["AssertStartWhen"] = sampleStart.addingTimeInterval(30)
    let pair = SleepEntry.entries([request,SleepRequest(later,owner:123)!],strings:strings)
    precondition(pair.count == 1 && pair[0].duration(sampleStart.addingTimeInterval(3665)) == "01:01:05")
    precondition(pair[0].duration(sampleStart.addingTimeInterval(360061)) == "100:01:01")
    precondition(SleepRequest(["AssertType":"UserIsActive"],owner:1) == nil)
    precondition(SleepRequest(["AssertType":"ExternalMedia"],owner:1) == nil)
    precondition(SleepRequest(["AssertType":"PreventSystemSleep","AssertLevel":0],owner:1) == nil)
    precondition(SleepRequest(["AssertType":"PreventUserIdleDisplaySleep"],owner:1)?.scope == .screen)
    precondition(SleepRequest(["AssertType":"PreventSystemSleep"],owner:1)?.scope == .mac)
    precondition(SleepEntry.entries([],strings:strings).isEmpty)
    var powerData: [String:Any] = ["AssertType":"PreventUserIdleSystemSleep", "Process Name":"powerd",
                                   "AssertName":"Powerd - Prevent sleep while display is on"]
    let power = SleepRequest(powerData,owner:366)!
    precondition(SleepEntry.entries([power],strings:strings).isEmpty)
    let filtered = SleepEntry.entries([power,request],strings:strings)
    precondition(filtered.count == 1 && filtered[0].reason == request.reason(strings) && filtered[0].since == sampleStart)
    powerData["AssertionOnBehalfOfPID"] = NSNumber(value:ProcessInfo.processInfo.processIdentifier)
    powerData["AssertName"] = "Download"
    let delegated = SleepEntry.entries([power,SleepRequest(powerData,owner:366)!],strings:strings)
    precondition(delegated.count == 1 && delegated[0].reason == "正在下载")
    print("Power management hidden, app requests retained")
    print("Grouping, cause parsing, delegation and durations verified")
    precondition(NSImage(named:"SleepBarTemplate") != nil)
    guard let live = model.current else { fatalError("No live settings") }
    print("Read:",strings[live.source.label],strings.summary(live.times))
    precondition(NSApp.activationPolicy() == .accessory)
    precondition(delegate.status.button?.image?.isTemplate == true)
    precondition(delegate.status.button?.image?.size == NSSize(width:22,height:18))
    precondition(!delegate.surface.isVisible)
    let baseline = Profile(source:.ac,times:.init(display:15,mac:0))
    precondition(Times(" disksleep 1\n displaysleep 15\n sleep 0 (sleep prevented by powerd)") == baseline.times)
    precondition(Times("sleep 15") == nil)
    precondition(baseline.arguments(to:.init(display:5,mac:0)) == ["-c", "displaysleep", "5"])
    precondition(baseline.arguments(to:.init(display:15,mac:35)) == ["-c", "sleep", "35"])
    precondition(baseline.arguments(to:.init(display:10,mac:90)) == ["-c", "displaysleep", "10", "sleep", "90"])
    precondition(baseline.arguments(to:.init(display:0,mac:90)) == nil)
    precondition(baseline.arguments(to:baseline.times) == nil)
    precondition(baseline.arguments(to:.init(display:1441,mac:0)) == nil)
    precondition(Source("Now drawing from 'Battery Power'") == .battery)
    precondition(Source("Now drawing from 'UPS Power'") == .ups)
    precondition(Profile(source:.battery,times:baseline.times).arguments(to:.init(display:0,mac:0)) == ["-b", "displaysleep", "0"])
    await checkDisplayLimit()
    await checkDisplayHold()
    await checkAccess(baseline)
    var simulated = baseline
    model.reader = {simulated}
    model.load(simulated)
    var commands = [[String]]()
    var authorizations = 0
    var approved = false
    model.isApproved = { approved }
    model.manageAccess = { remove, _ in
        authorizations += 1
        approved = !remove
        return .applied
    }
    model.writer = { commands.append($0.arguments(to:$1)!); return .unavailable }
    precondition(Panel.presets == [5,10,15,30,60])
    if UserDefaults.standard.object(forKey:"showTimes") == nil {
        precondition(!model.showTimes && delegate.status.button?.title == "")
    }
    model.choose(.mac,nil)
    precondition(model.inputs[.mac] == "")
    model.inputs[.mac] = "1440"
    precondition(model.finishEditing(.mac) && model.draft.mac == 1440 && model.inputs[.mac] == nil)
    model.choose(.mac,0)
    precondition(!model.canSave && commands.isEmpty)
    model.choose(.display,nil)
    precondition(model.inputs[.display] == "15")
    for bad in ["","0","-1","1.5","1441","3; echo","   "] {
        model.inputs[.display] = bad
        precondition(!model.canSave && !model.finishEditing(.display))
        await model.apply()
    }
    precondition(commands.isEmpty && authorizations == 0)
    model.inputs[.display] = "7"
    precondition(model.finishEditing(.display) && model.draft.display == 7 && commands.isEmpty)
    model.choose(.mac,30)
    let installer = model.manageAccess
    model.manageAccess = { _,_ in .cancelled }
    await model.apply()
    precondition(model.notice == .cancelled && commands.isEmpty && model.canSave)
    model.manageAccess = installer
    await model.apply()
    precondition(model.notice == .unavailable && authorizations == 1)
    precondition(commands == [["-c", "displaysleep", "7", "sleep", "30"]])
    precondition(model.current == baseline && model.canSave && model.notice != nil)
    model.writer = { _, _ in .failed }
    await model.apply()
    precondition(!model.success && !model.busy && model.canSave)
    model.writer = { profile, times in
        commands.append(profile.arguments(to:times)!)
        simulated = Profile(source:.ac,times:Times(display:7,mac:30))
        return .applied
    }
    await model.apply()
    precondition(model.success && !model.canSave && model.current == simulated)
    model.choose(.mac,45)
    model.writer = { profile, times in
        simulated = Profile(source:profile.source,times:times)
        return .applied
    }
    await model.apply()
    precondition(model.success && simulated.times.mac == 45 && authorizations == 1)
    model.manageService(remove:true)
    precondition(!approved && model.notice == .removed && authorizations == 2)
    print("First-use approval, cancellation, repeat saves and removal verified with stubs")
    model.choose(.mac,0)
    simulated = baseline
    await model.apply()
    precondition(model.current == baseline && commands.count == 2 && model.notice != nil)
    print("Command, validation, permission, stale read and save checks passed")
    model.reader = Profile.read
    model.writer = { _, _ in fatalError("Test cannot request authorization") }
    if #available(macOS 26.0, *) {
        guard let glass = delegate.surface.clip.subviews.first as? NSGlassEffectView else { fatalError("No Liquid Glass surface") }
        precondition(glass.contentView === delegate.surface.host && glass.style == .regular && glass.tintColor == nil)
        precondition(!delegate.surface.isOpaque && delegate.surface.backgroundColor == .clear)
    }
    precondition(DisplaySleep.executable.path == "/usr/bin/pmset" && DisplaySleep.arguments == ["displaysleepnow"])
    delegate.displayCommand = { false }
    Task {
        try? await Task.sleep(nanoseconds:450_000_000)
        delegate.status.button?.performClick(nil)
        try? await Task.sleep(nanoseconds:350_000_000)
        guard delegate.surface.isVisible else { fatalError("Panel not visible") }
        let view = delegate.surface.host
        precondition(delegate.surface.screen?.visibleFrame.contains(delegate.surface.frame) == true)
        precondition(delegate.surface.frame.width == Panel.width(model.strings.language))
        @MainActor func capture(_ name:String) {
            view.layoutSubtreeIfNeeded()
            let clip = delegate.surface.clip
            precondition(clip.layer?.masksToBounds == true && clip.layer?.cornerRadius == Surface.radius)
            precondition(clip.layer?.cornerCurve == .continuous && clip.layer?.maskedCorners.rawValue == 15)
            precondition(clip.bounds.size == view.bounds.size && clip.bounds.size == delegate.surface.frame.size)
            precondition(clip.subviews.first?.frame == clip.bounds)
            print(name,view.bounds,view.fittingSize,"4 rounded corners verified")
            // Layout-only snapshot: offscreen rendering of the actual controls.
            // The composited Liquid Glass layer is provided by WindowServer on screen.
            let preview = NSHostingView(rootView:Panel(model:model))
            preview.frame = view.bounds
            let canvas = NSWindow(contentRect:view.bounds,styleMask:.borderless,backing:.buffered,defer:false)
            canvas.appearance = view.window?.appearance
            canvas.contentView = preview
            preview.layoutSubtreeIfNeeded()
            guard let rep = preview.bitmapImageRepForCachingDisplay(in:preview.bounds) else { fatalError() }
            preview.cacheDisplay(in:preview.bounds,to:rep)
            let pixels = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:rep.pixelsWide,pixelsHigh:rep.pixelsHigh,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:pixels)!
            let rect = NSRect(x:0,y:0,width:rep.pixelsWide,height:rep.pixelsHigh)
            NSColor(white:name.hasPrefix("custom") ? 0.17 : 0.95,alpha:1).setFill()
            NSBezierPath(roundedRect:rect,xRadius:46,yRadius:46).fill()
            let foreground = NSImage(size:rep.size)
            foreground.addRepresentation(rep)
            foreground.draw(in:rect,from:.zero,operation:.sourceOver,fraction:1)
            NSGraphicsContext.restoreGraphicsState()
            try! pixels.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:name+".png"))
        }
        view.window?.appearance = NSAppearance(named:.aqua)
        try? await Task.sleep(nanoseconds:150_000_000)
        capture("normal")
        let originalFrame = delegate.surface.frame
        model.setHolding(true)
        try? await Task.sleep(for:.milliseconds(200))
        precondition(model.isHolding && delegate.surface.frame == originalFrame)
        precondition(delegate.status.button?.toolTip?.contains(model.strings[.holdDisplay]) == true)
        capture("holding")
        model.setHolding(false)
        let originalLanguage = model.language
        let originalShowTimes = model.showTimes
        model.showTimes = true
        model.choose(.display,nil)
        model.inputs[.display] = "1439"
        model.choose(.mac,0)
        model.notice = .cancelled
        for language in AppLanguage.allCases {
            model.language = language
            precondition(Model().language == language)
            precondition(model.inputs[.display] == "1439" && model.draft.mac == 0 && model.notice == .cancelled)
            precondition(delegate.status.button?.title == " " + Strings(language).summary(live.times.limitingDisplay,short:true))
            // Wait for AppKit to finish resizing after a language change.
            for _ in 0..<50 {
                try? await Task.sleep(for:.milliseconds(20))
                if view.bounds.width == Panel.width(language) && view.fittingSize == view.bounds.size { break }
            }
            precondition(view.bounds.width == Panel.width(language))
            capture("panel-" + language.rawValue)
            let frame = delegate.surface.frame
            for notice: StringKey? in [.unavailable, .holdFailed, nil, .cancelled] {
                model.notice = notice
                try? await Task.sleep(nanoseconds:60_000_000)
                precondition(delegate.surface.frame == frame && view.fittingSize == frame.size,
                             "Message resized the panel for \(language): \(frame) -> \(delegate.surface.frame)")
            }
        }
        model.language = nil
        precondition(Model().language == nil && model.strings.language == .preferred())
        model.language = originalLanguage
        model.showTimes = originalShowTimes
        model.load(live)
        model.choose(.mac,45)
        model.startListing()
        try? await Task.sleep(nanoseconds:500_000_000)
        guard let entries = model.entries else { fatalError("Failed to read power assertions") }
        precondition(!entries.contains { $0.owner.system && $0.owner.name == model.strings[.powerService] })
        for e in entries { print(e.owner.name,e.scope,e.reason,e.duration(Date())) }
        capture("blockers")
        if ProcessInfo.processInfo.environment["SLEEPBAR_VERIFY_REFRESH"] == "1" {
            let demo = Process()
            demo.executableURL = URL(fileURLWithPath:"/usr/bin/caffeinate")
            demo.arguments = ["-i","-t","4"]
            try! demo.run()
            let target = "PID " + String(demo.processIdentifier)
            for _ in 0..<40 {
                if model.entries?.contains(where:{ $0.details.contains(target) }) == true { break }
                try? await Task.sleep(nanoseconds:100_000_000)
            }
            precondition(model.entries?.contains { $0.details.contains(target) } == true)
            for _ in 0..<90 {
                if !demo.isRunning, model.entries?.contains(where:{ $0.details.contains(target) }) == false { break }
                try? await Task.sleep(nanoseconds:100_000_000)
            }
            precondition(!demo.isRunning)
            precondition(model.entries?.contains { $0.details.contains(target) } == false)
            print("Live caffeinate inserted and removed automatically")
        }
        precondition(view.bounds.height == view.fittingSize.height)
        model.stopListing()
        try? await Task.sleep(nanoseconds:200_000_000)
        precondition(!model.listing && model.entries == nil && model.draft.mac == 45)
        model.load(live)
        model.choose(.display,nil)
        model.inputs[.display] = "7"
        model.choose(.mac,nil)
        model.inputs[.mac] = "120"
        view.window?.appearance = NSAppearance(named:.darkAqua)
        try? await Task.sleep(nanoseconds:250_000_000)
        capture("custom")
        let editingFrame = delegate.surface.frame
        model.setHolding(true)
        model.inputs[.display] = "125"
        try? await Task.sleep(nanoseconds:220_000_000)
        precondition(delegate.surface.frame == editingFrame)
        capture("custom-limit")
        model.inputs[.display] = "1441"
        try? await Task.sleep(nanoseconds:220_000_000)
        precondition(delegate.surface.frame == editingFrame)
        model.inputs[.display] = "7"
        try? await Task.sleep(nanoseconds:100_000_000)
        precondition(delegate.surface.frame == editingFrame)
        print("Stable panel verified with localized notices, display limit, invalid and valid input", editingFrame)
        model.sleepNow()
        precondition(!model.isHolding)
        try? await Task.sleep(nanoseconds:300_000_000)
        print("failed action", delegate.surface.isVisible,model.notice?.rawValue ?? "-", delegate.surface.isKeyWindow)
        precondition(delegate.surface.isVisible && model.notice != nil)
        delegate.displayCommand = { true }
        model.sleepNow()
        try? await Task.sleep(nanoseconds:200_000_000)
        print("success action", delegate.surface.isVisible, Profile.read() == live)
        precondition(!delegate.surface.isVisible && Profile.read() == live)
        print("Display sleep action verified with stub, timer values unchanged.")
        NSApp.terminate(nil)
    }
}

@MainActor private func checkDisplayHold() async {
    let model = Model()
    let live = Profile.read()
    model.load(live)
    model.manageAccess = { _,_ in fatalError("Temporary hold requested authorization") }
    model.writer = { _,_ in fatalError("Temporary hold attempted to write timers") }
    func activeCount() -> Int {
        SleepRequest.read()!.filter {
            $0.pid == getpid() && $0.scope == .screen && $0.name == DisplayHold.name
        }.count
    }
    precondition(!model.isHolding && activeCount() == 0)
    model.setHolding(true)
    precondition(model.isHolding && activeCount() == 1)
    model.setHolding(true)
    model.load(live)
    try? await Task.sleep(for:.milliseconds(1100))
    precondition(model.isHolding && activeCount() == 1)
    model.setHolding(false)
    precondition(!model.isHolding && activeCount() == 0)
    model.setHolding(true)
    model.onDisplaySleep = { precondition(activeCount() == 0) }
    model.sleepNow()
    precondition(!model.isHolding && activeCount() == 0 && Profile.read() == live)
    print("Live display hold, reload, manual release and display-off cleanup verified")
}

@MainActor private func checkDisplayLimit() async {
    let model = Model()
    var profile = Profile(source:.battery,times:Times(display:15,mac:30))
    var commands = [[String]]()
    model.reader = { profile }
    model.isApproved = { true }
    model.writer = { baseline, times in
        precondition(baseline == profile && !times.sleepsFirst)
        commands.append(baseline.arguments(to:times)!)
        profile = Profile(source:baseline.source,times:times)
        return .applied
    }
    model.load(profile)
    model.choose(.mac,nil)
    model.inputs[.mac] = "3"
    precondition(model.desired == Times(display:3,mac:3))
    model.inputs[.mac] = "30"
    precondition(model.finishEditing(.mac) && !model.canSave && model.draft.display == 15)
    model.choose(.mac,10)
    precondition(model.draft == Times(display:10,mac:10))
    precondition(model.canChoose(.display,10) && !model.canChoose(.display,15))
    precondition(!model.canChoose(.display,0) && model.canChoose(.mac,0))
    model.choose(.display,nil)
    model.inputs[.display] = "20"
    precondition(model.finishEditing(.display) && model.draft == Times(display:10,mac:10))
    model.choose(.mac,0)
    precondition(model.canChoose(.display,0) && model.draft.display == 10)
    model.choose(.display,0)
    precondition(model.desired == Times(display:0,mac:0))
    model.choose(.mac,5)
    precondition(model.draft == Times(display:5,mac:5))
    model.inputs[.display] = "14"
    model.choose(.mac,7)
    precondition(model.inputs[.display] == "7" && commands.isEmpty)
    model.inputs[.display] = "1440"
    model.inputs[.mac] = "12"
    await model.apply()
    precondition(model.success && commands == [["-b","displaysleep","12","sleep","12"]])
    model.inputs[.display] = "13"
    precondition(!model.canSave)

    // Old settings from outside the app remain untouched until Apply.
    profile = Profile(source:.ac,times:Times(display:0,mac:8))
    model.load(profile)
    precondition(model.current == profile && model.draft == Times(display:8,mac:8))
    precondition(model.canSave && commands.count == 1)
    await model.apply()
    precondition(model.success && commands.last == ["-c","displaysleep","8"])
    print("Display limit verified for presets, typing, Never, direct Apply and existing settings")
}

private final class MockTimer: NSObject, TimerProtocol {
    func apply(_ source: String, previousDisplay: Int, previousMac: Int,
               display: Int, mac: Int, reply: @escaping (Int) -> Void) {
        let result = TimerService.apply(source:source, previous:.init(display:previousDisplay,mac:previousMac),
            desired:.init(display:display,mac:mac),
            read:{ Profile(source:.ac,times:.init(display:15,mac:0)) },
            write:{ $0 == ["-c","displaysleep","10","sleep","90"] })
        reply(result.rawValue)
    }
}

@MainActor private func checkAccess(_ baseline: Profile) async {
    let hash = HelperAccess.identity!
    precondition(!TimerService.validHash(String(repeating:"X",count:40)))
    let desired = Times(display:10,mac:90)
    for (uid,token) in [(getuid(),hash), (getuid()+1,hash), (getuid(),String(repeating:"0",count:40))] {
        let listener = NSXPCListener.anonymous()
        let delegate = TimerListener(uid:uid,service:MockTimer())
        delegate.start(listener,hash:token)
        let client = TimerClient(connection:NSXPCConnection(listenerEndpoint:listener.endpoint))
        let result = await client.save(baseline,desired)
        withExtendedLifetime(delegate) { listener.invalidate() }
        precondition(result == (uid == getuid() && token == hash ? .applied : .unavailable))
    }
    for (source, times) in [("-a",desired),("-b;echo",desired),("-c",Times(display:-1,mac:5)),
                           ("-c",Times(display:6,mac:5)),("-c",Times(display:0,mac:5)),
                           ("-c",Times(display:1,mac:1441)),("-c",baseline.times)] {
        let result = TimerService.apply(source:source,previous:baseline.times,desired:times,
                                        read:{ baseline },write:{ _ in fatalError() })
        precondition(result == .rejected)
    }
    let stale = TimerService.apply(source:"-c",previous:baseline.times,desired:desired,
                                   read:{ nil },write:{ _ in fatalError() })
    precondition(stale == .stale)
    print("XPC accepted the correct client and rejected other signatures and users")
    let file = Bundle.main.url(forAuxiliaryExecutable:"SleepBarTimers")!
    let installation = HelperAccess.installation(file:file)!
    // Exercise the real staging, validation and removal logic in a private directory.
    // Use relative mock destinations, stub launchctl and never elevate this process.
    let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try! FileManager.default.createDirectory(at:temp,withIntermediateDirectories:false)
    defer { try? FileManager.default.removeItem(at:temp) }
    func simulate(_ command: String) -> Bool {
        let preview = command.replacingOccurrences(of:"/Library/PrivilegedHelperTools",with:"./Tools")
            .replacingOccurrences(of:"/Library/LaunchDaemons",with:"./Daemons")
            .replacingOccurrences(of:"/bin/launchctl",with:"/usr/bin/true")
            .replacingOccurrences(of:"0:755|",with:"\(getuid()):755|")
        precondition(!preview.contains("/Library/LaunchDaemons") && !preview.contains("/Library/PrivilegedHelperTools"))
        let shell = Process()
        shell.currentDirectoryURL = temp
        shell.executableURL = URL(fileURLWithPath:"/bin/sh")
        shell.arguments = ["-c",preview]
        try! shell.run()
        shell.waitUntilExit()
        return shell.terminationStatus == 0
    }
    let staged = temp.appendingPathComponent("Tools/" + TimerService.name)
    let config = temp.appendingPathComponent("Daemons/" + TimerService.name + ".plist")
    let invalid = temp.appendingPathComponent("bad ' copy")
    try! Data("invalid".utf8).write(to:invalid)
    precondition(!simulate(HelperAccess.installation(file:invalid)!))
    precondition(!FileManager.default.fileExists(atPath:staged.path))
    precondition(simulate(installation))
    precondition(FileManager.default.contentsEqual(atPath:file.path,andPath:staged.path))
    let plist = try! PropertyListSerialization.propertyList(from:Data(contentsOf:config),format:nil) as! [String:Any]
    precondition(Bundle.main.bundleIdentifier == TimerService.appID + ".UITest")
    precondition(plist["Label"] as? String == TimerService.name)
    precondition(plist["MachServices"] as? [String:Bool] == [TimerService.name:true])
    precondition(plist["AssociatedBundleIdentifiers"] as? [String] == [TimerService.appID])
    precondition(plist["ProgramArguments"] as? [String] == [TimerService.binary,String(getuid()),hash])
    precondition(simulate(HelperAccess.remove))
    precondition(!FileManager.default.fileExists(atPath:config.path) && !FileManager.default.fileExists(atPath:staged.path))
    print("Staging, digest rejection, client binding and removal verified without privileges")
    for language in AppLanguage.allCases {
        let strings = Strings(language)
        for (command, prompt) in [(installation,strings[.installPrompt]),(HelperAccess.remove,strings[.removePrompt])] {
            var error: NSDictionary?
            let script = HelperAccess.script(command,prompt:prompt)
            precondition(script?.compileAndReturnError(&error) == true)
        }
    }
    let syntax = Process()
    syntax.executableURL = URL(fileURLWithPath:"/bin/sh")
    syntax.arguments = ["-n","-c",installation + "\n" + HelperAccess.remove]
    try! syntax.run()
    syntax.waitUntilExit()
    precondition(syntax.terminationStatus == 0)
    print("All installation and removal scripts compile without requesting administrator access")
}
