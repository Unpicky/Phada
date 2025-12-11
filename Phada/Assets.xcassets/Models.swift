import Foundation

enum Role: String, Codable {
    case user
    case assistant
}

struct ChatMessage: Identifiable, Equatable {
    let id = UUID()
    let role: Role
    let text: String
    let timestamp: Date
}

struct Chunk: Decodable, Identifiable {
    let id = UUID()
    let text: String
    let source: String
    let distance: Double?
}

struct ChatResponse: Decodable {
    let answer: String
    let chunks: [Chunk]
}

struct PlanResponse: Decodable {
    let plan: String
}

struct TokenResponse: Decodable {
    let accessToken: String
    let refreshToken: String
    let tokenType: String
    let expiresIn: Int

    private enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case refreshToken = "refresh_token"
        case tokenType = "token_type"
        case expiresIn = "expires_in"
    }
}

struct ReminderCreateResponse: Decodable {
    let id: Int
    let note: String
    let run_at: String
}

struct ReminderListResponse: Decodable {
    let items: [Reminder]
}

struct Reminder: Identifiable, Decodable {
    let id: Int
    let name: String
    let runAt: Date
    let status: String
    let payload: [String: JSONValue]?
    let note: String?

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case run_at
        case status
        case payload
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int.self, forKey: .id)
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        let rawDate = try container.decode(String.self, forKey: .run_at)
        runAt = parseAgentDate(rawDate)
        status = try container.decodeIfPresent(String.self, forKey: .status) ?? "pending"
        payload = try container.decodeIfPresent([String: JSONValue].self, forKey: .payload)
        if let payloadNote = payload?["note"]?.stringValue {
            note = payloadNote
        } else if !name.isEmpty {
            note = name
        } else {
            note = nil
        }
    }
}

struct LogResponse: Decodable {
    let items: [LogEntry]
}

struct LogEntry: Identifiable, Decodable {
    let id: Int
    let ts: Date
    let level: String
    let message: String
    let meta: [String: JSONValue]

    private enum CodingKeys: String, CodingKey {
        case id
        case ts
        case level
        case message
        case meta
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int.self, forKey: .id)
        let rawTs = try container.decode(Double.self, forKey: .ts)
        ts = Date(timeIntervalSince1970: rawTs)
        level = try container.decode(String.self, forKey: .level)
        message = try container.decode(String.self, forKey: .message)
        meta = try container.decodeIfPresent([String: JSONValue].self, forKey: .meta) ?? [:]
    }
}

struct MemoryResponse: Decodable {
    let items: [MemoryMessage]
}

struct MemoryMessage: Identifiable, Decodable {
    let id: Int
    let ts: Date
    let role: String
    let content: String

    private enum CodingKeys: String, CodingKey {
        case id
        case ts
        case role
        case content
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int.self, forKey: .id)
        let rawTs = try container.decode(Double.self, forKey: .ts)
        ts = Date(timeIntervalSince1970: rawTs)
        role = try container.decode(String.self, forKey: .role)
        content = try container.decode(String.self, forKey: .content)
    }
}

struct UploadListResponse: Decodable {
    let items: [UploadRecord]
}

struct UploadRecord: Identifiable, Decodable, Equatable {
    let id: Int
    let docId: String
    let originalName: String
    let size: Int
    let chunkCount: Int
    let createdAt: Date
    let collection: String
    let storedPath: String

    private enum CodingKeys: String, CodingKey {
        case id
        case docId = "doc_id"
        case originalName = "original_name"
        case size
        case chunkCount = "chunk_count"
        case createdAt = "created_at"
        case collection
        case storedPath = "stored_path"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int.self, forKey: .id)
        docId = try container.decode(String.self, forKey: .docId)
        originalName = try container.decode(String.self, forKey: .originalName)
        size = try container.decode(Int.self, forKey: .size)
        chunkCount = try container.decode(Int.self, forKey: .chunkCount)
        collection = try container.decode(String.self, forKey: .collection)
        storedPath = (try? container.decode(String.self, forKey: .storedPath)) ?? ""
        let rawDate = try container.decode(Double.self, forKey: .createdAt)
        createdAt = Date(timeIntervalSince1970: rawDate)
    }
}

struct DeleteUploadResponse: Decodable {
    let status: String
    let docId: String
    let chunkCount: Int?

    private enum CodingKeys: String, CodingKey {
        case status
        case docId = "doc_id"
        case chunkCount = "chunk_count"
    }
}

private let iso8601WithMillis: ISO8601DateFormatter = {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return formatter
}()

func parseAgentDate(_ value: String) -> Date {
    if let dt = iso8601WithMillis.date(from: value) {
        return dt
    }
    let fallback = ISO8601DateFormatter()
    if let dt = fallback.date(from: value) {
        return dt
    }
    if let seconds = Double(value) {
        return Date(timeIntervalSince1970: seconds)
    }
    return Date()
}

enum JSONValue: Codable, CustomStringConvertible {
    case string(String)
    case number(Double)
    case bool(Bool)
    case object([String: JSONValue])
    case array([JSONValue])
    case null

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
            return
        }
        if let value = try? container.decode(Bool.self) {
            self = .bool(value)
            return
        }
        if let value = try? container.decode(Double.self) {
            self = .number(value)
            return
        }
        if let value = try? container.decode(String.self) {
            self = .string(value)
            return
        }
        if let value = try? container.decode([String: JSONValue].self) {
            self = .object(value)
            return
        }
        if let value = try? container.decode([JSONValue].self) {
            self = .array(value)
            return
        }
        throw DecodingError.dataCorrupted(DecodingError.Context(codingPath: decoder.codingPath, debugDescription: "Unsupported JSON value"))
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let value):
            try container.encode(value)
        case .number(let value):
            try container.encode(value)
        case .bool(let value):
            try container.encode(value)
        case .object(let value):
            try container.encode(value)
        case .array(let value):
            try container.encode(value)
        case .null:
            try container.encodeNil()
        }
    }

    var description: String {
        switch self {
        case .string(let value):
            return value
        case .number(let value):
            return String(value)
        case .bool(let value):
            return value ? "true" : "false"
        case .object(let dict):
            let inner = dict.map { "\($0): \($1)" }.joined(separator: ", ")
            return "{\(inner)}"
        case .array(let values):
            return "[\(values.map { $0.description }.joined(separator: ", "))]"
        case .null:
            return "null"
        }
    }

    var stringValue: String? {
        if case .string(let value) = self {
            return value
        }
        return nil
    }
}
