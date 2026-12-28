import Foundation

// The only message accepted by the privileged process. No command strings or paths.
@objc(SleepBarTimerProtocol) protocol TimerProtocol {
    func apply(_ source: String, previousDisplay: Int, previousMac: Int,
               display: Int, mac: Int, reply: @escaping (Int) -> Void)
}

enum TimerService {
    static let appID = "local.SleepBar"
    static let name = appID + ".Timers"
    static let binary = "/Library/PrivilegedHelperTools/" + name
    static let plist = "/Library/LaunchDaemons/" + name + ".plist"

    enum Result: Int { case saved, stale, rejected, failed }

    static func validHash(_ hash: String) -> Bool {
        hash.utf8.count == 40 && hash.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }

    static func apply(source: String, previous: Times, desired: Times,
                      read: () -> Profile?, write: ([String]) -> Bool) -> Result {
        guard let source = Source(rawValue:source),
              (0...1440).contains(desired.display), (0...1440).contains(desired.mac) else { return .rejected }
        let baseline = Profile(source:source,times:previous)
        guard let arguments = baseline.arguments(to:desired) else { return .rejected }
        guard read() == baseline else { return .stale }
        return write(arguments) ? .saved : .failed
    }
}

final class TimerListener: NSObject, NSXPCListenerDelegate {
    let uid: uid_t
    let service: TimerProtocol

    init(uid: uid_t, service: TimerProtocol) {
        self.uid = uid
        self.service = service
    }

    func start(_ listener: NSXPCListener, hash: String) {
        precondition(TimerService.validHash(hash))
        listener.setConnectionCodeSigningRequirement("cdhash H\"\(hash)\"")
        listener.delegate = self
        listener.resume()
    }

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        guard connection.effectiveUserIdentifier == uid else { return false }
        connection.exportedInterface = NSXPCInterface(with: TimerProtocol.self)
        connection.exportedObject = service
        connection.resume()
        return true
    }
}
