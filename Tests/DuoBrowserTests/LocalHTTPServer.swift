import Foundation
import Darwin

final class LocalHTTPServer {
    enum ServerError: Error {
        case socketFailed
        case bindFailed
        case listenFailed
    }

    let port: UInt16
    private var listenFD: Int32 = -1
    private var running = true
    private let lock = NSLock()
    private var requestCounts: [String: Int] = [:]
    private var files: [String: Data] = [:]
    private var thread: Thread?

    private let pages: [String: String] = [
        "/index": """
        <!doctype html>
        <html><head><title>Index</title><style>html,body{margin:0}body{height:3000px}</style></head>
        <body><a id="next" href="/page2">Next</a><div>Index page</div></body></html>
        """,
        "/page2": """
        <!doctype html>
        <html><head><title>Page 2</title><style>html,body{margin:0}body{height:3000px}</style></head>
        <body><a id="home" href="/index">Home</a><div>Page 2</div></body></html>
        """,
        "/scroll": """
        <!doctype html>
        <html><head><title>Scroll</title><style>html,body{margin:0;padding:0}body{height:4000px}</style></head>
        <body><div>Scroll page</div></body></html>
        """,
        "/slow": """
        <!doctype html>
        <html><head><title>Slow</title></head>
        <body><div>Slow page</div></body></html>
        """
    ]

    init() throws {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { throw ServerError.socketFailed }
        listenFD = fd

        var yes: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))

        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = 0
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")

        let bindResult = withUnsafePointer(to: &addr) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                bind(fd, sockaddrPointer, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bindResult == 0 else {
            close(fd)
            listenFD = -1
            throw ServerError.bindFailed
        }

        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &addr) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                getsockname(fd, sockaddrPointer, &length)
            }
        }
        port = UInt16(bigEndian: addr.sin_port)

        guard listen(fd, 16) == 0 else {
            close(fd)
            listenFD = -1
            throw ServerError.listenFailed
        }

        let worker = Thread { [weak self] in
            self?.acceptLoop()
        }
        worker.start()
        thread = worker
    }

    deinit {
        stop()
    }

    func stop() {
        running = false
        if listenFD >= 0 {
            shutdown(listenFD, SHUT_RDWR)
            close(listenFD)
            listenFD = -1
        }
    }

    func url(_ path: String) -> String {
        "http://127.0.0.1:\(port)\(path)"
    }

    func addFile(_ path: String, data: Data) {
        lock.lock()
        files[path] = data
        lock.unlock()
    }

    func requestCount(_ path: String) -> Int {
        lock.lock()
        defer { lock.unlock() }
        return requestCounts[path] ?? 0
    }

    private func acceptLoop() {
        while running {
            var clientAddr = sockaddr_in()
            var length = socklen_t(MemoryLayout<sockaddr_in>.size)
            let client = withUnsafeMutablePointer(to: &clientAddr) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                    accept(listenFD, sockaddrPointer, &length)
                }
            }
            if client < 0 {
                if !running { break }
                continue
            }
            DispatchQueue.global().async { [weak self] in
                guard let self = self else {
                    close(client)
                    return
                }
                self.handle(client)
                close(client)
            }
        }
    }

    private func handle(_ fd: Int32) {
        var timeout = timeval(tv_sec: 2, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        var buffer = [UInt8](repeating: 0, count: 4096)
        let count = recv(fd, &buffer, buffer.count, 0)
        guard count > 0, let request = String(bytes: buffer[0..<count], encoding: .utf8) else { return }
        let firstLine = request.components(separatedBy: "\r\n").first ?? ""
        let parts = firstLine.split(separator: " ")
        let rawPath = parts.count > 1 ? String(parts[1]) : "/"
        let path = rawPath.split(separator: "?").first.map(String.init) ?? rawPath

        lock.lock()
        requestCounts[path, default: 0] += 1
        lock.unlock()

        if path == "/slow" {
            usleep(1_500_000)
        }

        if path == "/redirect" {
            let response = "HTTP/1.1 302 Found\r\nLocation: /page2\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
            sendString(fd, response)
            return
        }

        lock.lock()
        let fileData = files[path]
        lock.unlock()
        if let data = fileData {
            let header = "HTTP/1.1 200 OK\r\nContent-Type: application/octet-stream\r\nCache-Control: no-store\r\nContent-Length: \(data.count)\r\nConnection: close\r\n\r\n"
            sendString(fd, header)
            data.withUnsafeBytes { pointer in
                _ = send(fd, pointer.baseAddress, data.count, 0)
            }
            return
        }

        let body = pages[path] ?? pages["/index"]!
        let bodyData = Data(body.utf8)
        let header = "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nCache-Control: no-store\r\nContent-Length: \(bodyData.count)\r\nConnection: close\r\n\r\n"
        sendString(fd, header)
        bodyData.withUnsafeBytes { pointer in
            _ = send(fd, pointer.baseAddress, bodyData.count, 0)
        }
    }

    private func sendString(_ fd: Int32, _ string: String) {
        let data = Data(string.utf8)
        data.withUnsafeBytes { pointer in
            _ = send(fd, pointer.baseAddress, data.count, 0)
        }
    }
}
