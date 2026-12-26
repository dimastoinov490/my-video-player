import Foundation
import CryptoKit
import UIKit

// MARK: - Модели данных сервера

struct StoredWindow: Codable, Hashable {
    var days: [Int]
    var from: String
    var to: String
}

struct StoredSchedule: Codable, Hashable {
    var mode: String
    var windows: [StoredWindow]
}

struct ServerUser: Codable {
    var id: String
    var name: String
    var salt: String
    var hash: String
    var status: String
    var created: Double
    var approvedAt: Double?
    var limitMin: Int
    var schedule: StoredSchedule?
    var secretQuestion: String?
    var secretSalt: String?
    var secretHash: String?
    var ip: String
    var deviceName: String
}

struct AttachmentMeta: Codable {
    var id: String
    var name: String
    var size: Int64
    var mime: String
    var dur: Int
}

struct MailMessage: Codable {
    var id: Int64
    var sender: String
    var recipient: String
    var kind: String
    var text: String
    var fileId: String?
    var fileName: String?
    var fileSize: Int64?
    var fileDur: Int?
    var timestamp: Double
    var isRead: Bool
    var isDeleted: Bool
}

private struct PersistedState: Codable {
    var users: [ServerUser] = []
    var messages: [MailMessage] = []
    var nextMessageId: Int64 = 1
    var attachments: [String: AttachmentMeta] = [:]
    var profiles: [String: String] = [:]
    var registrationOpen: Bool = true
    var fixedSecretQuestion: String?
    var fixedSecretSalt: String?
    var fixedSecretHash: String?
    var fixedLimitMin: Int = 0
    var fixedSchedule: StoredSchedule?
}

// MARK: - Хранилище

final class ServerStore {
    static let shared = ServerStore()

    static let presetQuestions = [
        "Девичья фамилия матери",
        "Кличка первого питомца",
        "Город рождения",
        "Любимая книга"
    ]
    static let maxMailFile: Int64 = 12 * 1024 * 1024
    static let maxMailQuota: Int64 = 500 * 1024 * 1024

    private let lock = NSLock()
    private var state: PersistedState
    private var loaded = false

    private var captchas: [String: (code: String, at: Double)] = [:]
    private var captchaRate: [String: [Double]] = [:]
    private var registerRate: [String: [Double]] = [:]
    private var forgotFailures: [String: [Double]] = [:]
    private var usage: [String: (day: Int, seconds: Double)] = [:]
    private var lastTouch: [String: Double] = [:]

    private let baseDir: URL = {
        let fm = FileManager.default
        let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = support.appendingPathComponent("NexoraServer", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    private var stateURL: URL { baseDir.appendingPathComponent("state.json") }
    private var mailDir: URL {
        let dir = baseDir.appendingPathComponent("mail", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private init() {
        state = PersistedState()
        load()
    }

    private func load() {
        guard let data = try? Data(contentsOf: stateURL),
              let decoded = try? JSONDecoder().decode(PersistedState.self, from: data) else {
            return
        }
        state = decoded
        loaded = true
    }

    private func persistLocked() {
        if let data = try? JSONEncoder().encode(state) {
            try? data.write(to: stateURL, options: .atomic)
        }
    }

    // MARK: Хеширование

    static func normalize(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
    }

    static func makeSalt() -> String {
        (0..<16).map { _ in String(format: "%02x", UInt8.random(in: 0...255)) }.joined()
    }

    static func hash(_ text: String, salt: String) -> String {
        let digest = SHA256.hash(data: Data((salt + text).utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    static func isValidLogin(_ login: String) -> Bool {
        let chars = Array(login)
        guard chars.count >= 3, chars.count <= 32 else { return false }
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789._-")
        return login.unicodeScalars.allSatisfy { allowed.contains($0) }
    }

    static func dummyQuestion(for login: String) -> String {
        let sum = login.lowercased().unicodeScalars.reduce(0) { $0 + Int($1.value) }
        return presetQuestions[sum % presetQuestions.count]
    }

    // MARK: Регистрация

    func isRegistrationOpen() -> Bool {
        lock.lock(); defer { lock.unlock() }
        return state.registrationOpen
    }

    func setRegistrationOpen(_ open: Bool) {
        lock.lock()
        state.registrationOpen = open
        persistLocked()
        lock.unlock()
    }

    func pendingUsers() -> [ServerUser] {
        lock.lock(); defer { lock.unlock() }
        return state.users.filter { $0.status == "pending" }.sorted { $0.created > $1.created }
    }

    func pendingCount() -> Int {
        lock.lock(); defer { lock.unlock() }
        return state.users.filter { $0.status == "pending" }.count
    }

    func allUsers() -> [ServerUser] {
        lock.lock(); defer { lock.unlock() }
        return state.users
    }

    func findUser(byName name: String) -> ServerUser? {
        lock.lock(); defer { lock.unlock() }
        return state.users.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    func findUser(byId id: String) -> ServerUser? {
        lock.lock(); defer { lock.unlock() }
        return state.users.first { $0.id == id }
    }

    func isLoginTaken(_ name: String, excludingId: String? = nil, reserved: [String]) -> Bool {
        let lower = name.lowercased()
        for r in reserved where r.lowercased() == lower { return true }
        lock.lock(); defer { lock.unlock() }
        return state.users.contains { $0.id != excludingId && $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    func recordRegisterAttempt(ip: String) {
        let now = Date().timeIntervalSince1970
        lock.lock()
        var list = (registerRate[ip] ?? []).filter { now - $0 < 3600 }
        list.append(now)
        registerRate[ip] = list
        lock.unlock()
    }

    func canRegister(ip: String) -> Bool {
        let now = Date().timeIntervalSince1970
        lock.lock(); defer { lock.unlock() }
        let list = (registerRate[ip] ?? []).filter { now - $0 < 3600 }
        registerRate[ip] = list
        return list.count < 5
    }

    @discardableResult
    func registerPending(name: String, password: String, ip: String, deviceName: String, question: String, answer: String) -> ServerUser {
        let salt = ServerStore.makeSalt()
        let answerSalt = ServerStore.makeSalt()
        let user = ServerUser(
            id: "u_" + String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(12)),
            name: name,
            salt: salt,
            hash: ServerStore.hash(password, salt: salt),
            status: "pending",
            created: Date().timeIntervalSince1970 * 1000,
            approvedAt: nil,
            limitMin: 0,
            schedule: nil,
            secretQuestion: question,
            secretSalt: answerSalt,
            secretHash: ServerStore.hash(ServerStore.normalize(answer), salt: answerSalt),
            ip: ip,
            deviceName: deviceName
        )
        lock.lock()
        state.users.append(user)
        persistLocked()
        lock.unlock()
        return user
    }

    @discardableResult
    func createUser(name: String, password: String, question: String?, answer: String?) -> ServerUser {
        let salt = ServerStore.makeSalt()
        let answerSalt = ServerStore.makeSalt()
        let user = ServerUser(
            id: "u_" + String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(12)),
            name: name,
            salt: salt,
            hash: ServerStore.hash(password, salt: salt),
            status: "active",
            created: Date().timeIntervalSince1970 * 1000,
            approvedAt: Date().timeIntervalSince1970 * 1000,
            limitMin: 0,
            schedule: nil,
            secretQuestion: question,
            secretSalt: question != nil ? answerSalt : nil,
            secretHash: question != nil ? ServerStore.hash(ServerStore.normalize(answer ?? ""), salt: answerSalt) : nil,
            ip: "",
            deviceName: ""
        )
        lock.lock()
        state.users.append(user)
        persistLocked()
        lock.unlock()
        return user
    }

    func decideRegistration(id: String, approve: Bool) -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard let idx = state.users.firstIndex(where: { $0.id == id && $0.status == "pending" }) else { return false }
        if approve {
            state.users[idx].status = "active"
            state.users[idx].approvedAt = Date().timeIntervalSince1970 * 1000
        } else {
            state.users[idx].status = "rejected"
            state.users[idx].approvedAt = Date().timeIntervalSince1970 * 1000
        }
        persistLocked()
        return true
    }

    func deleteUser(id: String) {
        lock.lock()
        state.users.removeAll { $0.id == id }
        persistLocked()
        lock.unlock()
    }

    func verifyPassword(_ user: ServerUser, _ password: String) -> Bool {
        ServerStore.hash(password, salt: user.salt) == user.hash
    }

    func verifySecret(_ user: ServerUser, answer: String) -> Bool {
        guard let salt = user.secretSalt, let hash = user.secretHash else { return false }
        let normalized = ServerStore.normalize(answer)
        guard normalized.count >= 3 else { return false }
        return ServerStore.hash(normalized, salt: salt) == hash
    }

    func hasSecret(_ user: ServerUser) -> Bool {
        guard let q = user.secretQuestion, !q.isEmpty, let s = user.secretSalt, !s.isEmpty,
              let h = user.secretHash, !h.isEmpty else { return false }
        return true
    }

    func updateCredentials(id: String, name: String, password: String?) {
        lock.lock()
        if let idx = state.users.firstIndex(where: { $0.id == id }) {
            state.users[idx].name = name
            if let p = password, !p.isEmpty {
                let salt = ServerStore.makeSalt()
                state.users[idx].salt = salt
                state.users[idx].hash = ServerStore.hash(p, salt: salt)
            }
            persistLocked()
        }
        lock.unlock()
    }

    func updateSecret(id: String, question: String, answer: String) {
        lock.lock()
        if let idx = state.users.firstIndex(where: { $0.id == id }) {
            let salt = ServerStore.makeSalt()
            state.users[idx].secretQuestion = question
            state.users[idx].secretSalt = salt
            state.users[idx].secretHash = ServerStore.hash(ServerStore.normalize(answer), salt: salt)
            persistLocked()
        }
        lock.unlock()
    }

    // MARK: Секретный вопрос фиксированного пользователя

    func setFixedSecret(question: String, answer: String) {
        let salt = ServerStore.makeSalt()
        lock.lock()
        state.fixedSecretQuestion = question
        state.fixedSecretSalt = salt
        state.fixedSecretHash = ServerStore.hash(ServerStore.normalize(answer), salt: salt)
        persistLocked()
        lock.unlock()
    }

    func fixedSecretQuestion() -> String? {
        lock.lock(); defer { lock.unlock() }
        guard hasFixedSecretLocked() else { return nil }
        return state.fixedSecretQuestion
    }

    func verifyFixedSecret(answer: String) -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard hasFixedSecretLocked(), let salt = state.fixedSecretSalt, let hash = state.fixedSecretHash else { return false }
        let normalized = ServerStore.normalize(answer)
        guard normalized.count >= 3 else { return false }
        return ServerStore.hash(normalized, salt: salt) == hash
    }

    private func hasFixedSecretLocked() -> Bool {
        guard let q = state.fixedSecretQuestion, !q.isEmpty, let s = state.fixedSecretSalt, !s.isEmpty,
              let h = state.fixedSecretHash, !h.isEmpty else { return false }
        return true
    }

    // MARK: Восстановление пароля

    private func forgotKey(_ ip: String, _ login: String) -> String {
        ip + "|" + login.lowercased()
    }

    func isForgotLocked(ip: String, login: String) -> Bool {
        let now = Date().timeIntervalSince1970
        lock.lock(); defer { lock.unlock() }
        let key = forgotKey(ip, login)
        let list = (forgotFailures[key] ?? []).filter { now - $0 < 900 }
        forgotFailures[key] = list
        return list.count >= 5
    }

    func recordForgotFailure(ip: String, login: String) {
        let now = Date().timeIntervalSince1970
        lock.lock()
        let key = forgotKey(ip, login)
        var list = (forgotFailures[key] ?? []).filter { now - $0 < 900 }
        list.append(now)
        forgotFailures[key] = list
        lock.unlock()
    }

    func clearForgotFailures(ip: String, login: String) {
        lock.lock()
        forgotFailures.removeValue(forKey: forgotKey(ip, login))
        lock.unlock()
    }

    // MARK: Ограничения и учёт времени

    func setLimits(id: String, limitMin: Int, schedule: StoredSchedule?) {
        lock.lock()
        if id == "user" {
            state.fixedLimitMin = limitMin
            state.fixedSchedule = schedule
        } else if let idx = state.users.firstIndex(where: { $0.id == id }) {
            state.users[idx].limitMin = limitMin
            state.users[idx].schedule = schedule
        }
        persistLocked()
        lock.unlock()
    }

    func limits(for id: String) -> (Int, StoredSchedule?) {
        lock.lock(); defer { lock.unlock() }
        if id == "user" { return (state.fixedLimitMin, state.fixedSchedule) }
        if let u = state.users.first { $0.id == id } {
            return (u.limitMin, u.schedule)
        }
        return (0, nil)
    }

    func isScheduleAllowed(_ schedule: StoredSchedule?) -> Bool {
        guard let s = schedule, s.mode == "allow" || s.mode == "deny", !s.windows.isEmpty else { return true }
        let cal = Calendar.current
        let now = Date()
        let weekday = cal.component(.weekday, from: now) - 1
        let comps = cal.dateComponents([.hour, .minute], from: now)
        let mins = (comps.hour ?? 0) * 60 + (comps.minute ?? 0)
        func parse(_ t: String) -> Int? {
            let parts = t.split(separator: ":")
            guard parts.count == 2, let h = Int(parts[0]), let m = Int(parts[1]), h >= 0, h < 24, m >= 0, m < 60 else { return nil }
            return h * 60 + m
        }
        var inWindow = false
        for w in s.windows {
            let days = w.days.isEmpty ? Array(0...6) : w.days
            guard let from = parse(w.from), let to = parse(w.to), from != to else { continue }
            if from < to {
                if days.contains(weekday) && mins >= from && mins < to { inWindow = true }
            } else {
                if days.contains(weekday) && mins >= from { inWindow = true }
                let prev = (weekday + 6) % 7
                if days.contains(prev) && mins < to { inWindow = true }
            }
        }
        return s.mode == "allow" ? inWindow : !inWindow
    }

    private func dayKey() -> Int {
        Int(Date().timeIntervalSince1970 / 86400)
    }

    /// Добавляет время работы с сервером и возвращает использованные сегодня секунды.
    func touchUsage(accountId: String) -> Double {
        let now = Date().timeIntervalSince1970
        lock.lock(); defer { lock.unlock() }
        let day = dayKey()
        var entry = usage[accountId] ?? (day, 0)
        if entry.day != day {
            entry = (day, 0)
            lastTouch.removeValue(forKey: accountId)
        }
        if let prev = lastTouch[accountId] {
            let delta = min(max(0, now - prev), 30)
            entry.seconds += delta
        }
        lastTouch[accountId] = now
        usage[accountId] = entry
        return entry.seconds
    }

    func usedToday(accountId: String) -> Double {
        lock.lock(); defer { lock.unlock() }
        let day = dayKey()
        guard let entry = usage[accountId], entry.day == day else { return 0 }
        return entry.seconds
    }

    // MARK: Капча

    func generateCaptcha(ip: String) -> (id: String, image: String)? {
        let now = Date().timeIntervalSince1970
        lock.lock()
        var times = (captchaRate[ip] ?? []).filter { now - $0 < 60 }
        if times.count >= 60 {
            captchaRate[ip] = times
            lock.unlock()
            return nil
        }
        times.append(now)
        captchaRate[ip] = times
        // Удаляем старую капчу
        captchas = captchas.filter { now - $0.value.at < 600 }
        lock.unlock()

        let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        let code = String((0..<5).map { _ in alphabet[Int.random(in: 0..<alphabet.count)] })
        let id = UUID().uuidString.replacingOccurrences(of: "-", with: "")
        lock.lock()
        captchas[id] = (code, now)
        lock.unlock()

        let size = CGSize(width: 150, height: 50)
        let renderer = UIGraphicsImageRenderer(size: size)
        let image = renderer.image { ctx in
            let cg = ctx.cgContext
            UIColor.white.setFill()
            cg.fill(CGRect(origin: .zero, size: size))
            for _ in 0..<6 {
                cg.setStrokeColor(UIColor(white: 0.3, alpha: 0.45).cgColor)
                cg.setLineWidth(1.5)
                cg.move(to: CGPoint(x: CGFloat.random(in: 0...size.width), y: CGFloat.random(in: 0...size.height)))
                cg.addLine(to: CGPoint(x: CGFloat.random(in: 0...size.width), y: CGFloat.random(in: 0...size.height)))
                cg.strokePath()
            }
            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.boldSystemFont(ofSize: 30),
                .foregroundColor: UIColor(white: 0.12, alpha: 1)
            ]
            for (i, ch) in code.enumerated() {
                let x = 10 + CGFloat(i) * 26
                let y = 10 + CGFloat.random(in: -4...6)
                (String(ch) as NSString).draw(at: CGPoint(x: x, y: y), withAttributes: attrs)
            }
        }
        guard let data = image.pngData() else { return nil }
        return (id, "data:image/png;base64," + data.base64EncodedString())
    }

    func verifyCaptcha(id: String, code: String) -> Bool {
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !id.isEmpty, !trimmed.isEmpty else { return false }
        let now = Date().timeIntervalSince1970
        lock.lock(); defer { lock.unlock() }
        guard let entry = captchas[id] else { return false }
        if now - entry.at > 600 {
            captchas.removeValue(forKey: id)
            return false
        }
        if entry.code.uppercased() == trimmed {
            captchas.removeValue(forKey: id)
            return true
        }
        return false
    }

    // MARK: Письмо (чат и файлы)

    func profileName(for deviceId: String) -> String? {
        lock.lock(); defer { lock.unlock() }
        let name = state.profiles[deviceId]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return name.isEmpty ? nil : name
    }

    func setProfileName(_ name: String, for deviceId: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        lock.lock()
        state.profiles[deviceId] = trimmed
        persistLocked()
        lock.unlock()
    }

    func mailDirURL() -> URL {
        mailDir
    }

    func attachmentMeta(_ id: String) -> AttachmentMeta? {
        lock.lock(); defer { lock.unlock() }
        return state.attachments[id]
    }

    func attachmentURL(_ id: String) -> URL {
        mailDir.appendingPathComponent(id + ".bin")
    }

    func attachmentsBytes() -> Int64 {
        lock.lock(); defer { lock.unlock() }
        return state.attachments.values.reduce(Int64(0)) { $0 + $1.size }
    }

    func saveAttachment(data: Data, name: String, mime: String, dur: Int) -> AttachmentMeta {
        let id = UUID().uuidString.replacingOccurrences(of: "-", with: "")
        let meta = AttachmentMeta(id: id, name: name, size: Int64(data.count), mime: mime, dur: dur)
        try? data.write(to: attachmentURL(id), options: .atomic)
        lock.lock()
        state.attachments[id] = meta
        persistLocked()
        lock.unlock()
        return meta
    }

    @discardableResult
    func sendMessage(sender: String, recipient: String, kind: String, text: String, fileId: String?) -> Int64 {
        let meta = fileId.flatMap { attachmentMeta($0) }
        lock.lock()
        let id = state.nextMessageId
        state.nextMessageId += 1
        let msg = MailMessage(
            id: id,
            sender: sender,
            recipient: recipient,
            kind: kind,
            text: text,
            fileId: fileId,
            fileName: meta?.name,
            fileSize: meta?.size,
            fileDur: (meta?.dur ?? 0) > 0 ? meta?.dur : nil,
            timestamp: Date().timeIntervalSince1970 * 1000,
            isRead: false,
            isDeleted: false
        )
        state.messages.append(msg)
        persistLocked()
        lock.unlock()
        return id
    }

    func markRead(me: String, peer: String) {
        lock.lock()
        var changed = false
        for i in state.messages.indices where state.messages[i].sender == peer && state.messages[i].recipient == me && !state.messages[i].isRead {
            state.messages[i].isRead = true
            changed = true
        }
        if changed { persistLocked() }
        lock.unlock()
    }

    func messageSender(id: Int64) -> String? {
        lock.lock(); defer { lock.unlock() }
        return state.messages.first { $0.id == id }?.sender
    }

    @discardableResult
    func deleteMessage(me: String, id: Int64, isAdmin: Bool) -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard let idx = state.messages.firstIndex(where: { $0.id == id }) else { return false }
        if !isAdmin && state.messages[idx].sender != me { return false }
        state.messages[idx].isDeleted = true
        if let fileId = state.messages[idx].fileId {
            try? FileManager.default.removeItem(at: mailDir.appendingPathComponent(fileId + ".bin"))
            state.attachments.removeValue(forKey: fileId)
        }
        persistLocked()
        return true
    }

    func messages(me: String, peer: String, after: Int64) -> ([[String: Any]], [Int64]) {
        lock.lock(); defer { lock.unlock() }
        var list: [[String: Any]] = []
        var deleted: [Int64] = []
        for m in state.messages where m.id > after {
            let pair = (m.sender == me && m.recipient == peer) || (m.sender == peer && m.recipient == me)
            if !pair { continue }
            if m.isDeleted {
                deleted.append(m.id)
                continue
            }
            var obj: [String: Any] = [
                "id": m.id,
                "mine": m.sender == me,
                "kind": m.kind,
                "text": m.text,
                "t": Int64(m.timestamp),
                "read": m.isRead
            ]
            if let fileId = m.fileId {
                var f: [String: Any] = [
                    "id": fileId,
                    "name": m.fileName ?? "file",
                    "size": m.fileSize ?? 0
                ]
                if let dur = m.fileDur, dur > 0 { f["dur"] = dur }
                obj["file"] = f
            }
            list.append(obj)
        }
        return (list, deleted)
    }

    func peerIds(for me: String) -> [String] {
        lock.lock(); defer { lock.unlock() }
        var set = Set<String>()
        for m in state.messages where !m.isDeleted {
            if m.sender == me { set.insert(m.recipient) }
            if m.recipient == me { set.insert(m.sender) }
        }
        return Array(set)
    }

    func unreadCount(from peer: String, to me: String) -> Int {
        lock.lock(); defer { lock.unlock() }
        return state.messages.filter { $0.sender == peer && $0.recipient == me && !$0.isRead && !$0.isDeleted }.count
    }

    func lastMessage(me: String, peer: String) -> [String: Any]? {
        lock.lock(); defer { lock.unlock() }
        let match = state.messages.last { !$0.isDeleted && (($0.sender == me && $0.recipient == peer) || ($0.sender == peer && $0.recipient == me)) }
        guard let m = match else { return nil }
        let preview: String
        if m.kind == "text" { preview = m.text }
        else if m.kind == "voice" { preview = "Голосовое сообщение" }
        else { preview = "Файл" }
        return ["t": Int64(m.timestamp), "kind": m.kind, "preview": preview]
    }
}
