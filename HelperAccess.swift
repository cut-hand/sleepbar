import Foundation
import Security

enum HelperAccess {
    static let identity: String? = {
        var me: SecCode?
        var code: SecStaticCode?
        var info: CFDictionary?
        guard SecCodeCopySelf([], &me) == errSecSuccess, let me,
              SecCodeCopyStaticCode(me, [], &code) == errSecSuccess, let code,
              SecCodeCopySigningInformation(code, [], &info) == errSecSuccess, let info,
              let data = (info as NSDictionary)[kSecCodeInfoUnique] as? Data else { return nil }
        let hash = data.map { String(format:"%02x",$0) }.joined()
        guard TimerService.validHash(hash) else { return nil }
        var requirement: SecRequirement?
        guard SecRequirementCreateWithString("cdhash H\"\(hash)\"" as CFString, [], &requirement) == errSecSuccess,
              let requirement, SecCodeCheckValidity(me, [], requirement) == errSecSuccess else { return nil }
        return hash
    }()

    static var installed: Bool { FileManager.default.fileExists(atPath:TimerService.plist) }

    static var approved: Bool {
        guard let identity, let data = try? Data(contentsOf:URL(fileURLWithPath:TimerService.plist)),
              let info = try? PropertyListSerialization.propertyList(from:data,format:nil) as? [String:Any],
              let args = info["ProgramArguments"] as? [String] else { return false }
        return args == [TimerService.binary, String(getuid()), identity]
            && FileManager.default.isExecutableFile(atPath:TimerService.binary)
    }

    static func configuration(uid: uid_t, hash: String) throws -> Data {
        let plist: [String:Any] = [
            "Label": TimerService.name,
            "ProgramArguments": [TimerService.binary,String(uid),hash],
            "MachServices": [TimerService.name:true],
            "AssociatedBundleIdentifiers": [TimerService.appID],
            "ProcessType": "Background"
        ]
        return try PropertyListSerialization.data(fromPropertyList:plist, format:.xml, options:0)
    }

    static func quote(_ text: String) -> String {
        "'" + text.replacingOccurrences(of:"'",with:"'\\''") + "'"
    }

    private static let stop = """
    if /bin/launchctl print system/\(TimerService.name) >/dev/null 2>&1; then
        /bin/launchctl bootout system/\(TimerService.name)
    fi
    """

    static let remove = """
    set -eu
    \(stop)
    /bin/rm -f \(TimerService.plist) \(TimerService.binary)
    """

    static func installation(file: URL) -> String? {
        guard let hash = identity, getuid() > 0,
              let data = try? configuration(uid:getuid(),hash:hash) else { return nil }
        // Verify the staged copy against the digest compiled into the client.
        return """
        set -eu
        umask 022
        for dir in /Library/LaunchDaemons /Library/PrivilegedHelperTools; do
            /bin/mkdir -p "$dir"
            test ! -L "$dir"
            case "$(/usr/bin/stat -f '%u:%Lp' "$dir")" in
                0:755|0:750|0:711|0:700) ;;
                *) exit 1 ;;
            esac
        done
        work=$(/usr/bin/mktemp -d /Library/PrivilegedHelperTools/.SleepBar.XXXXXXXX)
        trap '/bin/rm -f "$work/helper" "$work/service"; /bin/rmdir "$work"' EXIT
        /bin/cat \(quote(file.path)) > "$work/helper"
        digest=$(/usr/bin/openssl dgst -sha256 -r "$work/helper" | /usr/bin/cut -d " " -f 1)
        test "$digest" = "\(helperDigest)"
        /bin/chmod 755 "$work/helper"
        /usr/bin/codesign --verify --strict --all-architectures "$work/helper"
        /bin/echo '\(data.base64EncodedString())' | /usr/bin/base64 -D > "$work/service"
        /usr/bin/plutil -lint "$work/service"
        \(stop)
        /bin/mv -f "$work/helper" \(TimerService.binary)
        /bin/mv -f "$work/service" \(TimerService.plist)
        /bin/launchctl bootstrap system \(TimerService.plist)
        """
    }

    @MainActor static func script(_ command: String, prompt: String) -> NSAppleScript? {
        func literal(_ text: String) -> String {
            let escaped = text.replacingOccurrences(of:"\\",with:"\\\\")
                .replacingOccurrences(of:"\"",with:"\\\"").replacingOccurrences(of:"\n",with:"\\n")
                .replacingOccurrences(of:"\r",with:"\\r")
            return "\"" + escaped + "\""
        }
        return NSAppleScript(source:"do shell script \(literal(command)) with prompt \(literal(prompt)) with administrator privileges")
    }

    @MainActor static func manage(remove: Bool, strings: Strings) -> Outcome {
        if remove { return authorize(Self.remove, prompt:strings[.removePrompt], removing:true) }
        guard let source = Bundle.main.url(forAuxiliaryExecutable:"SleepBarTimers") else { return .failed }
        // The elevated process need not access the user's Desktop or Documents.
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let file = folder.appendingPathComponent("SleepBarTimers")
        do {
            try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:false,
                                                    attributes:[.posixPermissions:0o700])
            defer { try? FileManager.default.removeItem(at:folder) }
            try Data(contentsOf:source).write(to:file,options:.withoutOverwriting)
            guard let command = installation(file:file) else { return .failed }
            return authorize(command,prompt:strings[.installPrompt],removing:false)
        } catch { return .failed }
    }

    @MainActor private static func authorize(_ command: String, prompt: String, removing: Bool) -> Outcome {
        guard let script = script(command,prompt:prompt) else { return .failed }
        var error: NSDictionary?
        script.executeAndReturnError(&error)
        if let error {
            let code = (error[NSAppleScript.errorNumber] as? NSNumber)?.intValue
            return code == -128 || code == -60006 ? .cancelled : .failed
        }
        return (removing ? !installed : approved) ? .applied : .failed
    }
}

// An interrupted or denied request must never trigger a second password prompt.
@MainActor final class TimerClient {
    private let connection: NSXPCConnection
    private var pending: CheckedContinuation<Outcome,Never>?

    init(connection: NSXPCConnection = NSXPCConnection(machServiceName:TimerService.name,options:.privileged)) {
        self.connection = connection
    }

    private func finish(_ result: Outcome) {
        guard let pending else { return }
        self.pending = nil
        connection.invalidate()
        pending.resume(returning:result)
    }

    func save(_ baseline: Profile, _ desired: Times) async -> Outcome {
        await withCheckedContinuation { continuation in
            pending = continuation
            connection.remoteObjectInterface = NSXPCInterface(with:TimerProtocol.self)
            connection.invalidationHandler = { @Sendable [weak self] in Task { @MainActor in self?.finish(.unavailable) } }
            connection.resume()
            DispatchQueue.main.asyncAfter(deadline:.now()+10) { [weak self] in self?.finish(.unavailable) }
            guard let service = connection.remoteObjectProxyWithErrorHandler({ @Sendable _ in
                Task { @MainActor in self.finish(.unavailable) }
            }) as? TimerProtocol else { finish(.unavailable); return }
            service.apply(baseline.source.rawValue,previousDisplay:baseline.times.display,
                          previousMac:baseline.times.mac,display:desired.display,mac:desired.mac) { @Sendable raw in
                Task { @MainActor in
                    switch TimerService.Result(rawValue:raw) {
                    case .saved: self.finish(.applied)
                    case .stale: self.finish(.stale)
                    default: self.finish(.failed)
                    }
                }
            }
        }
    }
}
