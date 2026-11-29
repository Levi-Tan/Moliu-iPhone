import Foundation

public struct Memo: Codable, Identifiable, Equatable, Sendable {
    public var name: String
    public var content: String
    public var createTime: String?
    public var displayTime: String?
    public var creator: String?
    public var visibility: String?
    public var pinned: Bool?
    public var state: String?
    public var tags: [String]?
    public var attachments: [MemoAttachment]?
    public var parent: String?
    public var space: String?
    public var id: String { name }
    public var date: Date { Self.parseDate(displayTime ?? createTime ?? "") ?? .distantPast }
    public var extractedTags: [String] {
        let expression = try? NSRegularExpression(pattern: #"(?:^|\s)#([^\s#]+)"#)
        let range = NSRange(content.startIndex..., in: content)
        let matches = expression?.matches(in: content, range: range) ?? []
        let parsed = matches.compactMap { Range($0.range(at: 1), in: content).map { String(content[$0]) } }
        return Array(Set((tags ?? []) + parsed)).sorted()
    }
    public static func parseDate(_ text: String) -> Date? {
        (try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(text)) ??
        (try? Date.ISO8601FormatStyle().parse(text))
    }
    public init(name: String, content: String, createTime: String? = nil, creator: String? = nil, visibility: String? = "PRIVATE", pinned: Bool? = false, space: String? = nil) {
        self.name = name; self.content = content; self.createTime = createTime
        self.creator = creator; self.visibility = visibility; self.pinned = pinned; self.space = space
    }
}

public struct MemosSpace: Codable, Identifiable, Equatable, Hashable, Sendable {
    public var name: String
    public var title: String
    public var description: String?
    public var currentUserRole: String?
    public var memberCount: Int?
    public var id: String { name }
    public init(name: String, title: String, description: String? = nil, currentUserRole: String? = nil, memberCount: Int? = nil) {
        self.name = name; self.title = title; self.description = description
        self.currentUserRole = currentUserRole; self.memberCount = memberCount
    }
}

public struct MemosUser: Codable, Equatable, Sendable {
    public var name: String
    public var username: String?
    public var displayName: String?
    public var avatarUrl: String?
    public var email: String?
    public var description: String?
    public var title: String { displayName.flatMap { $0.isEmpty ? nil : $0 } ?? username ?? name }
}

public struct UserGeneralSetting: Codable, Equatable, Sendable {
    public var locale: String?
    public var memoVisibility: String?
    public var theme: String?
    public init(locale: String? = nil, memoVisibility: String? = nil, theme: String? = nil) {
        self.locale = locale; self.memoVisibility = memoVisibility; self.theme = theme
    }
}

public struct PersonalAccessToken: Codable, Identifiable, Equatable, Sendable {
    public var name: String
    public var description: String?
    public var issuedAt: String?
    public var expiresAt: String?
    public var lastUsedAt: String?
    public var id: String { name }
}

public struct UserWebhook: Codable, Identifiable, Equatable, Sendable {
    public var name: String
    public var displayName: String?
    public var url: String
    public var id: String { name }
}

public struct StoredCookie: Codable, Sendable {
    public var name: String
    public var value: String
    public var domain: String
    public var path: String
    public var secure: Bool
    public var expires: Date?
    public init(_ cookie: HTTPCookie) {
        name = cookie.name; value = cookie.value; domain = cookie.domain
        path = cookie.path; secure = cookie.isSecure; expires = cookie.expiresDate
    }
    public var cookie: HTTPCookie? {
        var properties: [HTTPCookiePropertyKey: Any] = [.name: name, .value: value, .domain: domain, .path: path, .secure: secure ? "TRUE" : "FALSE"]
        if let expires { properties[.expires] = expires }
        return HTTPCookie(properties: properties)
    }
}

public struct Account: Codable, Sendable {
    public var server: URL
    public var api: String
    public var token: String
    public var passwordSession: Bool
    public var user: MemosUser
    public var cookies: [StoredCookie]
    public var key: String { server.absoluteString + "|" + user.name }
}

public struct PendingMemo: Codable, Identifiable, Sendable {
    public var id: String
    public var content: String
    public var createdAt: Date
    public var photos: [PendingPhoto]?
    public var visibility: String?
    public var space: String?
    public init(content: String, photos: [PendingPhoto] = [], visibility: String = "PRIVATE", space: String? = nil) {
        id = UUID().uuidString.lowercased().replacingOccurrences(of: "-", with: "")
        self.content = content; createdAt = Date()
        self.photos = photos
        self.visibility = visibility
        self.space = space
    }
}

public struct MemoAttachment: Codable, Identifiable, Equatable, Sendable {
    public var name: String
    public var filename: String
    public var type: String
    public var memo: String?
    public var externalLink: String?
    public var id: String { name }
}
public struct PendingPhoto: Codable, Identifiable, Equatable, Sendable {
    public var id: String
    public var data: Data
    public init(data: Data) {
        id = UUID().uuidString.lowercased().replacingOccurrences(of: "-", with: "")
        self.data = data
    }
}

public enum ClientError: LocalizedError, Equatable {
    case invalidServer
    case http(Int, String)
    case invalidResponse
    case unsupported
    public var errorDescription: String? {
        switch self {
        case .invalidServer: return "请输入完整的 Memos 地址，例如 https://memos.example.com。"
        case .http(let code, let message):
            if code == 401 { return "登录已过期，或账号、密码、令牌有误。请重新登录；本地记录会保留。" }
            if code == 403 { return "服务器拒绝了这次操作，请检查账号权限。" }
            return "服务器返回 \(code)：\(message.prefix(180))"
        case .invalidResponse: return "服务器响应不是预期的 Memos 数据，请检查服务地址与 API 版本。"
        case .unsupported: return "该服务器不支持已知的账号密码接口，请改用访问令牌。"
        }
    }
}
