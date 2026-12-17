import Foundation
import Network

/// A tiny HTTP server on 127.0.0.1 that receives one POST per Claude Code hook event.
/// Only requests carrying the `X-Juggle` header are accepted: the hook script and the Chrome
/// extension send it, while a web page can't (browsers block custom headers to another origin unless the
/// server allows them, and this one never does).
final class HookServer {
    private var listener: NWListener
    private let port: UInt16
    private let onEvent: (Data, [String: String]) -> Void
    private let queue = DispatchQueue(label: "Juggle.HookServer")

    init(port: UInt16, onEvent: @escaping (Data, [String: String]) -> Void) throws {
        self.port = port
        listener = try Self.makeListener(port: port)
        self.onEvent = onEvent
    }

    private static func makeListener(port: UInt16) throws -> NWListener {
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        params.requiredLocalEndpoint = NWEndpoint.hostPort(
            host: NWEndpoint.Host("127.0.0.1"),
            port: NWEndpoint.Port(rawValue: port) ?? .any
        )
        return try NWListener(using: params)
    }

    func start() {
        listener.newConnectionHandler = { [weak self] connection in
            guard let self else { return }
            connection.start(queue: self.queue)
            self.receive(on: connection, buffer: Data())
        }
        listener.stateUpdateHandler = { [weak self] state in
            guard case .failed(let error) = state else { return }
            // (The port still held by a Juggle that is quitting, say: without the server no hook is heard,
            // so it tries again until it can listen.)
            NSLog("Juggle: server failed: \(error); trying again")
            self?.queue.asyncAfter(deadline: .now() + 2) { self?.restart() }
        }
        listener.start(queue: queue)
    }

    private func restart() {
        listener.cancel()
        guard let fresh = try? Self.makeListener(port: port) else {
            queue.asyncAfter(deadline: .now() + 2) { [weak self] in self?.restart() }
            return
        }
        listener = fresh
        start()
    }

    private func receive(on connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            var buf = buffer
            if let data { buf.append(data) }
            if buf.count > 2 << 20 { connection.cancel(); return } // nothing we expect is this large

            if let headerEnd = buf.range(of: Data("\r\n\r\n".utf8)) {
                let headerText = String(decoding: buf[buf.startIndex..<headerEnd.lowerBound], as: UTF8.self)
                var headers: [String: String] = [:]
                for line in headerText.components(separatedBy: "\r\n").dropFirst() {
                    guard let colon = line.firstIndex(of: ":") else { continue }
                    let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
                    let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                    headers[key] = value
                }
                let length = max(0, Int(headers["content-length"] ?? "") ?? 0)
                let body = Data(buf[headerEnd.upperBound...])
                if body.count >= length {
                    // Only what was addressed to this Mac by number or as "localhost": a web page that
                    // points a name of its own at 127.0.0.1 is not let in.
                    let host = (headers["host"] ?? "127.0.0.1").lowercased()
                    let local = ["127.0.0.1", "localhost"].contains { host == $0 || host.hasPrefix($0 + ":") }
                    let ours = local && headers["x-juggle"] != nil && headerText.hasPrefix("POST ")
                    if ours { self.onEvent(Data(body.prefix(length)), headers) }
                    self.respond(on: connection, ok: ours)
                    return
                }
            }

            if isComplete || error != nil {
                connection.cancel()
                return
            }
            self.receive(on: connection, buffer: buf)
        }
    }

    private func respond(on connection: NWConnection, ok: Bool) {
        let status = ok ? "200 OK" : "403 Forbidden"
        let response = "HTTP/1.1 \(status)\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
        connection.send(content: Data(response.utf8), completion: .contentProcessed { _ in
            connection.cancel()
        })
    }
}
