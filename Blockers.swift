import AppKit
import IOKit.pwr_mgt

enum SleepScope: Hashable, Sendable {
    case mac, screen
    var label: StringKey { self == .mac ? .preventsSleep : .preventsScreen }

    init?(_ kind: String) {
        switch kind {
        case "PreventUserIdleSystemSleep", "PreventSystemSleep", "NoIdleSleep", "NoSystemSleep": self = .mac
        case "PreventUserIdleDisplaySleep", "NoDisplaySleep": self = .screen
        default: return nil
        }
    }
}

struct SleepRequest: Sendable {
    let pid: pid_t
    let client: pid_t
    let process: String
    let scope: SleepScope
    let name: String
    let resources: [String]
    let since: Date?
    let human: String?

    init?(_ data: [String:Any], owner: pid_t) {
        guard let kind = data["AssertType"] as? String,
              let category = SleepScope(kind),
              (data["AssertLevel"] as? NSNumber)?.intValue != 0 else { return nil }
        pid = owner
        let target = (data["AssertionOnBehalfOfPID"] as? NSNumber)?.int32Value ?? 0
        client = target > 0 ? target : owner
        scope = category
        process = data["Process Name"] as? String ?? "PID \(owner)"
        name = data["AssertName"] as? String ?? ""
        resources = data["ResourcesUsed"] as? [String] ?? []
        since = data["AssertStartWhen"] as? Date
        human = data["HumanReadableReason"] as? String
    }

    func reason(_ strings: Strings) -> String {
        if name == DisplayHold.name { return strings[.holdDisplay] }
        let text = name.lowercased()
        let recording = resources.contains("audio-in")
        let playing = resources.contains("audio-out")
        if recording && playing { return strings[.audioBoth] }
        if recording { return strings[.audioIn] }
        if playing { return strings[.audioOut] }
        if text.contains("computer use interaction") { return strings[.interaction] }
        if text.contains("media playback") || text.contains("htmlmediaelement") || text.contains("video playback") { return strings[.media] }
        if text.contains("prevent sleep while display is on") { return strings[.displayOn] }
        if text.contains("handoff") { return strings[.handoff] }
        if text.contains("address book source sync") { return strings[.contacts] }
        if process == "coreaudiod" { return strings[.audio] }
        if process == "caffeinate" { return strings[.command] }
        if text.contains("backup") || process == "backupd" { return strings[.backup] }
        if text.contains("airplay") { return strings[.airplay] }
        if text.contains("airdrop") { return strings[.airdrop] }
        if text.contains("screen sharing") { return strings[.sharing] }
        if text.contains("download") { return strings[.download] }
        if text.contains("web lock") || text.contains("wakelock") || text.contains("wake lock") { return strings[.web] }
        if let human, !human.isEmpty { return human }
        if !name.isEmpty && name.count <= 70 && !name.hasPrefix("com.") && !name.contains("app<") && !name.hasPrefix("0x") { return name }
        return scope == .screen ? strings[.keepScreen] : strings[.keepAwake]
    }
    static func read() -> [SleepRequest]? {
        var out: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&out) == kIOReturnSuccess,
              let records = out?.takeRetainedValue() as? [NSNumber:[[String:Any]]] else { return nil }
        return records.flatMap { owner, values in
            values.compactMap { SleepRequest($0,owner:owner.int32Value) }
        }
    }
}

struct SleepOwner: Hashable {
    let name: String
    let bundle: URL?
    let system: Bool
    static func executable(_ pid:pid_t) -> String? {
        var bytes = [UInt8](repeating:0,count:4096)
        let n = proc_pidpath(pid,&bytes,UInt32(bytes.count))
        guard n > 0 else { return nil }
        return String(decoding:bytes.prefix(Int(n)).prefix(while:{$0 != 0}),as:UTF8.self)
    }
    @MainActor static func identify(_ r:SleepRequest, applications:[NSRunningApplication], strings:Strings) -> SleepOwner {
        let app = NSRunningApplication(processIdentifier:r.client)
        let path = executable(r.client)
        let helper = (app?.bundleIdentifier ?? "").hasPrefix("com.apple.WebKit.")
        if helper || r.process == "runningboardd" {
            // WebKit and RunningBoard hold assertions on behalf of other apps.
            if let owner = applications.first(where:{ candidate in
                guard let id = candidate.bundleIdentifier else { return false }
                return r.name.contains("application." + id + ".") || r.name.contains("application." + id + "(")
            }), let name = owner.localizedName {
                return SleepOwner(name:name,bundle:owner.bundleURL,system:false)
            }
            if helper, let label = app?.localizedName,
               let owner = applications.sorted(by:{ ($0.localizedName?.count ?? 0) > ($1.localizedName?.count ?? 0) }).first(where:{ candidate in
                    guard let name = candidate.localizedName, name.count > 1 else {return false}
                    return label.hasPrefix(name+" ") || label.hasPrefix("“"+name+"”") || label.hasPrefix("\""+name+"\"")
               }), let name = owner.localizedName {
                return SleepOwner(name:name,bundle:owner.bundleURL,system:false)
            }
        }
        if let path, let end = path.range(of:".app/") {
            let root = URL(fileURLWithPath:String(path[..<end.upperBound])).standardizedFileURL
            let parent = applications.first { $0.bundleURL?.standardizedFileURL == root }
            let name = parent?.localizedName ?? root.deletingPathExtension().lastPathComponent
            return SleepOwner(name:name,bundle:root,system:false)
        }
        if let app, app.activationPolicy == .regular, let name = app.localizedName {
            return SleepOwner(name:name,bundle:app.bundleURL,system:false)
        }
        let binary = path.map{URL(fileURLWithPath:$0).lastPathComponent} ?? (r.client == r.pid ? r.process : "PID \(r.client)")
        let known: [String:StringKey] = ["powerd":.powerService,"sharingd":.sharingService,"coreaudiod":.audioService,
                     "runningboardd":.appService,"AddressBookSourceSync":.contactsService,"backupd":.timeMachine]
        let system = known[binary] != nil || path?.hasPrefix("/System/") == true || path?.hasPrefix("/usr/libexec/") == true
        return SleepOwner(name:known[binary].map { strings[$0] } ?? app?.localizedName ?? binary,bundle:nil,system:system)
    }
}

struct SleepEntry: Identifiable {
    let owner: SleepOwner
    let scope: SleepScope
    let reason: String
    let since: Date?
    let details: String
    struct Key: Hashable { let owner:SleepOwner; let scope:SleepScope; let reason:String }
    var id: Key { Key(owner:owner,scope:scope,reason:reason) }
    func duration(_ now: Date) -> String {
        guard let since else { return "—" }
        let t = max(0,Int(now.timeIntervalSince(since)))
        return String(format:"%02d:%02d:%02d",t/3600,t/60%60,t%60)
    }
    @MainActor static func entries(_ records: [SleepRequest], strings: Strings) -> [SleepEntry] {
        // Keep requests that powerd holds on behalf of an app.
        let requests = records.filter { $0.process != "powerd" || $0.client != $0.pid }
        guard !requests.isEmpty else { return [] }
        let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
        var identity = [pid_t:SleepOwner]()
        for r in requests.sorted(by:{ $0.name.count > $1.name.count }) where identity[r.client] == nil {
            identity[r.client] = .identify(r,applications:apps,strings:strings)
        }
        let grouped = Dictionary(grouping:requests) { r in
            Key(owner:identity[r.client]!,scope:r.scope,reason:r.reason(strings))
        }
        return grouped.map { key, members in
            let meta = Set(members.map { r in
                r.client == r.pid ? "\(r.process) · PID \(r.pid)" : "PID \(r.client) · " + strings.format(.heldBy,r.process)
            }).sorted().joined(separator:"\n")
            let note = members.count > 1 ? "\n" + strings.format(.grouped,String(members.count)) : ""
            return SleepEntry(owner:key.owner,scope:key.scope,reason:key.reason,
                              since:members.compactMap(\.since).min(),details:meta + note)
        }.sorted { a,b in
            if a.owner.system != b.owner.system { return !a.owner.system }
            if a.owner.name != b.owner.name { return a.owner.name.localizedStandardCompare(b.owner.name) == .orderedAscending }
            if a.scope != b.scope { return a.scope == .mac }
            return a.reason < b.reason
        }
    }
}
