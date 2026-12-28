import Foundation
import SystemConfiguration

@main
final class TimerHelper: NSObject, TimerProtocol {
    let uid: uid_t
    private let lock = NSLock()

    init(uid: uid_t) { self.uid = uid }

    static func main() {
        let args = CommandLine.arguments
        guard geteuid() == 0, args.count == 3, let uid = uid_t(args[1]), uid > 0,
              TimerService.validHash(args[2]) else { exit(1) }
        let server = TimerListener(uid:uid,service:TimerHelper(uid:uid))
        let listener = NSXPCListener(machServiceName:TimerService.name)
        server.start(listener,hash:args[2])
        withExtendedLifetime((listener,server)) { dispatchMain() }
    }

    func apply(_ source: String, previousDisplay: Int, previousMac: Int,
               display: Int, mac: Int, reply: @escaping (Int) -> Void) {
        lock.lock()
        defer { lock.unlock() }
        var active: uid_t = 0
        guard SCDynamicStoreCopyConsoleUser(nil,&active,nil) != nil, active == uid else {
            reply(TimerService.Result.rejected.rawValue)
            return
        }
        let result = TimerService.apply(source:source,
            previous:Times(display:previousDisplay,mac:previousMac),
            desired:Times(display:display,mac:mac),read:Profile.read) { arguments in
                let process = Process()
                process.executableURL = URL(fileURLWithPath:"/usr/bin/pmset")
                process.arguments = arguments
                process.environment = ["PATH":"/usr/bin:/bin:/usr/sbin:/sbin"]
                process.standardInput = FileHandle.nullDevice
                process.standardOutput = FileHandle.nullDevice
                process.standardError = FileHandle.nullDevice
                do { try process.run() } catch { return false }
                process.waitUntilExit()
                return process.terminationStatus == 0
            }
        reply(result.rawValue)
    }
}
