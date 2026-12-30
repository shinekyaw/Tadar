import Foundation
import Darwin

/// Manages the local `outline-bridge` Go process (powered by official `golang.getoutline.org/sdk`
/// and `github.com/OutlineFoundation/go-tun2socks`).
///
/// - For `pac` mode: communicates directly over stdin/stdout (no admin privileges needed).
/// - For `utun` mode: launches a privileged helper instance bound to a Unix domain socket
///   via macOS Authorization (`osascript ... with administrator privileges`) only when connecting.
@MainActor
final class OutlineBridgeClient: VPNBackend {
    var onStatusUpdate: ((BridgeStatusSnapshot) -> Void)?
    var onLog: ((LogEntry) -> Void)?

    private var process: Process?
    private var inputHandle: FileHandle?
    private var outputHandle: FileHandle?
    private var activeSocketFD: Int32 = -1
    private var activeSocketPath: String?
    private var isPrivilegedSession = false

    private var readBuffer = Data()
    private var pending: [String: CheckedContinuation<[String: Any], Error>] = [:]
    private var nextID = 1
    private var isTearingDown = false

    private let bridgeBinaryPath: String

    init() {
        self.bridgeBinaryPath = Self.locateBridgeBinary()
    }

    var binaryPath: String { bridgeBinaryPath }

    static func locateBridgeBinary() -> String {
        let fm = FileManager.default
        // 1. Embedded inside .app bundle (`Contents/Helpers/outline-bridge` or `Contents/Resources/outline-bridge`).
        if let bundleHelpers = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/outline-bridge").path as String?,
           fm.isExecutableFile(atPath: bundleHelpers) {
            return bundleHelpers
        }
        if let resPath = Bundle.main.resourceURL?.appendingPathComponent("outline-bridge").path,
           fm.isExecutableFile(atPath: resPath) {
            return resPath
        }
        // 2. Sibling `bridge/bin/outline-bridge` during local `swift run` development.
        let cwdPath = URL(fileURLWithPath: fm.currentDirectoryPath)
            .appendingPathComponent("bridge/bin/outline-bridge").path
        if fm.isExecutableFile(atPath: cwdPath) {
            return cwdPath
        }
        // 3. Relative to executable directory (`.build/debug/OutlineCraft`).
        let execURL = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath()
        let repoCandidate = execURL.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("bridge/bin/outline-bridge").path
        if fm.isExecutableFile(atPath: repoCandidate) {
            return repoCandidate
        }
        return cwdPath
    }

    // MARK: - Lifecycle

    private func ensureStdioBridge() throws {
        if let proc = process, proc.isRunning, !isPrivilegedSession {
            return
        }
        teardownTransport()
        guard FileManager.default.isExecutableFile(atPath: bridgeBinaryPath) else {
            throw BridgeError.binaryNotFound(bridgeBinaryPath)
        }

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: bridgeBinaryPath)
        let inPipe = Pipe()
        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardInput = inPipe
        proc.standardOutput = outPipe
        proc.standardError = errPipe

        outPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else {
                handle.readabilityHandler = nil
                return
            }
            Task { @MainActor [weak self] in
                self?.consumeIncoming(data)
            }
        }
        errPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty, let text = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
                return
            }
            Task { @MainActor [weak self] in
                self?.emitLog("warn", text)
            }
        }
        proc.terminationHandler = { [weak self, weak proc] _ in
            Task { @MainActor [weak self] in
                guard let self, self.process === proc else { return }
                self.handleProcessTerminated()
            }
        }

        try proc.run()
        self.process = proc
        self.inputHandle = inPipe.fileHandleForWriting
        self.outputHandle = outPipe.fileHandleForReading
        self.isPrivilegedSession = false
        emitLog("info", "Started Outline SDK bridge (stdio mode)")
    }

    private func ensurePrivilegedUtunBridge() async throws {
        if isPrivilegedSession && activeSocketFD >= 0 {
            return
        }
        teardownTransport()
        guard FileManager.default.isExecutableFile(atPath: bridgeBinaryPath) else {
            throw BridgeError.binaryNotFound(bridgeBinaryPath)
        }

        let sockPath = "/tmp/tadar-\(getpid())-\(Int.random(in: 1000...9999)).sock"
        let escapedBin = bridgeBinaryPath.replacingOccurrences(of: "'", with: "'\\''")
        let escapedSock = sockPath.replacingOccurrences(of: "'", with: "'\\''")
        let shellCmd = "nohup '\(escapedBin)' --socket='\(escapedSock)' >/dev/null 2>&1 &"
        let appleScript = "do shell script \"\(shellCmd.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\""))\" with administrator privileges"

        emitLog("info", "Requesting administrator permission to start utun split-tunnel helper...")
        try await runAppleScript(appleScript)

        // Wait up to 8 seconds for the privileged helper socket to appear.
        var connectedFD: Int32 = -1
        for _ in 0..<80 {
            if let fd = Self.connectUnixSocket(path: sockPath) {
                connectedFD = fd
                break
            }
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        guard connectedFD >= 0 else {
            throw BridgeError.remoteError("Privileged utun helper failed to start or permission was denied.")
        }

        self.activeSocketFD = connectedFD
        self.activeSocketPath = sockPath
        self.isPrivilegedSession = true

        let fh = FileHandle(fileDescriptor: connectedFD, closeOnDealloc: false)
        self.inputHandle = fh
        self.outputHandle = fh
        fh.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else {
                handle.readabilityHandler = nil
                Task { @MainActor [weak self] in
                    self?.handleProcessTerminated()
                }
                return
            }
            Task { @MainActor [weak self] in
                self?.consumeIncoming(data)
            }
        }
        emitLog("info", "Connected to privileged utun helper")
    }

    private func runAppleScript(_ source: String) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            DispatchQueue.global(qos: .userInitiated).async {
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
                proc.arguments = ["-e", source]
                let errPipe = Pipe()
                proc.standardError = errPipe
                do {
                    try proc.run()
                    proc.waitUntilExit()
                    if proc.terminationStatus == 0 {
                        cont.resume()
                    } else {
                        let msg = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?
                            .trimmingCharacters(in: .whitespacesAndNewlines) ?? "Administrator authorization cancelled."
                        cont.resume(throwing: BridgeError.remoteError(msg))
                    }
                } catch {
                    cont.resume(throwing: error)
                }
            }
        }
    }

    private static func connectUnixSocket(path: String) -> Int32? {
        guard FileManager.default.fileExists(atPath: path) else { return nil }
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }

        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let bytes = path.utf8CString
        guard bytes.count <= MemoryLayout.size(ofValue: addr.sun_path) else {
            close(fd)
            return nil
        }
        withUnsafeMutablePointer(to: &addr.sun_path) { ptr in
            ptr.withMemoryRebound(to: CChar.self, capacity: bytes.count) { dest in
                _ = bytes.withUnsafeBufferPointer { src in
                    memcpy(dest, src.baseAddress!, src.count)
                }
            }
        }
        let res = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        if res == 0 {
            return fd
        }
        close(fd)
        return nil
    }

    private func teardownTransport() {
        isTearingDown = true
        defer { isTearingDown = false }
        outputHandle?.readabilityHandler = nil
        if activeSocketFD >= 0 {
            close(activeSocketFD)
            activeSocketFD = -1
        } else {
            try? inputHandle?.close()
            try? outputHandle?.close()
        }
        inputHandle = nil
        outputHandle = nil
        let oldProcess = process
        process = nil
        if let oldProcess, oldProcess.isRunning {
            oldProcess.terminate()
        }
        activeSocketPath = nil
        isPrivilegedSession = false
        readBuffer.removeAll()

        let waiters = pending
        pending.removeAll()
        for (_, cont) in waiters {
            cont.resume(throwing: BridgeError.disconnected)
        }
    }

    private func handleProcessTerminated() {
        let unexpected = !isTearingDown
        let waiters = pending
        pending.removeAll()
        for (_, cont) in waiters {
            cont.resume(throwing: BridgeError.disconnected)
        }
        if isPrivilegedSession {
            activeSocketFD = -1
            isPrivilegedSession = false
        }
        if unexpected {
            emitLog("warn", "Outline bridge process terminated unexpectedly.")
            onStatusUpdate?(.empty)
        }
    }

    // MARK: - JSON-RPC Framing

    private func sendRPC(method: String, params: [String: Any] = [:]) async throws -> [String: Any] {
        let id = "\(nextID)"
        nextID += 1

        var payload: [String: Any] = [
            "id": id,
            "method": method
        ]
        if !params.isEmpty {
            payload["params"] = params
        }

        let data = try JSONSerialization.data(withJSONObject: payload)
        var line = data
        line.append(0x0A) // '\n'

        guard let fh = inputHandle else {
            throw BridgeError.disconnected
        }

        return try await withCheckedThrowingContinuation { cont in
            pending[id] = cont
            do {
                try fh.write(contentsOf: line)
            } catch {
                pending.removeValue(forKey: id)
                cont.resume(throwing: error)
            }
        }
    }

    private func consumeIncoming(_ chunk: Data) {
        readBuffer.append(chunk)
        while let newlineIdx = readBuffer.firstIndex(of: 0x0A) {
            let lineData = readBuffer.subdata(in: 0..<newlineIdx)
            readBuffer.removeSubrange(0...newlineIdx)
            guard !lineData.isEmpty,
                  let obj = (try? JSONSerialization.jsonObject(with: lineData)) as? [String: Any] else {
                continue
            }

            if let eventName = obj["event"] as? String {
                handleEvent(eventName, data: obj["data"])
                continue
            }

            if let id = obj["id"] as? String, let cont = pending.removeValue(forKey: id) {
                let ok = (obj["ok"] as? Bool) ?? false
                if ok {
                    cont.resume(returning: obj)
                } else {
                    let msg = (obj["error"] as? String) ?? "Unknown bridge error"
                    cont.resume(throwing: BridgeError.remoteError(msg))
                }
            }
        }
    }

    private func handleEvent(_ name: String, data: Any?) {
        switch name {
        case "state_changed", "stats":
            guard let dict = data as? [String: Any],
                  let snap = decode(BridgeStatusSnapshot.self, from: dict) else { return }
            onStatusUpdate?(snap)
        case "log":
            guard let dict = data as? [String: Any],
                  let msg = dict["message"] as? String else { return }
            let level = (dict["level"] as? String) ?? "info"
            emitLog(level, msg)
        default:
            break
        }
    }

    private func emitLog(_ level: String, _ message: String) {
        onLog?(LogEntry(timestamp: Date(), level: level, message: message))
    }

    private func decode<T: Decodable>(_ type: T.Type, from obj: Any) -> T? {
        guard let data = try? JSONSerialization.data(withJSONObject: obj) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    // MARK: - VPNBackend API

    func parseAccessKey(_ rawKey: String) async throws -> (ParsedKeyInfo, String) {
        try ensureStdioBridge()
        let resp = try await sendRPC(method: "parse_key", params: ["accessKey": rawKey])
        guard let result = resp["result"] as? [String: Any],
              let infoObj = result["info"],
              let info = decode(ParsedKeyInfo.self, from: infoObj) else {
            throw BridgeError.invalidResponse
        }
        let redacted = (result["rawKeyRedacted"] as? String) ?? ""
        return (info, redacted)
    }

    func connect(accessKey: String, domains: [DomainRule], mode: EngineMode, applySystemProxy: Bool) async throws -> BridgeStatusSnapshot {
        if mode == .utun {
            try await ensurePrivilegedUtunBridge()
        } else {
            try ensureStdioBridge()
        }

        let domainPayload: [[String: Any]] = domains.map {
            ["id": $0.id, "pattern": $0.pattern, "enabled": $0.enabled]
        }
        let resp = try await sendRPC(
            method: "connect",
            params: [
                "accessKey": accessKey,
                "domains": domainPayload,
                "mode": mode.rawValue,
                "applySystemRule": applySystemProxy
            ]
        )
        guard let result = resp["result"], let snap = decode(BridgeStatusSnapshot.self, from: result) else {
            throw BridgeError.invalidResponse
        }
        return snap
    }

    func disconnect() async {
        guard inputHandle != nil else { return }
        _ = try? await sendRPC(method: "disconnect")
        if isPrivilegedSession {
            _ = try? await sendRPC(method: "shutdown")
            teardownTransport()
        }
    }

    func updateDomains(_ domains: [DomainRule]) async throws {
        guard inputHandle != nil else { return }
        let domainPayload: [[String: Any]] = domains.map {
            ["id": $0.id, "pattern": $0.pattern, "enabled": $0.enabled]
        }
        _ = try await sendRPC(method: "update_domains", params: ["domains": domainPayload])
    }

    func testDomain(_ domain: String) async throws -> DomainTestResult {
        try ensureStdioBridge()
        let resp = try await sendRPC(method: "test_domain", params: ["domain": domain])
        guard let result = resp["result"] as? [String: Any] else {
            throw BridgeError.invalidResponse
        }
        return DomainTestResult(
            domain: (result["domain"] as? String) ?? domain,
            matched: (result["matched"] as? Bool) ?? false,
            matchedRule: (result["matchedRule"] as? String) ?? "",
            route: (result["route"] as? String) ?? "DIRECT"
        )
    }

    func resolveDomain(_ domain: String) async throws -> RemoteDNSResult {
        guard inputHandle != nil else {
            throw BridgeError.remoteError("Connect to a VPN server first to resolve via tunnel.")
        }
        let resp = try await sendRPC(method: "resolve_domain", params: ["domain": domain])
        guard let result = resp["result"] as? [String: Any] else {
            throw BridgeError.invalidResponse
        }
        return RemoteDNSResult(
            domain: (result["domain"] as? String) ?? domain,
            ipv4: (result["ipv4"] as? [String]) ?? [],
            ipv6: (result["ipv6"] as? [String]) ?? []
        )
    }

    func shutdown() async {
        if inputHandle != nil {
            _ = try? await sendRPC(method: "shutdown")
        }
        teardownTransport()
    }

    enum BridgeError: LocalizedError {
        case binaryNotFound(String)
        case disconnected
        case invalidResponse
        case remoteError(String)

        var errorDescription: String? {
            switch self {
            case .binaryNotFound(let path):
                return "Outline bridge binary not found at \(path). Build it with `cd bridge && go build -o bin/outline-bridge ./cmd/outline-bridge`."
            case .disconnected:
                return "Outline bridge disconnected unexpectedly."
            case .invalidResponse:
                return "Received an invalid response from the Outline bridge."
            case .remoteError(let msg):
                return msg
            }
        }
    }
}
