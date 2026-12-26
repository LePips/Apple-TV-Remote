import Foundation
import SimulatorInput

// CoreSimulator discovery, connect and sends share one queue. This keeps presses
// ordered, even when a new connection is opened while a button is held.
final class SimulatorLink: @unchecked Sendable {
    private let queue = DispatchQueue(label: "local.tvremote.input", qos: .userInteractive)
    private var directory: String?
    private var devices = [TVSimulator]()
    private var input: TVInput?

    // Enqueue from the main actor before suspending. Otherwise a previous
    // attempt could be scheduled after a newer selection or disconnect.
    @MainActor func discover() async throws -> [Destination] {
        try await withCheckedThrowingContinuation { reply in
            queue.async { [self] in
                do {
                    if directory == nil { directory = try Self.developerDirectory() }
                    devices = try TVSimulator.running(withDeveloperDir: directory!)
                    let result = devices.map {
                        Destination(id: $0.identifier, name: $0.name, version: $0.version)
                    }
                    reply.resume(returning: result.sorted { $0.version.localizedStandardCompare($1.version) == .orderedDescending })
                } catch { reply.resume(throwing: error) }
            }
        }
    }

    private static func developerDirectory() throws -> String {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/xcode-select")
        process.arguments = ["-p"]
        process.standardOutput = output
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let path = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard process.terminationStatus == 0, !path.isEmpty else {
            throw NSError(domain: "TVRemote", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "Select Xcode in Xcode Settings → Locations → Command Line Tools."
            ])
        }
        return path
    }

    @MainActor func connect(id: String) async throws -> Bool {
        try await withCheckedThrowingContinuation { reply in
            queue.async { [self] in
                closeInput()
                guard let device = devices.first(where: { $0.identifier == id }) else {
                    reply.resume(throwing: CocoaError(.fileNoSuchFile))
                    return
                }
                do {
                    let channel = try TVInput(simulator: device)
                    input = channel
                    reply.resume(returning: channel.hasTrackpad)
                } catch { reply.resume(throwing: error) }
            }
        }
    }

    private func closeInput() {
        input?.close()
        input = nil
    }

    func disconnect() {
        queue.async { [self] in closeInput() }
    }

    // Only used at termination. Normal disconnections never block the UI.
    func finishPendingSends() {
        let drained = DispatchSemaphore(value: 0)
        queue.async { drained.signal() }
        _ = drained.wait(timeout: .now() + .milliseconds(300))
    }

    enum Event: Sendable {
        case press(RemoteButton, Bool)
        case contact(TVContact, CGPoint)
    }

    func send(_ event: Event, failure: @escaping @MainActor @Sendable (String) -> Void) {
        queue.async { [self] in
            guard let input else { return }
            do {
                switch event {
                case .press(let button, let down):
                    try input.sendUsage(button.hid.usage, page: button.hid.page, down: down)
                case .contact(let phase, let point):
                    try input.touch(phase, at: point)
                }
            } catch {
                // Leave the channel open for Remote.releaseAll() to send any
                // outstanding key-ups before disconnecting on the same queue.
                let reason = error.localizedDescription
                Task { @MainActor in failure(reason) }
            }
        }
    }
}
