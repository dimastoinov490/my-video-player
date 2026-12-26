import Foundation
import Combine
import Network
import AVFoundation
import UIKit
import Darwin

// MARK: - Настройки сервера

final class ShareServerSettings: ObservableObject {
    static let shared = ShareServerSettings()

    private let defaults = UserDefaults.standard

    @Published var port: Int {
        didSet { defaults.set(port, forKey: "nexora.share.port") }
    }
    @Published var authRequired: Bool {
        didSet {
            defaults.set(authRequired, forKey: "nexora.share.auth")
            LocalShareServer.shared.clearSessions()
        }
    }
    @Published var adminUsername: String {
        didSet { defaults.set(adminUsername, forKey: "nexora.share.adminUser") }
    }
    @Published var adminPassword: String {
        didSet { defaults.set(adminPassword, forKey: "nexora.share.adminPass") }
    }
    @Published var username: String {
        didSet { defaults.set(username, forKey: "nexora.share.user") }
    }
    @Published var password: String {
        didSet { defaults.set(password, forKey: "nexora.share.pass") }
    }
    @Published var serverStyle: String {
        didSet { defaults.set(serverStyle, forKey: "nexora.share.serverStyle") }
    }
    @Published var loginStyle: String {
        didSet { defaults.set(loginStyle, forKey: "nexora.share.loginStyle") }
    }

    private init() {
        let d = UserDefaults.standard
        let savedPort = d.integer(forKey: "nexora.share.port")
        port = (savedPort >= 1024 && savedPort <= 65535) ? savedPort : 8765
        authRequired = d.object(forKey: "nexora.share.auth") as? Bool ?? false
        adminUsername = d.string(forKey: "nexora.share.adminUser") ?? "admin"
        adminPassword = d.string(forKey: "nexora.share.adminPass") ?? "admin"
        username = d.string(forKey: "nexora.share.user") ?? "admin"
        password = d.string(forKey: "nexora.share.pass") ?? "1234"
        serverStyle = d.string(forKey: "nexora.share.serverStyle") ?? "nexora"
        loginStyle = d.string(forKey: "nexora.share.loginStyle") ?? "classic"
    }
}

// MARK: - Вспомогательные типы

struct SharedMedia {
    let id: String
    let url: URL
    let title: String
    let fileName: String
    let size: Int64
    let duration: Double
    let mime: String
    let isVideo: Bool
    let kind: String
    let modified: Date
}

struct HTTPRequest {
    let method: String
    let path: String
    let query: [String: String]
    let headers: [String: String]
    let body: Data
    let remoteIP: String
}

struct AuthInfo {
    let authorized: Bool
    let id: String
    let name: String
    let role: String
    let token: String?
}

private struct SessionInfo {
    let token: String
    let accountId: String
    var username: String
    let role: String
}

private struct DeviceRecord {
    let id: String
    var ip: String
    var ua: String
    var account: String
    var role: String
    let firstSeen: Double
    var lastLogin: Double
    var lastSeen: Double
    var sessionStart: Double
    var blocked: Bool
}

private enum HTTPResponse {
    case data(status: Int, contentType: String, body: Data, headers: [(String, String)])
    case empty(status: Int, headers: [(String, String)])
    case file(status: Int, url: URL, contentType: String, offset: UInt64, length: UInt64, headers: [(String, String)])
}

// MARK: - Локальный сервер

final class LocalShareServer: ObservableObject {
    static let shared = LocalShareServer()

    let settings = ShareServerSettings.shared
    private let store = ServerStore.shared

    @Published private(set) var isRunning = false
    @Published private(set) var currentPort: Int = 8765
    @Published private(set) var boundIP: String = ""
    @Published private(set) var lastError: String?
    @Published private(set) var devicesCount: Int = 0

    private let listenerQueue = DispatchQueue(label: "nexora.share.listener")
    private let workQueue = DispatchQueue(label: "nexora.share.work", attributes: .concurrent)
    private let stateLock = NSLock()

    private var listener: NWListener?
    private var connections: [ObjectIdentifier: ClientConnection] = [:]
    private var sessions: [String: SessionInfo] = [:]
    private var devices: [String: DeviceRecord] = [:]
    private var blockedDevices: Set<String> = []
    private var loginFailures: [String: [Double]] = [:]
    private var startTime = Date()

    private var mediaCache: [SharedMedia] = []
    private var photoCache: [SharedMedia] = []
    private var cacheAt = Date.distantPast
    private var durationCache: [String: Double] = [:]

    private let videoExts: Set<String> = ["mp4", "m4v", "mov", "3gp"]
    private let audioExts: Set<String> = ["mp3", "m4a", "aac", "wav", "flac", "aif", "aiff"]
    private let photoExts: Set<String> = ["jpg", "jpeg", "png", "gif", "webp", "bmp", "heic", "heif"]

    private init() {}

    // MARK: Управление

    var serverURL: String {
        let ip = boundIP.isEmpty ? LocalShareServer.wifiAddress() : boundIP
        if ip.isEmpty { return "http://127.0.0.1:\(currentPort)" }
        return "http://\(ip):\(currentPort)"
    }

    func start() {
        DispatchQueue.main.async {
            self.lastError = nil
            self.boundIP = LocalShareServer.wifiAddress()
            self.bindListener(ports: self.candidatePorts(), index: 0)
        }
    }

    func stop() {
        stateLock.lock()
        let currentListener = listener
        listener = nil
        let openConnections = Array(connections.values)
        connections.removeAll()
        sessions.removeAll()
        stateLock.unlock()
        currentListener?.cancel()
        for c in openConnections { c.cancel() }
        DispatchQueue.main.async {
            self.isRunning = false
        }
    }

    func restart() {
        stop()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            self.start()
        }
    }

    func clearSessions() {
        stateLock.lock()
        sessions.removeAll()
        stateLock.unlock()
    }

    private func candidatePorts() -> [Int] {
        var list: [Int] = []
        let p = settings.port
        if p >= 1024 && p <= 65535 { list.append(p) }
        for q in [8765, 8766, 8767, 8080] where !list.contains(q) { list.append(q) }
        list.append(0)
        return list
    }

    private func bindListener(ports: [Int], index: Int) {
        if index >= ports.count {
            DispatchQueue.main.async {
                self.isRunning = false
                if self.lastError == nil { self.lastError = "Не удалось занять сетевой порт" }
            }
            return
        }
        let candidate = ports[index]
        if candidate != 0 && !LocalShareServer.isPortFree(candidate) {
            bindListener(ports: ports, index: index + 1)
            return
        }
        let nwPort: NWEndpoint.Port = candidate == 0 ? .any : (NWEndpoint.Port(rawValue: UInt16(candidate)) ?? .any)
        do {
            let l = try NWListener(using: .tcp, on: nwPort)
            l.newConnectionHandler = { [weak self] connection in
                self?.accept(connection)
            }
            l.stateUpdateHandler = { [weak self, weak l] state in
                guard let self = self, let l = l else { return }
                switch state {
                case .ready:
                    let actual = Int(l.port?.rawValue ?? UInt16(candidate))
                    self.stateLock.lock()
                    self.listener = l
                    self.startTime = Date()
                    self.stateLock.unlock()
                    let ip = self.boundIP
                    DispatchQueue.main.async {
                        self.currentPort = actual
                        self.isRunning = true
                        self.lastError = nil
                        self.boundIP = ip
                    }
                case .failed(let error):
                    l.cancel()
                    DispatchQueue.main.async {
                        self.lastError = error.localizedDescription
                    }
                    self.bindListener(ports: ports, index: index + 1)
                case .cancelled:
                    break
                default:
                    break
                }
            }
            l.start(queue: listenerQueue)
        } catch {
            DispatchQueue.main.async { self.lastError = error.localizedDescription }
            bindListener(ports: ports, index: index + 1)
        }
    }

    private func accept(_ connection: NWConnection) {
        let queue = DispatchQueue(label: "nexora.share.conn")
        let handler = ClientConnection(conn: connection, server: self, queue: queue, work: workQueue)
        stateLock.lock()
        connections[ObjectIdentifier(handler)] = handler
        stateLock.unlock()
        handler.start()
    }

    fileprivate func connectionClosed(_ handler: ClientConnection) {
        stateLock.lock()
        connections.removeValue(forKey: ObjectIdentifier(handler))
        stateLock.unlock()
    }

    private static func isPortFree(_ port: Int) -> Bool {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        if fd < 0 { return true }
        defer { close(fd) }
        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = in_port_t(UInt16(port).bigEndian)
        addr.sin_addr.s_addr = INADDR_ANY
        let result = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        return result == 0
    }

    static func wifiAddress() -> String {
        var fallback = ""
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return "" }
        defer { freeifaddrs(ifaddr) }
        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let current = ptr {
            defer { ptr = current.pointee.ifa_next }
            let flags = Int32(current.pointee.ifa_flags)
            guard (flags & IFF_UP) != 0, (flags & IFF_LOOPBACK) == 0 else { continue }
            guard let addrPtr = current.pointee.ifa_addr else { continue }
            if addrPtr.pointee.sa_family != UInt8(AF_INET) { continue }
            let name = String(cString: current.pointee.ifa_name)
            if name.hasPrefix("utun") || name.hasPrefix("awdl") || name.hasPrefix("llw") { continue }
            var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(addrPtr, socklen_t(addrPtr.pointee.sa_len), &hostname, socklen_t(hostname.count), nil, 0, NI_NUMERICHOST) == 0 {
                let ip = String(cString: hostname)
                if name == "en0" { return ip }
                if fallback.isEmpty { fallback = ip }
            }
        }
        return fallback
    }

    private static func availableIPs() -> [(String, String)] {
        var list: [(String, String)] = []
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return list }
        defer { freeifaddrs(ifaddr) }
        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let current = ptr {
            defer { ptr = current.pointee.ifa_next }
            let flags = Int32(current.pointee.ifa_flags)
            guard (flags & IFF_UP) != 0, (flags & IFF_LOOPBACK) == 0 else { continue }
            guard let addrPtr = current.pointee.ifa_addr else { continue }
            if addrPtr.pointee.sa_family != UInt8(AF_INET) { continue }
            let name = String(cString: current.pointee.ifa_name)
            if name.hasPrefix("utun") || name.hasPrefix("awdl") || name.hasPrefix("llw") { continue }
            var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(addrPtr, socklen_t(addrPtr.pointee.sa_len), &hostname, socklen_t(hostname.count), nil, 0, NI_NUMERICHOST) == 0 {
                let ip = String(cString: hostname)
                if !list.contains(where: { $0.1 == ip }) {
                    let label = name == "en0" ? "Wi-Fi" : "Сеть (\(name))"
                    list.append((label, ip))
                }
            }
        }
        return list
    }

    // MARK: Библиотека файлов

    private static var documentsURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    private func refreshMediaIfNeeded() {
        stateLock.lock()
        let fresh = Date().timeIntervalSince(cacheAt) < 3
        stateLock.unlock()
        if fresh { return }

        let docs = LocalShareServer.documentsURL
        let docsPath = docs.path
        var media: [SharedMedia] = []
        var photos: [SharedMedia] = []
        let fm = FileManager.default
        if let enumerator = fm.enumerator(at: docs, includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey], options: [.skipsHiddenFiles]) {
            for case let url as URL in enumerator {
                let isFile = (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile ?? false
                if !isFile { continue }
                let ext = url.pathExtension.lowercased()
                let isVideo = videoExts.contains(ext)
                let isAudio = audioExts.contains(ext)
                let isPhoto = photoExts.contains(ext)
                if !isVideo && !isAudio && !isPhoto { continue }
                let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
                let size = Int64(values?.fileSize ?? 0)
                let modified = values?.contentModificationDate ?? Date()
                var id = url.path
                if id.hasPrefix(docsPath + "/") { id = String(id.dropFirst(docsPath.count + 1)) }
                let name = url.lastPathComponent
                let title = url.deletingPathExtension().lastPathComponent.replacingOccurrences(of: "_", with: " ")
                let kind: String = isVideo ? "video" : (isAudio ? "audio" : "photo")
                let mime = LocalShareServer.mime(for: ext, isVideo: isVideo)
                let item = SharedMedia(
                    id: id,
                    url: url,
                    title: title,
                    fileName: name,
                    size: size,
                    duration: 0,
                    mime: mime,
                    isVideo: isVideo,
                    kind: kind,
                    modified: modified
                )
                if isPhoto {
                    photos.append(item)
                } else {
                    media.append(item)
                }
            }
        }
        media.sort { $0.modified > $1.modified }
        photos.sort { $0.modified > $1.modified }
        stateLock.lock()
        mediaCache = media
        photoCache = photos
        cacheAt = Date()
        stateLock.unlock()
    }

    private func mediaList() -> [SharedMedia] {
        refreshMediaIfNeeded()
        stateLock.lock()
        let list = mediaCache
        stateLock.unlock()
        return list
    }

    private func photoList() -> [SharedMedia] {
        refreshMediaIfNeeded()
        stateLock.lock()
        let list = photoCache
        stateLock.unlock()
        return list
    }

    private func duration(for item: SharedMedia) -> Double {
        let key = item.url.path
        stateLock.lock()
        if let cached = durationCache[key] {
            stateLock.unlock()
            return cached
        }
        stateLock.unlock()
        let asset = AVURLAsset(url: item.url)
        var seconds = 0.0
        let time = asset.duration
        if time.isValid && !time.isIndefinite {
            seconds = CMTimeGetSeconds(time)
        }
        if !seconds.isFinite || seconds < 0 { seconds = 0 }
        stateLock.lock()
        durationCache[key] = seconds
        stateLock.unlock()
        return seconds
    }

    private static func mime(for ext: String, isVideo: Bool) -> String {
        switch ext.lowercased() {
        case "mp4", "m4v": return "video/mp4"
        case "mkv": return "video/x-matroska"
        case "avi": return "video/x-msvideo"
        case "mov", "qt": return "video/quicktime"
        case "webm": return "video/webm"
        case "flv": return "video/x-flv"
        case "3gp", "3gpp": return "video/3gpp"
        case "ts", "m2ts": return "video/mp2t"
        case "mpg", "mpeg": return "video/mpeg"
        case "mp3": return "audio/mpeg"
        case "m4a": return "audio/mp4"
        case "aac": return "audio/aac"
        case "wav": return "audio/wav"
        case "flac": return "audio/flac"
        case "ogg", "opus": return "audio/ogg"
        case "jpg", "jpeg": return "image/jpeg"
        case "png": return "image/png"
        case "gif": return "image/gif"
        case "webp": return "image/webp"
        case "bmp": return "image/bmp"
        case "heic": return "image/heic"
        case "pdf": return "application/pdf"
        case "txt": return "text/plain; charset=UTF-8"
        default: return isVideo ? "video/mp4" : "application/octet-stream"
        }
    }

    // MARK: HTTP маршрутизация

    fileprivate func route(_ req: HTTPRequest) -> HTTPResponse {
        let method = req.method
        let path = req.path.removingPercentEncoding ?? req.path

        let cookieHeader = req.headers["cookie"]
        let cookieDev = cookieHeader.flatMap { LocalShareServer.cookieValue($0, "nx_dev") }
        let existingDev = (cookieDev?.isEmpty == false) ? cookieDev : nil
        let devId = existingDev ?? UUID().uuidString
        let needDevCookie: String? = existingDev == nil ? devId : nil
        let sessionToken = cookieHeader.flatMap { LocalShareServer.cookieValue($0, "nx_session") }

        let accept = req.headers["accept"] ?? ""
        let isHtml = accept.contains("text/html")

        stateLock.lock()
        let blocked = blockedDevices.contains(devId)
        stateLock.unlock()
        if blocked {
            if isHtml || path == "/" || path == "/index.html" || path == "/login" {
                let html = "<!DOCTYPE html><html lang=\"ru\"><head><meta charset=\"utf-8\"><title>Доступ запрещён</title></head><body style=\"background:#080604;color:#ff8a78;font-family:sans-serif;text-align:center;padding:50px;\"><h2>Доступ запрещён</h2><p>Устройство заблокировано администратором.</p></body></html>"
                return .data(status: 403, contentType: "text/html; charset=UTF-8", body: Data(html.utf8), headers: devHeaders(needDevCookie))
            }
            return jsonResponse(["error": "blocked"], status: 403, devCookie: needDevCookie)
        }

        let auth = resolveAuth(sessionToken: sessionToken, authHeader: req.headers["authorization"])
        let ua = req.headers["user-agent"] ?? ""
        let clientIP = req.remoteIP.isEmpty ? "127.0.0.1" : req.remoteIP

        if auth.authorized {
            touchDevice(devId: devId, ip: clientIP, ua: ua, account: auth.name, role: auth.role, isLogin: false)
        }

        // Публичные маршруты
        if path == "/api/captcha" && (method == "GET" || method == "HEAD") {
            guard let cap = store.generateCaptcha(ip: clientIP) else {
                return jsonResponse(["error": "rate_limited"], status: 429, devCookie: needDevCookie)
            }
            return jsonResponse(["id": cap.id, "image": cap.image], devCookie: needDevCookie)
        }
        if method == "POST" && ["/api/register", "/api/forgot", "/api/forgot/question"].contains(path) {
            let body = parseJSON(req.body)
            switch path {
            case "/api/register":
                return handleRegister(body: body, clientIP: clientIP, ua: ua, needDevCookie: needDevCookie)
            case "/api/forgot/question":
                return handleForgotQuestion(body: body, clientIP: clientIP, needDevCookie: needDevCookie)
            default:
                return handleForgot(body: body, clientIP: clientIP, needDevCookie: needDevCookie)
            }
        }

        let authRequired = settings.authRequired
        if authRequired && auth.authorized && auth.role != "admin" {
            let limits = store.limits(for: auth.id)
            if !store.isScheduleAllowed(limits.1) {
                return jsonResponse(["error": "schedule_blocked"], status: 403, devCookie: needDevCookie)
            }
            let used = store.touchUsage(accountId: auth.id)
            if limits.0 > 0 && used >= Double(limits.0 * 60) {
                return jsonResponse(["error": "time_limit"], status: 403, devCookie: needDevCookie)
            }
        }

        if method == "GET" || method == "HEAD" {
            let isHead = method == "HEAD"

            switch path {
            case "/api/login":
                return handleLogin(req: req, clientIP: clientIP, devId: devId, ua: ua, needDevCookie: needDevCookie)

            case "/logout":
                if let token = sessionToken {
                    stateLock.lock()
                    sessions.removeValue(forKey: token)
                    stateLock.unlock()
                }
                let cookie = "nx_session=; Path=/; Max-Age=0"
                return .empty(status: 302, headers: [("Location", "/"), ("Set-Cookie", cookie)])

            case "/login":
                if !authRequired || auth.authorized { return .empty(status: 302, headers: [("Location", "/")]) }
                return loginPage(needDevCookie: needDevCookie)

            case "/", "/index.html":
                if authRequired && !auth.authorized {
                    return loginPage(needDevCookie: needDevCookie)
                }
                return indexPage(auth: auth, needDevCookie: needDevCookie)

            case "/app.js", "/nexora_media/app.js":
                return webAssetResponse(name: "app", ext: "js", contentType: "application/javascript; charset=UTF-8", devCookie: needDevCookie)

            case "/style.css", "/nexora_media/style.css":
                return webAssetResponse(name: "style", ext: "css", contentType: "text/css; charset=UTF-8", devCookie: needDevCookie)

            case "/stage.css", "/nexora_media/stage.css":
                return webAssetResponse(name: "stage", ext: "css", contentType: "text/css; charset=UTF-8", devCookie: needDevCookie)

            case "/fonts/fonts.css", "/nexora_media/fonts/fonts.css":
                return webAssetResponse(name: "fonts", ext: "css", contentType: "text/css; charset=UTF-8", devCookie: needDevCookie)

            case "/favicon.ico":
                return .empty(status: 204, headers: [])

            case "/stream", "/download":
                if authRequired && !auth.authorized { return unauthorized(needDevCookie: needDevCookie) }
                let id = req.query["id"] ?? ""
                guard let item = mediaList().first(where: { $0.id == id || $0.fileName == id }) else {
                    return .data(status: 404, contentType: "text/plain; charset=UTF-8", body: Data("Медиафайл не найден".utf8), headers: devHeaders(needDevCookie))
                }
                let isDownload = path == "/download"
                let disposition = isDownload ? LocalShareServer.contentDisposition(item.fileName) : "inline"
                return fileResponse(url: item.url, contentType: item.mime, rangeHeader: req.headers["range"], extraHeaders: [("Content-Disposition", disposition), ("Cache-Control", "no-cache")], devCookie: needDevCookie)

            case "/thumb":
                if authRequired && !auth.authorized { return unauthorized(needDevCookie: needDevCookie) }
                let id = req.query["id"] ?? ""
                guard let item = mediaList().first(where: { $0.id == id || $0.fileName == id }) else {
                    return .data(status: 404, contentType: "text/plain; charset=UTF-8", body: Data("Нет превью".utf8), headers: devHeaders(needDevCookie))
                }
                if let data = thumbnailData(for: item) {
                    return .data(status: 200, contentType: "image/jpeg", body: data, headers: [("Cache-Control", "max-age=86400")] + devHeaders(needDevCookie))
                }
                return .data(status: 404, contentType: "text/plain; charset=UTF-8", body: Data("Нет превью".utf8), headers: devHeaders(needDevCookie))

            case "/api/photos":
                if authRequired && !auth.authorized { return unauthorizedJSON(needDevCookie: needDevCookie) }
                return apiPhotos(album: req.query["album"], needDevCookie: needDevCookie)

            case "/photo":
                if authRequired && !auth.authorized { return unauthorized(needDevCookie: needDevCookie) }
                return apiPhotoFile(id: req.query["id"] ?? "", thumb: req.query["thumb"] == "1", download: req.query["dl"] == "1", needDevCookie: needDevCookie)

            case "/api/status":
                if authRequired && !auth.authorized { return unauthorizedJSON(needDevCookie: needDevCookie) }
                return jsonResponse(statusJSON(auth: auth), devCookie: needDevCookie)

            case "/api/server/info":
                if authRequired && !auth.authorized { return unauthorizedJSON(needDevCookie: needDevCookie) }
                if auth.role != "admin" { return jsonResponse(["error": "admin_required"], status: 403, devCookie: needDevCookie) }
                return apiServerInfo(auth: auth, needDevCookie: needDevCookie)

            case "/api/devices":
                if authRequired && !auth.authorized { return unauthorizedJSON(needDevCookie: needDevCookie) }
                return apiDevices(meDevId: devId, needDevCookie: needDevCookie)

            case "/api/accounts":
                if authRequired && !auth.authorized { return unauthorizedJSON(needDevCookie: needDevCookie) }
                return apiAccounts(auth: auth, needDevCookie: needDevCookie)

            case "/api/registrations":
                if authRequired && !auth.authorized { return unauthorizedJSON(needDevCookie: needDevCookie) }
                if auth.role != "admin" { return jsonResponse(["error": "admin_required"], status: 403, devCookie: needDevCookie) }
                return apiRegistrations(needDevCookie: needDevCookie)

            case "/api/mail/peers":
                if authRequired && !auth.authorized { return unauthorizedJSON(needDevCookie: needDevCookie) }
                return apiMailPeers(meDevId: devId, ua: ua, auth: auth, needDevCookie: needDevCookie)

            case "/api/mail/messages":
                if authRequired && !auth.authorized { return unauthorizedJSON(needDevCookie: needDevCookie) }
                let peer = req.query["peer"] ?? ""
                let after = Int64(req.query["after"] ?? "") ?? 0
                let result = store.messages(me: devId, peer: peer, after: after)
                return jsonResponse(["messages": result.0, "deleted": result.1], devCookie: needDevCookie)

            case "/api/mail/file":
                if authRequired && !auth.authorized { return unauthorized(needDevCookie: needDevCookie) }
                return apiMailFile(id: req.query["id"] ?? "", download: req.query["dl"] == "1", rangeHeader: req.headers["range"], needDevCookie: needDevCookie)

            default:
                if path.hasPrefix("/api/") {
                    if authRequired && !auth.authorized { return unauthorizedJSON(needDevCookie: needDevCookie) }
                    return jsonResponse(["error": "not_found"], status: 404, devCookie: needDevCookie)
                }
                return .data(status: 404, contentType: "text/plain; charset=UTF-8", body: Data("404 Not Found".utf8), headers: devHeaders(needDevCookie))
            }
        }

        if method == "POST" {
            if path == "/api/mail/upload" {
                if authRequired && !auth.authorized { return unauthorizedJSON(needDevCookie: needDevCookie) }
                return mailUpload(req: req, needDevCookie: needDevCookie)
            }
            let body = parseJSON(req.body)

            switch path {
            case "/api/devices/block":
                if authRequired && !auth.authorized { return unauthorizedJSON(needDevCookie: needDevCookie) }
                if auth.role != "admin" { return jsonResponse(["error": "admin_required"], status: 403, devCookie: needDevCookie) }
                if settings.adminPassword == "admin" { return jsonResponse(["error": "default_password"], status: 403, devCookie: needDevCookie) }
                let target = (body["id"] as? String) ?? ""
                let block = (body["blocked"] as? Bool) ?? false
                stateLock.lock()
                if block { blockedDevices.insert(target) } else { blockedDevices.remove(target) }
                if var rec = devices[target] {
                    rec.blocked = block
                    devices[target] = rec
                }
                stateLock.unlock()
                if block && target == devId {
                    return jsonResponse(["ok": true, "blocked": true], devCookie: needDevCookie)
                }
                return jsonResponse(["ok": true], devCookie: needDevCookie)

            case "/api/accounts/update":
                if authRequired && !auth.authorized { return unauthorizedJSON(needDevCookie: needDevCookie) }
                return accountUpdate(auth: auth, body: body, needDevCookie: needDevCookie)

            case "/api/accounts/create":
                if authRequired && !auth.authorized { return unauthorizedJSON(needDevCookie: needDevCookie) }
                if auth.role != "admin" { return jsonResponse(["error": "admin_required"], status: 403, devCookie: needDevCookie) }
                if settings.adminPassword == "admin" { return jsonResponse(["error": "default_password"], status: 403, devCookie: needDevCookie) }
                return accountCreate(body: body, needDevCookie: needDevCookie)

            case "/api/accounts/delete":
                if authRequired && !auth.authorized { return unauthorizedJSON(needDevCookie: needDevCookie) }
                if auth.role != "admin" { return jsonResponse(["error": "admin_required"], status: 403, devCookie: needDevCookie) }
                if settings.adminPassword == "admin" { return jsonResponse(["error": "default_password"], status: 403, devCookie: needDevCookie) }
                return accountDelete(body: body, needDevCookie: needDevCookie)

            case "/api/accounts/settings":
                if authRequired && !auth.authorized { return unauthorizedJSON(needDevCookie: needDevCookie) }
                if auth.role != "admin" { return jsonResponse(["error": "admin_required"], status: 403, devCookie: needDevCookie) }
                if settings.adminPassword == "admin" { return jsonResponse(["error": "default_password"], status: 403, devCookie: needDevCookie) }
                let open = (body["registrationOpen"] as? Bool) ?? true
                store.setRegistrationOpen(open)
                return jsonResponse(["ok": true], devCookie: needDevCookie)

            case "/api/accounts/limits":
                if authRequired && !auth.authorized { return unauthorizedJSON(needDevCookie: needDevCookie) }
                if auth.role != "admin" { return jsonResponse(["error": "admin_required"], status: 403, devCookie: needDevCookie) }
                if settings.adminPassword == "admin" { return jsonResponse(["error": "default_password"], status: 403, devCookie: needDevCookie) }
                return accountLimits(body: body, needDevCookie: needDevCookie)

            case "/api/registrations/decide":
                if authRequired && !auth.authorized { return unauthorizedJSON(needDevCookie: needDevCookie) }
                if auth.role != "admin" { return jsonResponse(["error": "admin_required"], status: 403, devCookie: needDevCookie) }
                if settings.adminPassword == "admin" { return jsonResponse(["error": "default_password"], status: 403, devCookie: needDevCookie) }
                let id = (body["id"] as? String) ?? ""
                let approve = (body["approve"] as? Bool) ?? false
                if store.decideRegistration(id: id, approve: approve) {
                    return jsonResponse(["ok": true], devCookie: needDevCookie)
                }
                return jsonResponse(["error": "not_found"], status: 404, devCookie: needDevCookie)

            case "/api/mail/send":
                if authRequired && !auth.authorized { return unauthorizedJSON(needDevCookie: needDevCookie) }
                let to = (body["to"] as? String) ?? ""
                if to.isEmpty || to == devId { return jsonResponse(["error": "bad_peer"], status: 400, devCookie: needDevCookie) }
                stateLock.lock()
                let peerBlocked = blockedDevices.contains(to) || blockedDevices.contains(devId)
                stateLock.unlock()
                if peerBlocked { return jsonResponse(["error": "blocked"], status: 403, devCookie: needDevCookie) }
                let kind = (body["kind"] as? String) ?? "text"
                let text = (body["text"] as? String) ?? ""
                let fileId = (body["fileId"] as? String).flatMap { $0.isEmpty ? nil : $0 }
                let newId = store.sendMessage(sender: devId, recipient: to, kind: kind, text: text, fileId: fileId)
                return jsonResponse(["ok": true, "id": newId], devCookie: needDevCookie)

            case "/api/mail/read":
                if authRequired && !auth.authorized { return unauthorizedJSON(needDevCookie: needDevCookie) }
                let peer = (body["peer"] as? String) ?? ""
                if !peer.isEmpty { store.markRead(me: devId, peer: peer) }
                return jsonResponse(["ok": true], devCookie: needDevCookie)

            case "/api/mail/delete":
                if authRequired && !auth.authorized { return unauthorizedJSON(needDevCookie: needDevCookie) }
                let idValue: Int64
                if let n = body["id"] as? NSNumber { idValue = n.int64Value }
                else if let s = body["id"] as? String, let n = Int64(s) { idValue = n }
                else { return jsonResponse(["error": "not_found"], status: 404, devCookie: needDevCookie) }
                let sender = store.messageSender(id: idValue)
                let isAdmin = auth.role == "admin"
                if sender != devId && isAdmin && settings.adminPassword == "admin" {
                    return jsonResponse(["error": "default_password"], status: 403, devCookie: needDevCookie)
                }
                if store.deleteMessage(me: devId, id: idValue, isAdmin: isAdmin) {
                    return jsonResponse(["ok": true], devCookie: needDevCookie)
                }
                return jsonResponse(["error": "forbidden"], status: 403, devCookie: needDevCookie)

            case "/api/mail/profile":
                if authRequired && !auth.authorized { return unauthorizedJSON(needDevCookie: needDevCookie) }
                let name = (body["name"] as? String) ?? ""
                if !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    store.setProfileName(name, for: devId)
                }
                return jsonResponse(["ok": true], devCookie: needDevCookie)

            default:
                if path.hasPrefix("/api/") {
                    if authRequired && !auth.authorized { return unauthorizedJSON(needDevCookie: needDevCookie) }
                    return jsonResponse(["error": "not_found"], status: 404, devCookie: needDevCookie)
                }
                return .data(status: 404, contentType: "text/plain; charset=UTF-8", body: Data("404 Not Found".utf8), headers: devHeaders(needDevCookie))
            }
        }

        return .data(status: 405, contentType: "text/plain; charset=UTF-8", body: Data("405 Method Not Allowed".utf8), headers: devHeaders(needDevCookie))
    }

    // MARK: Авторизация

    private func resolveAuth(sessionToken: String?, authHeader: String?) -> AuthInfo {
        stateLock.lock()
        let session = sessionToken.flatMap { sessions[$0] }
        stateLock.unlock()
        if let s = session {
            return AuthInfo(authorized: true, id: s.accountId, name: s.username, role: s.role, token: s.token)
        }
        if !settings.authRequired {
            return AuthInfo(authorized: true, id: "user", name: "гость", role: "user", token: nil)
        }
        if let basic = authHeader, let cred = checkBasic(basic) {
            return cred
        }
        return AuthInfo(authorized: false, id: "user", name: "", role: "user", token: nil)
    }

    private func verifyLogin(user: String, pass: String) -> (auth: AuthInfo?, error: String?) {
        if user.caseInsensitiveCompare(settings.adminUsername) == .orderedSame && pass == settings.adminPassword {
            return (AuthInfo(authorized: true, id: "admin", name: settings.adminUsername, role: "admin", token: nil), nil)
        }
        if user.caseInsensitiveCompare(settings.username) == .orderedSame && pass == settings.password {
            return (AuthInfo(authorized: true, id: "user", name: settings.username, role: "user", token: nil), nil)
        }
        if let dyn = store.findUser(byName: user), store.verifyPassword(dyn, pass) {
            if dyn.status == "active" {
                return (AuthInfo(authorized: true, id: dyn.id, name: dyn.name, role: "user", token: nil), nil)
            }
            if dyn.status == "pending" { return (nil, "pending_approval") }
            if dyn.status == "rejected" { return (nil, "rejected") }
        }
        return (nil, nil)
    }

    private func checkBasic(_ header: String) -> AuthInfo? {
        guard header.lowercased().hasPrefix("basic ") else { return nil }
        let encoded = String(header.dropFirst(6)).trimmingCharacters(in: .whitespaces)
        guard let raw = Data(base64Encoded: encoded), let decoded = String(data: raw, encoding: .utf8) else { return nil }
        guard let colon = decoded.firstIndex(of: ":") else { return nil }
        let user = String(decoded[..<colon]).trimmingCharacters(in: .whitespaces)
        let pass = String(decoded[decoded.index(after: colon)...])
        return verifyLogin(user: user, pass: pass).auth
    }

    private func handleLogin(req: HTTPRequest, clientIP: String, devId: String, ua: String, needDevCookie: String?) -> HTTPResponse {
        if isRateLimited(clientIP) {
            return jsonResponse(["error": "rate_limited"], status: 429, devCookie: needDevCookie)
        }
                guard let header = req.headers["authorization"],
              header.lowercased().hasPrefix("basic ") else {
            recordLoginFailure(clientIP)
            return jsonResponse(["error": "bad_credentials"], status: 401, devCookie: needDevCookie)
        }
        let encoded = String(header.dropFirst(6)).trimmingCharacters(in: .whitespaces)
        var loginUser = ""
        var loginPass = ""
        if let raw = Data(base64Encoded: encoded), let decoded = String(data: raw, encoding: .utf8),
           let colon = decoded.firstIndex(of: ":") {
            loginUser = String(decoded[..<colon]).trimmingCharacters(in: .whitespaces)
            loginPass = String(decoded[decoded.index(after: colon)...])
        }
        let loginTry = verifyLogin(user: loginUser, pass: loginPass)
        if let err = loginTry.error {
            return jsonResponse(["error": err], status: 403, devCookie: needDevCookie)
        }
        guard let cred = loginTry.auth else {
            recordLoginFailure(clientIP)
            return jsonResponse(["error": "bad_credentials"], status: 401, devCookie: needDevCookie)
        }
        let credLimits = store.limits(for: cred.id)
        if !store.isScheduleAllowed(credLimits.1) {
            return jsonResponse(["error": "schedule_blocked"], status: 403, devCookie: needDevCookie)
        }
        if credLimits.0 > 0 && store.usedToday(accountId: cred.id) >= Double(credLimits.0 * 60) {
            return jsonResponse(["error": "time_limit"], status: 403, devCookie: needDevCookie)
        }

        clearLoginFailures(clientIP)
        let token = UUID().uuidString.replacingOccurrences(of: "-", with: "")
        stateLock.lock()
        sessions[token] = SessionInfo(token: token, accountId: cred.id, username: cred.name, role: cred.role)
        stateLock.unlock()
        touchDevice(devId: devId, ip: clientIP, ua: ua, account: cred.name, role: cred.role, isLogin: true)
        var headers: [(String, String)] = [
            ("Cache-Control", "no-store"),
            ("Set-Cookie", "nx_session=\(token); Path=/; HttpOnly; SameSite=Lax; Max-Age=86400")
        ]
        if let dev = needDevCookie {
            headers.append(("Set-Cookie", "nx_dev=\(dev); Path=/; Max-Age=31536000; SameSite=Lax; HttpOnly"))
        }
        let body: [String: Any] = ["ok": true, "id": cred.id, "role": cred.role, "name": cred.name]
        let data = (try? JSONSerialization.data(withJSONObject: body)) ?? Data("{}".utf8)
        return .data(status: 200, contentType: "application/json; charset=UTF-8", body: data, headers: headers)
    }

    private func isRateLimited(_ ip: String) -> Bool {
        let now = Date().timeIntervalSince1970
        stateLock.lock()
        defer { stateLock.unlock() }
        let list = (loginFailures[ip] ?? []).filter { now - $0 < 300 }
        loginFailures[ip] = list
        return list.count >= 10
    }

    private func recordLoginFailure(_ ip: String) {
        let now = Date().timeIntervalSince1970
        stateLock.lock()
        var list = (loginFailures[ip] ?? []).filter { now - $0 < 300 }
        list.append(now)
        loginFailures[ip] = list
        stateLock.unlock()
    }

    private func clearLoginFailures(_ ip: String) {
        stateLock.lock()
        loginFailures.removeValue(forKey: ip)
        stateLock.unlock()
    }

    // MARK: Устройства

    private func touchDevice(devId: String, ip: String, ua: String, account: String, role: String, isLogin: Bool) {
        let now = Date().timeIntervalSince1970
        stateLock.lock()
        if var rec = devices[devId] {
            if now - rec.lastSeen > 120 {
                rec.sessionStart = now
            }
            if isLogin {
                rec.lastLogin = now
                if !account.isEmpty { rec.account = account }
                if !role.isEmpty { rec.role = role }
            }
            if isLogin || now - rec.lastSeen >= 5 {
                rec.lastSeen = now
                if !ip.isEmpty { rec.ip = ip }
                if !ua.isEmpty { rec.ua = ua }
            }
            devices[devId] = rec
        } else {
            devices[devId] = DeviceRecord(
                id: devId,
                ip: ip,
                ua: ua,
                account: account,
                role: role,
                firstSeen: now,
                lastLogin: isLogin ? now : 0,
                lastSeen: now,
                sessionStart: now,
                blocked: false
            )
        }
        let count = devices.values.filter { now - $0.lastSeen <= 15 }.count
        stateLock.unlock()
        DispatchQueue.main.async {
            if self.devicesCount != count { self.devicesCount = count }
        }
    }

    private func apiDevices(meDevId: String, needDevCookie: String?) -> HTTPResponse {
        let now = Date().timeIntervalSince1970
        stateLock.lock()
        let list = Array(devices.values)
        stateLock.unlock()
        let sorted = list.sorted { a, b in
            let aOnline = now - a.lastSeen <= 15
            let bOnline = now - b.lastSeen <= 15
            if aOnline != bOnline { return aOnline }
            return a.lastSeen > b.lastSeen
        }
        let items: [[String: Any]] = sorted.map { d in
            [
                "id": d.id,
                "name": LocalShareServer.parseBrowserAndOs(d.ua),
                "kind": LocalShareServer.parseDeviceKind(d.ua),
                "ip": d.ip,
                "ua": d.ua,
                "account": d.account,
                "role": d.role,
                "online": now - d.lastSeen <= 15,
                "me": d.id == meDevId,
                "blocked": d.blocked,
                "sessionStart": Int(d.sessionStart * 1000),
                "lastLogin": Int(d.lastLogin * 1000),
                "firstSeen": Int(d.firstSeen * 1000),
                "lastSeen": Int(d.lastSeen * 1000)
            ]
        }
        return jsonResponse(["now": Int(now * 1000), "devices": items], devCookie: needDevCookie)
    }

    private static func parseBrowserAndOs(_ ua: String) -> String {
        let lower = ua.lowercased()
        var browser: String?
        if lower.contains("samsungbrowser") { browser = "Samsung Internet" }
        else if lower.contains("edg/") || lower.contains("edge/") { browser = "Edge" }
        else if lower.contains("opr/") || lower.contains("opera") { browser = "Opera" }
        else if lower.contains("chrome") || lower.contains("crios") { browser = "Chrome" }
        else if lower.contains("firefox") || lower.contains("fxios") { browser = "Firefox" }
        else if lower.contains("safari") { browser = "Safari" }

        var os: String?
        if lower.contains("cros") { os = "ChromeOS" }
        else if lower.contains("android") { os = "Android" }
        else if lower.contains("iphone") || lower.contains("ipad") || lower.contains("ipod") { os = "iOS" }
        else if lower.contains("windows") { os = "Windows" }
        else if lower.contains("macintosh") || lower.contains("mac os") { os = "macOS" }
        else if lower.contains("linux") { os = "Linux" }

        if let b = browser, let o = os { return "\(b) · \(o)" }
        if let b = browser { return b }
        if let o = os { return o }
        return "Устройство"
    }

    private static func parseDeviceKind(_ ua: String) -> String {
        let lower = ua.lowercased()
        let isIpad = lower.contains("ipad")
        let isAndroid = lower.contains("android")
        let hasMobile = lower.contains("mobile") || lower.contains("mobi") || lower.contains("iphone")
        if isIpad || (isAndroid && !hasMobile) { return "tablet" }
        if hasMobile { return "phone" }
        return "pc"
    }

    // MARK: Страницы и данные

    private func indexPage(auth: AuthInfo, needDevCookie: String?) -> HTTPResponse {
        let asset = settings.serverStyle == "classic" ? "index_classic" : "index"
        guard let raw = LocalShareServer.webAssetData(asset, "html"),
              let html = String(data: raw, encoding: .utf8) else {
            return .data(status: 500, contentType: "text/plain; charset=UTF-8", body: Data("Web interface not found".utf8), headers: devHeaders(needDevCookie))
        }
        let json = indexJSON(auth: auth)
        let injection = "<script>window.NEXORA = \(json);</script>"
        var result = html
        if let range = result.range(of: "<!--NEXORA_DATA-->") {
            result = result.replacingCharacters(in: range, with: injection)
        } else if let bodyEnd = result.range(of: "</body>") {
            result = result.replacingCharacters(in: bodyEnd, with: injection + "</body>")
        }
        return .data(status: 200, contentType: "text/html; charset=UTF-8", body: Data(result.utf8), headers: [("Cache-Control", "no-store")] + devHeaders(needDevCookie))
    }

    private func loginPage(needDevCookie: String?) -> HTTPResponse {
        let asset = settings.loginStyle == "glass" ? "login_glass" : "login"
        if let raw = LocalShareServer.webAssetData(asset, "html") {
            return .data(status: 200, contentType: "text/html; charset=UTF-8", body: raw, headers: [("Cache-Control", "no-store")] + devHeaders(needDevCookie))
        }
        let html = "<!DOCTYPE html><html lang=\"ru\"><head><meta charset=\"utf-8\"><meta name=\"viewport\" content=\"width=device-width, initial-scale=1\"><title>Nexora Media — Вход</title></head><body style=\"background:#070403;color:#fff;font-family:sans-serif;text-align:center;padding:50px;\"><h1 style=\"color:#ff8a00;\">Nexora Media</h1><p>Вход в медиа-сервер</p></body></html>"
        return .data(status: 200, contentType: "text/html; charset=UTF-8", body: Data(html.utf8), headers: [("Cache-Control", "no-store")] + devHeaders(needDevCookie))
    }

    private func webAssetResponse(name: String, ext: String, contentType: String, devCookie: String?) -> HTTPResponse {
        guard let data = LocalShareServer.webAssetData(name, ext) else {
            return .data(status: 404, contentType: "text/plain; charset=UTF-8", body: Data("Not found".utf8), headers: devHeaders(devCookie))
        }
        let cache = ext == "css" || ext == "js" ? "no-cache" : "public, max-age=86400"
        return .data(status: 200, contentType: contentType, body: data, headers: [("Cache-Control", cache)] + devHeaders(devCookie))
    }

    private static func webAssetData(_ name: String, _ ext: String) -> Data? {
        let bundle = Bundle.main
        if let url = bundle.url(forResource: name, withExtension: ext) {
            return try? Data(contentsOf: url)
        }
        let subdirs = ["Web", "Web/fonts", "web/nexora_media", "web/nexora_media/fonts", "web", "Nexora/Web", "Nexora/Web/fonts"]
        for sub in subdirs {
            if let url = bundle.url(forResource: name, withExtension: ext, subdirectory: sub) {
                return try? Data(contentsOf: url)
            }
        }
        return nil
    }

    private func statusJSON(auth: AuthInfo) -> [String: Any] {
        let media = mediaList()
        let totalVideos = media.filter { $0.isVideo }.count
        let totalAudio = media.filter { !$0.isVideo }.count
        let photos = photoList()
        let mediaBytes = media.reduce(Int64(0)) { $0 + $1.size } + photos.reduce(Int64(0)) { $0 + $1.size }
        let disk = LocalShareServer.diskSpace()
        let passDefault = auth.id == "admin" ? settings.adminPassword == "admin" : settings.password == "1234"
        let now = Date().timeIntervalSince1970
        stateLock.lock()
        let deviceCount = devices.count
        stateLock.unlock()
        return [
            "ok": true,
            "online": true,
            "time": Int(now * 1000),
            "wifi": ["level": NSNull(), "rssi": NSNull()],
            "me": ["id": auth.id, "role": auth.role, "name": auth.name, "passwordDefault": passDefault],
            "disk": ["total": disk.0, "free": disk.1],
            "pendingRegs": auth.role == "admin" ? store.pendingCount() : 0,
            "registrationOpen": store.isRegistrationOpen(),
            "version": LocalShareServer.appVersion,
            "uptimeSec": Int(Date().timeIntervalSince(startTime)),
            "protocol": "http",
            "port": currentPort,
            "devicesCount": deviceCount,
            "mediaBytes": mediaBytes,
            "stats": [
                "videos": totalVideos,
                "audio": totalAudio,
                "photos": photos.count,
                "storage": LocalShareServer.formatSize(mediaBytes),
                "storageBytes": mediaBytes
            ]
        ]
    }

    private func indexJSON(auth: AuthInfo) -> String {
        let media = mediaList()
        let photos = photoList()
        var files: [[String: Any]] = []
        for item in media {
            let dur = duration(for: item)
            files.append([
                "id": item.id,
                "title": item.title,
                "name": item.fileName,
                "size": LocalShareServer.formatSize(item.size),
                "dur": dur > 0 ? LocalShareServer.formatDuration(dur) : "",
                "isVideo": item.isVideo,
                "mime": item.mime
            ])
        }
        let mediaBytes = media.reduce(Int64(0)) { $0 + $1.size } + photos.reduce(Int64(0)) { $0 + $1.size }
        let disk = LocalShareServer.diskSpace()
        let passDefault = auth.id == "admin" ? settings.adminPassword == "admin" : settings.password == "1234"
        let object: [String: Any] = [
            "version": LocalShareServer.appVersion,
            "address": serverURL,
            "port": currentPort,
            "online": true,
            "authRequired": settings.authRequired,
            "folder": "Папка Nexora",
            "features": ["photos": true, "folders": false],
            "wifi": ["level": NSNull(), "rssi": NSNull()],
            "me": ["id": auth.id, "role": auth.role, "name": auth.name, "passwordDefault": passDefault],
            "pendingRegs": auth.role == "admin" ? store.pendingCount() : 0,
            "registrationOpen": store.isRegistrationOpen(),
            "stats": [
                "videos": media.filter { $0.isVideo }.count,
                "audio": media.filter { !$0.isVideo }.count,
                "photos": photos.count,
                "storage": LocalShareServer.formatSize(mediaBytes),
                "storageBytes": mediaBytes
            ],
            "disk": ["total": disk.0, "free": disk.1],
            "files": files
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: []),
              let text = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return text.replacingOccurrences(of: "</", with: "<\\/")
    }

    private static var appVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.0"
    }

    private static func diskSpace() -> (Int64, Int64) {
        do {
            let attrs = try FileManager.default.attributesOfFileSystem(forPath: NSHomeDirectory())
            let total = (attrs[.systemSize] as? NSNumber)?.int64Value ?? 0
            let free = (attrs[.systemFreeSize] as? NSNumber)?.int64Value ?? 0
            return (total, free)
        } catch {
            return (0, 0)
        }
    }

    private static func formatSize(_ bytes: Int64) -> String {
        let mb = Double(bytes) / (1024.0 * 1024.0)
        if mb >= 1024 { return String(format: "%.1f GB", mb / 1024.0) }
        return String(format: "%.1f MB", mb)
    }

    private static func formatDuration(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        if total <= 0 { return "" }
        let secs = total % 60
        let mins = (total / 60) % 60
        let hours = total / 3600
        if hours > 0 { return String(format: "%d:%02d:%02d", hours, mins, secs) }
        return String(format: "%d:%02d", total / 60, secs)
    }

    private func apiServerInfo(auth: AuthInfo, needDevCookie: String?) -> HTTPResponse {
        let ips = LocalShareServer.availableIPs()
        let disk = LocalShareServer.diskSpace()
        let media = mediaList()
        let photos = photoList()
        let mediaBytes = media.reduce(Int64(0)) { $0 + $1.size } + photos.reduce(Int64(0)) { $0 + $1.size }
        let now = Date().timeIntervalSince1970
        stateLock.lock()
        let sessionCount = sessions.count
        let deviceCount = devices.count
        let online = devices.values.filter { now - $0.lastSeen <= 15 }.count
        stateLock.unlock()
        let uid = UIDevice.current
        let info: [String: Any] = [
            "server": [
                "version": LocalShareServer.appVersion,
                "protocol": "http",
                "port": currentPort,
                "address": serverURL,
                "startedAt": Int(startTime.timeIntervalSince1970 * 1000),
                "uptimeSec": Int(Date().timeIntervalSince(startTime)),
                "threads": online,
                "activeSessions": sessionCount,
                "devicesCount": deviceCount,
                "onlineDevicesCount": online
            ],
            "device": [
                "manufacturer": "Apple",
                "model": uid.model,
                "device": uid.name
            ],
            "wifi": [
                "ip": boundIP.isEmpty ? LocalShareServer.wifiAddress() : boundIP
            ],
            "interfaces": ips.map { ["label": $0.0, "ip": $0.1] },
            "storage": [
                "total": disk.0,
                "free": disk.1,
                "used": max(0, disk.0 - disk.1),
                "mediaBytes": mediaBytes
            ]
        ]
        return jsonResponse(info, devCookie: needDevCookie)
    }

    private func scheduleDict(_ schedule: StoredSchedule?) -> Any {
        guard let s = schedule else { return NSNull() }
        return [
            "mode": s.mode,
            "windows": s.windows.map { ["days": $0.days, "from": $0.from, "to": $0.to] }
        ]
    }

    private func accountEntry(id: String, name: String, role: String, passwordDefault: Bool, deletable: Bool,
                              online: Bool, sessions: Int, lastLogin: Double?, limitMin: Int, schedule: StoredSchedule?,
                              hasSecret: Bool, secretQuestion: String?) -> [String: Any] {
        let used = store.usedToday(accountId: id)
        let remaining: Any = limitMin > 0 ? Int(max(0, Double(limitMin * 60) - used)) : NSNull()
        let lastObj: Any = (lastLogin ?? 0) > 0 ? Int((lastLogin ?? 0) * 1000) : NSNull()
        var entry: [String: Any] = [
            "id": id,
            "name": name,
            "role": role,
            "passwordDefault": passwordDefault,
            "deletable": deletable,
            "online": online,
            "sessions": sessions,
            "usedToday": Int(used),
            "limitMin": limitMin,
            "remainingSec": remaining,
            "schedule": scheduleDict(schedule),
            "lastLogin": lastObj
        ]
        if role != "admin" {
            entry["hasSecretQuestion"] = hasSecret
            entry["secretQuestion"] = secretQuestion ?? NSNull()
        }
        return entry
    }

    private func apiAccounts(auth: AuthInfo, needDevCookie: String?) -> HTTPResponse {
        stateLock.lock()
        let list = Array(devices.values)
        let sessionList = Array(sessions.values)
        stateLock.unlock()
        let adminName = settings.adminUsername
        let userName = settings.username
        func lastLogin(_ name: String) -> Double? {
            list.filter { $0.account.caseInsensitiveCompare(name) == .orderedSame }.map { $0.lastLogin }.filter { $0 > 0 }.max()
        }
        let userLimits = store.limits(for: "user")
        var accounts: [[String: Any]] = []
        accounts.append(accountEntry(
            id: "admin", name: adminName, role: "admin", passwordDefault: settings.adminPassword == "admin", deletable: false,
            online: sessionList.contains { $0.accountId == "admin" }, sessions: sessionList.filter { $0.accountId == "admin" }.count,
            lastLogin: lastLogin(adminName), limitMin: 0, schedule: nil, hasSecret: false, secretQuestion: nil))
        accounts.append(accountEntry(
            id: "user", name: userName, role: "user", passwordDefault: settings.password == "1234", deletable: false,
            online: sessionList.contains { $0.accountId == "user" }, sessions: sessionList.filter { $0.accountId == "user" }.count,
            lastLogin: lastLogin(userName), limitMin: userLimits.0, schedule: userLimits.1,
            hasSecret: store.fixedSecretQuestion() != nil, secretQuestion: store.fixedSecretQuestion()))
        for u in store.allUsers() where u.status == "active" {
            accounts.append(accountEntry(
                id: u.id, name: u.name, role: "user", passwordDefault: false, deletable: true,
                online: sessionList.contains { $0.accountId == u.id }, sessions: sessionList.filter { $0.accountId == u.id }.count,
                lastLogin: lastLogin(u.name), limitMin: u.limitMin, schedule: u.schedule,
                hasSecret: store.hasSecret(u), secretQuestion: u.secretQuestion))
        }
        return jsonResponse([
            "me": ["id": auth.id, "role": auth.role, "name": auth.name],
            "registrationOpen": store.isRegistrationOpen(),
            "pendingRegs": store.pendingCount(),
            "accounts": accounts
        ], devCookie: needDevCookie)
    }

    private func accountUpdate(auth: AuthInfo, body: [String: Any], needDevCookie: String?) -> HTTPResponse {
        let targetId = (body["id"] as? String) ?? ""
        let isAdminTarget = targetId == "admin"
        let isUserTarget = targetId == "user"
        let dynUser: ServerUser? = (isAdminTarget || isUserTarget) ? nil : store.findUser(byId: targetId)
        if !isAdminTarget && !isUserTarget && dynUser == nil {
            return jsonResponse(["error": "bad_login"], status: 400, devCookie: needDevCookie)
        }
        if auth.role != "admin" && auth.id != targetId {
            return jsonResponse(["error": "forbidden"], status: 403, devCookie: needDevCookie)
        }
        let currentPassword = (body["currentPassword"] as? String) ?? ""
        let currentValid: Bool
        if isAdminTarget {
            currentValid = currentPassword == settings.adminPassword
        } else if isUserTarget {
            currentValid = currentPassword == settings.password || (auth.role == "admin" && currentPassword == settings.adminPassword)
        } else {
            currentValid = store.verifyPassword(dynUser!, currentPassword) || (auth.role == "admin" && currentPassword == settings.adminPassword)
        }
        if !currentValid {
            return jsonResponse(["error": "bad_current"], status: 403, devCookie: needDevCookie)
        }
        let currentLogin = isAdminTarget ? settings.adminUsername : (isUserTarget ? settings.username : dynUser!.name)
        let rawNewLogin = (body["newLogin"] as? String)?.trimmingCharacters(in: .whitespaces)
        var finalLogin = currentLogin
        if let l = rawNewLogin, !l.isEmpty, l != currentLogin {
            if !ServerStore.isValidLogin(l) {
                return jsonResponse(["error": "bad_login"], status: 400, devCookie: needDevCookie)
            }
            if isLoginTaken(l, excludingId: targetId) {
                return jsonResponse(["error": "login_taken"], status: 409, devCookie: needDevCookie)
            }
            finalLogin = l
        }
        let rawNewPassword = body["newPassword"] as? String
        var finalPassword: String? = nil
        if let p = rawNewPassword, !p.isEmpty {
            let minLen = isAdminTarget ? 6 : 4
            if p.count < minLen {
                return jsonResponse(["error": "weak_password"], status: 400, devCookie: needDevCookie)
            }
            finalPassword = p
        }
        let rawQ = ((body["secretQuestion"] as? String) ?? "").trimmingCharacters(in: .whitespaces)
        let rawA = (body["secretAnswer"] as? String) ?? ""
        let secretProvided = !isAdminTarget && (!rawQ.isEmpty || !rawA.isEmpty)
        if secretProvided {
            if rawQ.count < 3 || rawQ.count > 200 || ServerStore.normalize(rawA).count < 3 {
                return jsonResponse(["error": "bad_secret"], status: 400, devCookie: needDevCookie)
            }
        }
        let loginChanged = finalLogin != currentLogin
        if !loginChanged && finalPassword == nil && !secretProvided {
            return jsonResponse(["error": "nothing_to_change"], status: 400, devCookie: needDevCookie)
        }
        DispatchQueue.main.sync {
            if isAdminTarget {
                if loginChanged { settings.adminUsername = finalLogin }
                if let p = finalPassword { settings.adminPassword = p }
            } else if isUserTarget {
                if loginChanged { settings.username = finalLogin }
                if let p = finalPassword { settings.password = p }
            }
        }
        if isUserTarget {
            if secretProvided { store.setFixedSecret(question: rawQ, answer: rawA) }
        } else if let dyn = dynUser {
            if loginChanged || finalPassword != nil {
                store.updateCredentials(id: dyn.id, name: finalLogin, password: finalPassword)
            }
            if secretProvided { store.updateSecret(id: dyn.id, question: rawQ, answer: rawA) }
        }
        stateLock.lock()
        let tokensToRemove = sessions.filter { $0.value.accountId == targetId && $0.key != auth.token }.map { $0.key }
        for t in tokensToRemove { sessions.removeValue(forKey: t) }
        if let tok = auth.token, let old = sessions[tok], old.accountId == targetId {
            sessions[tok] = SessionInfo(token: tok, accountId: old.accountId, username: finalLogin, role: old.role)
        }
        stateLock.unlock()
        return jsonResponse(["ok": true, "name": finalLogin], devCookie: needDevCookie)
    }

    // MARK: Фото

    private func apiPhotos(album: String?, needDevCookie: String?) -> HTTPResponse {
        let photos = photoList()
        if let album = album, !album.isEmpty {
            if album != "docs" {
                return jsonResponse(["items": []], devCookie: needDevCookie)
            }
            let items: [[String: Any]] = photos.map { p in
                [
                    "id": p.id,
                    "name": p.fileName,
                    "size": p.size,
                    "date": Int(p.modified.timeIntervalSince1970 * 1000)
                ]
            }
            return jsonResponse(["items": items], devCookie: needDevCookie)
        }
        var albums: [[String: Any]] = []
        if !photos.isEmpty {
            albums.append([
                "id": "docs",
                "name": "Фото",
                "count": photos.count,
                "cover": photos[0].id
            ])
        }
        return jsonResponse(["albums": albums], devCookie: needDevCookie)
    }

    private func apiPhotoFile(id: String, thumb: Bool, download: Bool, needDevCookie: String?) -> HTTPResponse {
        guard let item = photoList().first(where: { $0.id == id }) else {
            return .data(status: 404, contentType: "text/plain; charset=UTF-8", body: Data("Photo not found".utf8), headers: devHeaders(needDevCookie))
        }
        if thumb {
            if let data = photoThumbnail(for: item) {
                return .data(status: 200, contentType: "image/jpeg", body: data, headers: [("Cache-Control", "max-age=86400")] + devHeaders(needDevCookie))
            }
            return .data(status: 404, contentType: "text/plain; charset=UTF-8", body: Data("Photo thumbnail not found".utf8), headers: devHeaders(needDevCookie))
        }
        let disposition = download ? LocalShareServer.contentDisposition(item.fileName) : "inline"
        return fileResponse(url: item.url, contentType: item.mime, rangeHeader: nil, extraHeaders: [("Content-Disposition", disposition), ("Cache-Control", "max-age=3600")], devCookie: needDevCookie)
    }

    private func thumbnailData(for item: SharedMedia) -> Data? {
        let safe = item.id.replacingOccurrences(of: "[^a-zA-Z0-9._-]", with: "_", options: .regularExpression)
        let cacheDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("http_thumbs", isDirectory: true)
        try? FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        let file = cacheDir.appendingPathComponent(safe + ".jpg")
        if let data = try? Data(contentsOf: file), !data.isEmpty {
            return data
        }
        guard item.kind == "video" else { return nil }
        let asset = AVURLAsset(url: item.url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 320, height: 180)
        var cgImage: CGImage?
        let seconds = duration(for: item)
        let probe = seconds > 0 ? min(seconds * 0.1, 10.0) : 1.0
        cgImage = try? generator.copyCGImage(at: CMTime(seconds: probe, preferredTimescale: 600), actualTime: nil)
        if cgImage == nil {
            cgImage = try? generator.copyCGImage(at: .zero, actualTime: nil)
        }
        guard let image = cgImage else { return nil }
        let data = UIImage(cgImage: image).jpegData(compressionQuality: 0.75)
        if let d = data {
            try? d.write(to: file)
        }
        return data
    }

    private func photoThumbnail(for item: SharedMedia) -> Data? {
        let safe = item.id.replacingOccurrences(of: "[^a-zA-Z0-9._-]", with: "_", options: .regularExpression)
        let cacheDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("http_thumbs", isDirectory: true)
        try? FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        let file = cacheDir.appendingPathComponent("p_" + safe + ".jpg")
        if let data = try? Data(contentsOf: file), !data.isEmpty {
            return data
        }
        guard let image = UIImage(contentsOfFile: item.url.path) else { return nil }
        let maxSide: CGFloat = 360
        let scale = min(1.0, maxSide / max(image.size.width, image.size.height))
        let newSize = CGSize(width: max(1, image.size.width * scale), height: max(1, image.size.height * scale))
        let renderer = UIGraphicsImageRenderer(size: newSize)
        let resized = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: newSize))
        }
        let data = resized.jpegData(compressionQuality: 0.8)
        if let d = data {
            try? d.write(to: file)
        }
        return data
    }

    // MARK: Регистрация, восстановление пароля, аккаунты

    private func isLoginTaken(_ login: String, excludingId: String?) -> Bool {
        let lower = login.lowercased()
        if excludingId != "admin" {
            if lower == "admin" || lower == settings.adminUsername.lowercased() { return true }
        }
        if excludingId != "user" {
            if lower == "user" || lower == settings.username.lowercased() { return true }
        }
        return store.isLoginTaken(login, excludingId: excludingId, reserved: [])
    }

    private func isValidTime(_ value: String) -> Bool {
        let parts = value.split(separator: ":")
        guard parts.count == 2, let h = Int(parts[0]), let m = Int(parts[1]) else { return false }
        return h >= 0 && h < 24 && m >= 0 && m < 60
    }

    private func handleRegister(body: [String: Any], clientIP: String, ua: String, needDevCookie: String?) -> HTTPResponse {
        let captchaId = ((body["captchaId"] as? String) ?? "").trimmingCharacters(in: .whitespaces)
        let captcha = ((body["captcha"] as? String) ?? "").trimmingCharacters(in: .whitespaces)
        if !store.verifyCaptcha(id: captchaId, code: captcha) {
            return jsonResponse(["error": "bad_captcha"], status: 400, devCookie: needDevCookie)
        }
        if !store.isRegistrationOpen() {
            return jsonResponse(["error": "registration_closed"], status: 403, devCookie: needDevCookie)
        }
        if !store.canRegister(ip: clientIP) || store.pendingCount() >= 20 {
            return jsonResponse(["error": "too_many"], status: 429, devCookie: needDevCookie)
        }
        let login = ((body["login"] as? String) ?? "").trimmingCharacters(in: .whitespaces)
        let password = (body["password"] as? String) ?? ""
        if !ServerStore.isValidLogin(login) {
            return jsonResponse(["error": "bad_login"], status: 400, devCookie: needDevCookie)
        }
        if password.count < 4 {
            return jsonResponse(["error": "weak_password"], status: 400, devCookie: needDevCookie)
        }
        if isLoginTaken(login, excludingId: nil) {
            return jsonResponse(["error": "login_taken"], status: 409, devCookie: needDevCookie)
        }
        let question = ((body["secretQuestion"] as? String) ?? "").trimmingCharacters(in: .whitespaces)
        let answer = (body["secretAnswer"] as? String) ?? ""
        if question.count < 3 || question.count > 200 || ServerStore.normalize(answer).count < 3 {
            return jsonResponse(["error": "bad_secret"], status: 400, devCookie: needDevCookie)
        }
        store.recordRegisterAttempt(ip: clientIP)
        let deviceName = LocalShareServer.parseBrowserAndOs(ua)
        store.registerPending(name: login, password: password, ip: clientIP, deviceName: deviceName, question: question, answer: answer)
        return jsonResponse(["ok": true, "status": "pending"], devCookie: needDevCookie)
    }

    private func handleForgotQuestion(body: [String: Any], clientIP: String, needDevCookie: String?) -> HTTPResponse {
        let captchaId = ((body["captchaId"] as? String) ?? "").trimmingCharacters(in: .whitespaces)
        let captcha = ((body["captcha"] as? String) ?? "").trimmingCharacters(in: .whitespaces)
        if !store.verifyCaptcha(id: captchaId, code: captcha) {
            return jsonResponse(["error": "bad_captcha"], status: 400, devCookie: needDevCookie)
        }
        let login = ((body["login"] as? String) ?? "").trimmingCharacters(in: .whitespaces)
        if login.isEmpty {
            return jsonResponse(["error": "bad_login"], status: 400, devCookie: needDevCookie)
        }
        if store.isForgotLocked(ip: clientIP, login: login) {
            return jsonResponse(["error": "locked"], status: 429, devCookie: needDevCookie)
        }
        let lower = login.lowercased()
        if lower == "admin" || lower == settings.adminUsername.lowercased() {
            return jsonResponse(["error": "not_allowed"], status: 403, devCookie: needDevCookie)
        }
        let isFixed = lower == "user" || lower == settings.username.lowercased()
        let question: String
        if isFixed {
            guard let q = store.fixedSecretQuestion() else {
                return jsonResponse(["error": "not_allowed"], status: 403, devCookie: needDevCookie)
            }
            question = q
        } else if let dyn = store.findUser(byName: login) {
            guard dyn.status == "active", store.hasSecret(dyn), let q = dyn.secretQuestion else {
                return jsonResponse(["error": "not_allowed"], status: 403, devCookie: needDevCookie)
            }
            question = q
        } else {
            question = ServerStore.dummyQuestion(for: login)
        }
        return jsonResponse(["ok": true, "question": question], devCookie: needDevCookie)
    }

    private func handleForgot(body: [String: Any], clientIP: String, needDevCookie: String?) -> HTTPResponse {
        let captchaId = ((body["captchaId"] as? String) ?? "").trimmingCharacters(in: .whitespaces)
        let captcha = ((body["captcha"] as? String) ?? "").trimmingCharacters(in: .whitespaces)
        if !store.verifyCaptcha(id: captchaId, code: captcha) {
            return jsonResponse(["error": "bad_captcha"], status: 400, devCookie: needDevCookie)
        }
        let login = ((body["login"] as? String) ?? "").trimmingCharacters(in: .whitespaces)
        if login.isEmpty {
            return jsonResponse(["error": "bad_login"], status: 400, devCookie: needDevCookie)
        }
        if store.isForgotLocked(ip: clientIP, login: login) {
            return jsonResponse(["error": "locked"], status: 429, devCookie: needDevCookie)
        }
        let lower = login.lowercased()
        if lower == "admin" || lower == settings.adminUsername.lowercased() {
            return jsonResponse(["error": "not_allowed"], status: 403, devCookie: needDevCookie)
        }
        let isFixed = lower == "user" || lower == settings.username.lowercased()
        let dyn: ServerUser? = isFixed ? nil : store.findUser(byName: login)
        if isFixed {
            if store.fixedSecretQuestion() == nil {
                return jsonResponse(["error": "not_allowed"], status: 403, devCookie: needDevCookie)
            }
        } else if let u = dyn {
            if u.status != "active" || !store.hasSecret(u) {
                return jsonResponse(["error": "not_allowed"], status: 403, devCookie: needDevCookie)
            }
        }
        let answer = (body["answer"] as? String) ?? ""
        let valid: Bool
        if isFixed {
            valid = store.verifyFixedSecret(answer: answer)
        } else if let u = dyn {
            valid = store.verifySecret(u, answer: answer)
        } else {
            valid = false
        }
        if !valid {
            store.recordForgotFailure(ip: clientIP, login: login)
            return jsonResponse(["error": "bad_answer"], status: 403, devCookie: needDevCookie)
        }
        let newLoginRaw = ((body["newLogin"] as? String) ?? "").trimmingCharacters(in: .whitespaces)
        let targetId = isFixed ? "user" : (dyn?.id ?? "")
        let currentLogin = isFixed ? settings.username : (dyn?.name ?? login)
        var finalLogin = currentLogin
        if !newLoginRaw.isEmpty {
            if !ServerStore.isValidLogin(newLoginRaw) {
                return jsonResponse(["error": "bad_login"], status: 400, devCookie: needDevCookie)
            }
            if newLoginRaw != currentLogin && isLoginTaken(newLoginRaw, excludingId: targetId) {
                return jsonResponse(["error": "login_taken"], status: 409, devCookie: needDevCookie)
            }
            finalLogin = newLoginRaw
        }
        let newPassword = (body["newPassword"] as? String) ?? ""
        if newPassword.count < 4 {
            return jsonResponse(["error": "weak_password"], status: 400, devCookie: needDevCookie)
        }
        store.clearForgotFailures(ip: clientIP, login: login)
        if isFixed {
            DispatchQueue.main.sync {
                if finalLogin != settings.username { settings.username = finalLogin }
                settings.password = newPassword
            }
        } else if let u = dyn {
            store.updateCredentials(id: u.id, name: finalLogin, password: newPassword)
        }
        stateLock.lock()
        let tokens = sessions.filter { $0.value.accountId == targetId }.map { $0.key }
        for t in tokens { sessions.removeValue(forKey: t) }
        stateLock.unlock()
        return jsonResponse(["ok": true], devCookie: needDevCookie)
    }

    private func apiRegistrations(needDevCookie: String?) -> HTTPResponse {
        let requests: [[String: Any]] = store.pendingUsers().map { u in
            [
                "id": u.id,
                "login": u.name,
                "t": Int64(u.created),
                "ip": u.ip,
                "name": u.deviceName
            ]
        }
        return jsonResponse(["requests": requests], devCookie: needDevCookie)
    }

    private func accountCreate(body: [String: Any], needDevCookie: String?) -> HTTPResponse {
        let name = ((body["name"] as? String) ?? "").trimmingCharacters(in: .whitespaces)
        let password = (body["password"] as? String) ?? ""
        if !ServerStore.isValidLogin(name) {
            return jsonResponse(["error": "bad_name"], status: 400, devCookie: needDevCookie)
        }
        if password.count < 4 {
            return jsonResponse(["error": "weak_password"], status: 400, devCookie: needDevCookie)
        }
        if isLoginTaken(name, excludingId: nil) {
            return jsonResponse(["error": "login_taken"], status: 409, devCookie: needDevCookie)
        }
        let question = ((body["secretQuestion"] as? String) ?? "").trimmingCharacters(in: .whitespaces)
        let answer = (body["secretAnswer"] as? String) ?? ""
        if !question.isEmpty || !answer.isEmpty {
            if question.count < 3 || question.count > 200 || ServerStore.normalize(answer).count < 3 {
                return jsonResponse(["error": "bad_secret"], status: 400, devCookie: needDevCookie)
            }
        }
        let user = store.createUser(name: name, password: password, question: question.isEmpty ? nil : question, answer: question.isEmpty ? nil : answer)
        return jsonResponse(["ok": true, "id": user.id], devCookie: needDevCookie)
    }

    private func accountDelete(body: [String: Any], needDevCookie: String?) -> HTTPResponse {
        let id = ((body["id"] as? String) ?? "").trimmingCharacters(in: .whitespaces)
        if id == "admin" || id == "user" {
            return jsonResponse(["error": "protected"], status: 400, devCookie: needDevCookie)
        }
        guard store.findUser(byId: id) != nil else {
            return jsonResponse(["error": "not_found"], status: 404, devCookie: needDevCookie)
        }
        stateLock.lock()
        let tokens = sessions.filter { $0.value.accountId == id }.map { $0.key }
        for t in tokens { sessions.removeValue(forKey: t) }
        stateLock.unlock()
        store.deleteUser(id: id)
        return jsonResponse(["ok": true], devCookie: needDevCookie)
    }

    private func accountLimits(body: [String: Any], needDevCookie: String?) -> HTTPResponse {
        let id = ((body["id"] as? String) ?? "").trimmingCharacters(in: .whitespaces)
        if id.isEmpty || id == "admin" || (id != "user" && store.findUser(byId: id) == nil) {
            return jsonResponse(["error": "bad_limits"], status: 400, devCookie: needDevCookie)
        }
        let limitMin = (body["limitMin"] as? NSNumber)?.intValue ?? (body["limitMin"] as? String).flatMap { Int($0) } ?? 0
        if limitMin < 0 || limitMin > 1440 {
            return jsonResponse(["error": "bad_limits"], status: 400, devCookie: needDevCookie)
        }
        var stored: StoredSchedule? = nil
        if let sc = body["schedule"] as? [String: Any] {
            let mode = (sc["mode"] as? String) ?? "off"
            if !["off", "allow", "deny"].contains(mode) {
                return jsonResponse(["error": "bad_limits"], status: 400, devCookie: needDevCookie)
            }
            var windows: [StoredWindow] = []
            if mode != "off" {
                guard let raw = sc["windows"] as? [[String: Any]] else {
                    return jsonResponse(["error": "bad_limits"], status: 400, devCookie: needDevCookie)
                }
                for w in raw {
                    let days = (w["days"] as? [Any])?.compactMap { ($0 as? NSNumber)?.intValue }.filter { $0 >= 0 && $0 <= 6 } ?? []
                    let from = (w["from"] as? String) ?? ""
                    let to = (w["to"] as? String) ?? ""
                    if !isValidTime(from) || !isValidTime(to) || from == to {
                        return jsonResponse(["error": "bad_limits"], status: 400, devCookie: needDevCookie)
                    }
                    windows.append(StoredWindow(days: days, from: from, to: to))
                }
                if windows.isEmpty {
                    return jsonResponse(["error": "bad_limits"], status: 400, devCookie: needDevCookie)
                }
            }
            stored = StoredSchedule(mode: mode, windows: windows)
        }
        store.setLimits(id: id, limitMin: limitMin, schedule: stored)
        if !store.isScheduleAllowed(stored) || (limitMin > 0 && store.usedToday(accountId: id) >= Double(limitMin * 60)) {
            stateLock.lock()
            let tokens = sessions.filter { $0.value.accountId == id }.map { $0.key }
            for t in tokens { sessions.removeValue(forKey: t) }
            stateLock.unlock()
        }
        return jsonResponse(["ok": true], devCookie: needDevCookie)
    }

    // MARK: Письмо

    private func deviceDisplayName(devId: String, ua: String, device: DeviceRecord?) -> String {
        if let n = store.profileName(for: devId) { return n }
        if let d = device {
            let parsed = LocalShareServer.parseBrowserAndOs(d.ua)
            if !parsed.isEmpty { return parsed }
        }
        if !ua.isEmpty { return LocalShareServer.parseBrowserAndOs(ua) }
        return "Устройство"
    }

    private func apiMailPeers(meDevId: String, ua: String, auth: AuthInfo, needDevCookie: String?) -> HTTPResponse {
        let now = Date().timeIntervalSince1970
        stateLock.lock()
        let devList = Array(devices.values)
        let blocked = blockedDevices
        stateLock.unlock()
        var devMap: [String: DeviceRecord] = [:]
        for d in devList { devMap[d.id] = d }
        var myName = "Вы"
        if let p = store.profileName(for: meDevId) { myName = p }
        else if let d = devMap[meDevId] { myName = LocalShareServer.parseBrowserAndOs(d.ua) }
        else if !ua.isEmpty { myName = LocalShareServer.parseBrowserAndOs(ua) }
        var peerIds = Set<String>()
        for d in devList where d.id != meDevId && !blocked.contains(d.id) { peerIds.insert(d.id) }
        for pid in store.peerIds(for: meDevId) where pid != meDevId && !blocked.contains(pid) { peerIds.insert(pid) }
        var peers: [[String: Any]] = []
        for pid in peerIds {
            let d = devMap[pid]
            let name = deviceDisplayName(devId: pid, ua: "", device: d)
            let kind = d.map { LocalShareServer.parseDeviceKind($0.ua) } ?? "phone"
            let online = d.map { now - $0.lastSeen <= 15 } ?? false
            let lastVal: Any = store.lastMessage(me: meDevId, peer: pid).map { $0 as Any } ?? NSNull()
            let obj: [String: Any] = [
                "id": pid,
                "name": name,
                "kind": kind,
                "online": online,
                "unread": store.unreadCount(from: pid, to: meDevId),
                "last": lastVal
            ]
            peers.append(obj)
        }
        peers.sort { a, b in
            let al = ((a["last"] as? [String: Any])?["t"] as? NSNumber)?.int64Value ?? 0
            let bl = ((b["last"] as? [String: Any])?["t"] as? NSNumber)?.int64Value ?? 0
            return al > bl
        }
        var result: [String: Any] = [
            "me": ["id": meDevId, "name": myName],
            "peers": peers
        ]
        result["pendingRegs"] = auth.role == "admin" ? store.pendingCount() : 0
        return jsonResponse(result, devCookie: needDevCookie)
    }

    private func apiMailFile(id: String, download: Bool, rangeHeader: String?, needDevCookie: String?) -> HTTPResponse {
        guard let meta = store.attachmentMeta(id) else {
            return .data(status: 404, contentType: "text/plain; charset=UTF-8", body: Data("Not Found".utf8), headers: devHeaders(needDevCookie))
        }
        let url = store.attachmentURL(id)
        guard FileManager.default.fileExists(atPath: url.path) else {
            return .data(status: 404, contentType: "text/plain; charset=UTF-8", body: Data("Not Found".utf8), headers: devHeaders(needDevCookie))
        }
        let disposition = download ? LocalShareServer.contentDisposition(meta.name) : "inline"
        return fileResponse(url: url, contentType: meta.mime, rangeHeader: rangeHeader, extraHeaders: [("Content-Disposition", disposition), ("Cache-Control", "no-cache")], devCookie: needDevCookie)
    }

    private func mailUpload(req: HTTPRequest, needDevCookie: String?) -> HTTPResponse {
        let size = Int64(req.body.count)
        if size > ServerStore.maxMailFile {
            return jsonResponse(["error": "too_large"], status: 413, devCookie: needDevCookie)
        }
        if store.attachmentsBytes() + size > ServerStore.maxMailQuota {
            return jsonResponse(["error": "quota"], status: 400, devCookie: needDevCookie)
        }
        let name = (req.query["name"]?.isEmpty == false ? req.query["name"]! : "file")
        let mime = (req.query["mime"]?.isEmpty == false ? req.query["mime"]! : "application/octet-stream")
        let dur = Int(req.query["dur"] ?? "") ?? 0
        let meta = store.saveAttachment(data: req.body, name: name, mime: mime, dur: dur)
        return jsonResponse(["fileId": meta.id], devCookie: needDevCookie)
    }

    // MARK: Ответы

    private func jsonResponse(_ object: [String: Any], status: Int = 200, devCookie: String? = nil) -> HTTPResponse {
        var headers: [(String, String)] = [("Cache-Control", "no-store")]
        headers.append(contentsOf: devHeaders(devCookie))
        let data = (try? JSONSerialization.data(withJSONObject: object, options: [])) ?? Data("{}".utf8)
        return .data(status: status, contentType: "application/json; charset=UTF-8", body: data, headers: headers)
    }

    private func devHeaders(_ devCookie: String?) -> [(String, String)] {
        guard let d = devCookie else { return [] }
        return [("Set-Cookie", "nx_dev=\(d); Path=/; Max-Age=31536000; SameSite=Lax; HttpOnly")]
    }

    private func unauthorized(needDevCookie: String?) -> HTTPResponse {
        var headers: [(String, String)] = [("WWW-Authenticate", "Basic realm=\"Nexora Media\"")]
        headers.append(contentsOf: devHeaders(needDevCookie))
        return .data(status: 401, contentType: "text/plain; charset=UTF-8", body: Data("401 Unauthorized\r\n".utf8), headers: headers)
    }

    private func unauthorizedJSON(needDevCookie: String?) -> HTTPResponse {
        var headers: [(String, String)] = [("Cache-Control", "no-store")]
        headers.append(contentsOf: devHeaders(needDevCookie))
        return .data(status: 401, contentType: "application/json; charset=UTF-8", body: Data("{\"error\":\"unauthorized\"}".utf8), headers: headers)
    }

    private func fileResponse(url: URL, contentType: String, rangeHeader: String?, extraHeaders: [(String, String)], devCookie: String?, isHead: Bool = false) -> HTTPResponse {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = (attrs[.size] as? NSNumber)?.int64Value else {
            return .data(status: 404, contentType: "text/plain; charset=UTF-8", body: Data("File not found".utf8), headers: devHeaders(devCookie))
        }
        var offset: Int64 = 0
        var length = size
        var status = 200
        var headers = extraHeaders
        headers.append(("Accept-Ranges", "bytes"))
        headers.append(contentsOf: devHeaders(devCookie))
        if let r = rangeHeader?.trimmingCharacters(in: .whitespaces), r.lowercased().hasPrefix("bytes=") {
            let spec = r.dropFirst(6)
            let parts = spec.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
            if parts.count == 2 {
                let startStr = parts[0].trimmingCharacters(in: .whitespaces)
                let endStr = parts[1].trimmingCharacters(in: .whitespaces)
                var start: Int64? = Int64(startStr)
                var end: Int64? = Int64(endStr)
                if start == nil, let suffix = end {
                    let n = max(0, min(suffix, size))
                    start = size - n
                    end = size - 1
                }
                if let s = start, size > 0 {
                    let st = max(0, min(s, size - 1))
                    let en = max(st, min(end ?? (size - 1), size - 1))
                    offset = st
                    length = en - st + 1
                    status = 206
                    headers.append(("Content-Range", "bytes \(st)-\(en)/\(size)"))
                }
            }
        }
        _ = isHead
        return .file(status: status, url: url, contentType: contentType, offset: UInt64(max(0, offset)), length: UInt64(max(0, length)), headers: headers)
    }

    private func parseJSON(_ data: Data) -> [String: Any] {
        guard !data.isEmpty, let obj = try? JSONSerialization.jsonObject(with: data), let dict = obj as? [String: Any] else {
            return [:]
        }
        return dict
    }

    private static func cookieValue(_ header: String, _ name: String) -> String? {
        for part in header.split(separator: ";") {
            let kv = part.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            if kv.count == 2, kv[0].trimmingCharacters(in: .whitespaces) == name {
                return kv[1].trimmingCharacters(in: .whitespaces)
            }
        }
        return nil
    }

    private static func contentDisposition(_ fileName: String) -> String {
        let safe = fileName.replacingOccurrences(of: "\"", with: "")
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-")
        let encoded = safe.addingPercentEncoding(withAllowedCharacters: allowed) ?? "file"
        let ascii = String(safe.unicodeScalars.map { scalar -> Character in
            if scalar.isASCII && scalar != "\"" { return Character(scalar) } else { return "_" }
        })
        return "attachment; filename=\"\(ascii)\"; filename*=UTF-8''\(encoded)"
    }

}

// MARK: - Обработка соединения

private final class ClientConnection {
    private let conn: NWConnection
    private let server: LocalShareServer
    private let queue: DispatchQueue
    private let work: DispatchQueue
    private let remoteIP: String

    private var buffer = Data()
    private var headerParsed = false
    private var handled = false
    private var closed = false
    private var method = ""
    private var target = ""
    private var headers: [String: String] = [:]
    private var bodyLength = 0

    init(conn: NWConnection, server: LocalShareServer, queue: DispatchQueue, work: DispatchQueue) {
        self.conn = conn
        self.server = server
        self.queue = queue
        self.work = work
        if case let .hostPort(host, _) = conn.endpoint {
            self.remoteIP = "\(host)"
        } else {
            self.remoteIP = ""
        }
    }

    func start() {
        conn.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready:
                self?.receive()
            case .failed, .cancelled:
                self?.finish()
            default:
                break
            }
        }
        conn.start(queue: queue)
    }

    func cancel() {
        finish()
    }

    private func finish() {
        if closed { return }
        closed = true
        conn.stateUpdateHandler = nil
        conn.cancel()
        server.connectionClosed(self)
    }

    private func receive() {
        if closed || handled { return }
        conn.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            guard let self = self else { return }
            if let data = data, !data.isEmpty {
                self.buffer.append(data)
                if self.buffer.count > 24 * 1024 * 1024 {
                    self.finish()
                    return
                }
                self.processBufferIfReady()
            } else if isComplete || error != nil {
                self.finish()
            }
        }
    }

    private func processBufferIfReady() {
        if !headerParsed {
            guard let range = buffer.range(of: Data("\r\n\r\n".utf8)) else {
                if buffer.count > 128 * 1024 {
                    finish()
                    return
                }
                receive()
                return
            }
            let headData = buffer.subdata(in: buffer.startIndex..<range.lowerBound)
            buffer.removeSubrange(buffer.startIndex..<range.upperBound)
            guard let head = String(data: headData, encoding: .utf8) else {
                finish()
                return
            }
            let lines = head.components(separatedBy: "\r\n")
            guard let first = lines.first else {
                finish()
                return
            }
            let parts = first.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
            guard parts.count >= 2 else {
                finish()
                return
            }
            method = String(parts[0]).uppercased()
            target = String(parts[1])
            for line in lines.dropFirst() {
                guard let idx = line.firstIndex(of: ":") else { continue }
                let key = line[..<idx].trimmingCharacters(in: .whitespaces).lowercased()
                let value = line[line.index(after: idx)...].trimmingCharacters(in: .whitespaces)
                if !key.isEmpty { headers[key] = value }
            }
            let len = Int(headers["content-length"] ?? "") ?? 0
            if len > 20 * 1024 * 1024 {
                handled = true
                let resp = HTTPResponse.data(status: 413, contentType: "application/json; charset=UTF-8", body: Data("{\"error\":\"too_large\"}".utf8), headers: [("Cache-Control", "no-store")])
                queue.async { [weak self] in self?.send(resp, headOnly: false) }
                return
            }
            bodyLength = max(0, len)
            headerParsed = true
        }
        if handled { return }
        if buffer.count >= bodyLength {
            handled = true
            let bodyData = buffer.prefix(bodyLength)
            buffer.removeAll(keepingCapacity: false)
            let request = makeRequest(body: Data(bodyData))
            let headOnly = method == "HEAD"
            work.async { [weak self] in
                guard let self = self else { return }
                let response = self.server.route(request)
                self.queue.async {
                    self.send(response, headOnly: headOnly)
                }
            }
        } else {
            receive()
        }
    }

    private func makeRequest(body: Data) -> HTTPRequest {
        var rawPath = target
        var queryString = ""
        if let qIdx = target.firstIndex(of: "?") {
            rawPath = String(target[..<qIdx])
            queryString = String(target[target.index(after: qIdx)...])
        }
        var query: [String: String] = [:]
        for pair in queryString.split(separator: "&", omittingEmptySubsequences: true) {
            let kv = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            let key = String(kv[0])
            let valueRaw = kv.count > 1 ? String(kv[1]).replacingOccurrences(of: "+", with: " ") : ""
            query[key] = valueRaw.removingPercentEncoding ?? valueRaw
        }
        return HTTPRequest(method: method, path: rawPath, query: query, headers: headers, body: body, remoteIP: remoteIP)
    }

    private func send(_ response: HTTPResponse, headOnly: Bool) {
        switch response {
        case .data(let status, let contentType, let body, let extra):
            var head = "HTTP/1.1 \(status) \(ClientConnection.reason(status))\r\n"
            head += "Content-Type: \(contentType)\r\n"
            head += "Content-Length: \(body.count)\r\n"
            for (k, v) in extra { head += "\(k): \(v)\r\n" }
            head += "Connection: close\r\n\r\n"
            var out = Data(head.utf8)
            if !headOnly { out.append(body) }
            sendData(out) { [weak self] in self?.finish() }

        case .empty(let status, let extra):
            var head = "HTTP/1.1 \(status) \(ClientConnection.reason(status))\r\n"
            for (k, v) in extra { head += "\(k): \(v)\r\n" }
            head += "Content-Length: 0\r\nConnection: close\r\n\r\n"
            sendData(Data(head.utf8)) { [weak self] in self?.finish() }

        case .file(let status, let url, let contentType, let offset, let length, let extra):
            var head = "HTTP/1.1 \(status) \(ClientConnection.reason(status))\r\n"
            head += "Content-Type: \(contentType)\r\n"
            head += "Content-Length: \(length)\r\n"
            for (k, v) in extra { head += "\(k): \(v)\r\n" }
            head += "Connection: close\r\n\r\n"
            if headOnly {
                sendData(Data(head.utf8)) { [weak self] in self?.finish() }
                return
            }
            conn.send(content: Data(head.utf8), completion: .contentProcessed { [weak self] error in
                guard let self = self else { return }
                if error != nil {
                    self.finish()
                    return
                }
                self.streamFile(url: url, offset: offset, length: length) { [weak self] in
                    self?.finish()
                }
            })
        }
    }

    private func sendData(_ data: Data, completion: @escaping () -> Void) {
        conn.send(content: data, completion: .contentProcessed { _ in
            completion()
        })
    }

    private func streamFile(url: URL, offset: UInt64, length: UInt64, completion: @escaping () -> Void) {
        guard let handle = try? FileHandle(forReadingFrom: url) else {
            completion()
            return
        }
        do {
            try handle.seek(toOffset: offset)
        } catch {
            try? handle.close()
            completion()
            return
        }
        var remaining = length
        let finishStream: () -> Void = { [weak self] in
            try? handle.close()
            self?.queue.async { completion() }
        }
        func pump() {
            if self.closed || remaining <= 0 {
                finishStream()
                return
            }
            let chunkSize = Int(min(remaining, UInt64(256 * 1024)))
            let chunk: Data?
            do {
                chunk = try handle.read(upToCount: chunkSize)
            } catch {
                chunk = nil
            }
            guard let d = chunk, !d.isEmpty else {
                finishStream()
                return
            }
            remaining -= UInt64(d.count)
            self.conn.send(content: d, completion: .contentProcessed { [weak self] error in
                guard let self = self else {
                    finishStream()
                    return
                }
                if error != nil {
                    finishStream()
                    return
                }
                self.queue.async { pump() }
            })
        }
        queue.async { pump() }
    }

    private static func reason(_ status: Int) -> String {
        switch status {
        case 200: return "OK"
        case 204: return "No Content"
        case 206: return "Partial Content"
        case 302: return "Found"
        case 304: return "Not Modified"
        case 400: return "Bad Request"
        case 401: return "Unauthorized"
        case 403: return "Forbidden"
        case 404: return "Not Found"
        case 405: return "Method Not Allowed"
        case 409: return "Conflict"
        case 413: return "Payload Too Large"
        case 429: return "Too Many Requests"
        case 500: return "Internal Server Error"
        default: return "OK"
        }
    }
}
