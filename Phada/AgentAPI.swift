import Foundation

struct AgentAPI {
    let baseURL: URL
    let session: URLSession

    private let encoder: JSONEncoder
    private let decoder: JSONDecoder
    private let tokenProvider: () -> String?

    init(baseURL: URL, session: URLSession = .shared, tokenProvider: @escaping () -> String? = { nil }) {
        self.baseURL = baseURL
        self.session = session
        self.tokenProvider = tokenProvider
        encoder = JSONEncoder()
        encoder.outputFormatting = .prettyPrinted
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(AgentAPI.isoFormatter.string(from: date))
        }
        decoder = JSONDecoder()
    }

    enum APIError: Error, LocalizedError {
        case invalidURL
        case badStatus(Int, String)
        case decoding(Error)
        case network(Error)

        var errorDescription: String? {
            switch self {
            case .invalidURL:
                return "Invalid URL"
            case .badStatus(let code, let body):
                return "API error: \(code) \(body)"
            case .decoding(let error):
                return "Failed to decode response: \(error.localizedDescription)"
            case .network(let error):
                return "Network error: \(error.localizedDescription)"
            }
        }
    }

    func sendChat(question: String, topK: Int = 6, rerank: Bool = false, rerankCandidates: Int = 10) async throws -> ChatResponse {
        let payload = ChatPayload(question: question, top_k: topK, rerank: rerank, rerank_candidates: rerankCandidates)
        let data = try encoder.encode(payload)
        let request = try makeRequest(path: "/chat", method: "POST", body: data)
        return try await perform(request)
    }

    func createPlan(description: String, window: String = "tomorrow") async throws -> PlanResponse {
        let payload = PlanPayload(description: description, window: window)
        let data = try encoder.encode(payload)
        let request = try makeRequest(path: "/plan", method: "POST", body: data)
        return try await perform(request)
    }

    func login(userId: String, password: String) async throws -> TokenResponse {
        let payload = LoginPayload(user_id: userId, password: password)
        let data = try encoder.encode(payload)
        let request = try makeRequest(path: "/auth/login", method: "POST", body: data, attachToken: false)
        return try await perform(request)
    }

    func createReminder(note: String, runAt: Date?) async throws -> ReminderCreateResponse {
        let formatted = runAt.map { AgentAPI.isoFormatter.string(from: $0) }
        let payload = ReminderPayload(note: note, run_at: formatted)
        let data = try encoder.encode(payload)
        let request = try makeRequest(path: "/reminders", method: "POST", body: data)
        return try await perform(request)
    }

    func fetchReminders(limit: Int = 50) async throws -> [Reminder] {
        let url = try buildURL(path: "/reminders", queryItems: [URLQueryItem(name: "limit", value: String(limit))])
        var request = URLRequest(url: url)
        attachAuthHeader(&request)
        let response: ReminderListResponse = try await perform(request)
        return response.items
    }

    func fetchLogs(limit: Int = 200) async throws -> [LogEntry] {
        let url = try buildURL(path: "/logs", queryItems: [URLQueryItem(name: "limit", value: String(limit))])
        var request = URLRequest(url: url)
        attachAuthHeader(&request)
        let response: LogResponse = try await perform(request)
        return response.items
    }

    func fetchMemory(limit: Int = 50) async throws -> [MemoryMessage] {
        let url = try buildURL(path: "/memory/messages", queryItems: [URLQueryItem(name: "limit", value: String(limit))])
        var request = URLRequest(url: url)
        attachAuthHeader(&request)
        let response: MemoryResponse = try await perform(request)
        return response.items
    }

    func fetchUploads(limit: Int = 200) async throws -> [UploadRecord] {
        let url = try buildURL(path: "/uploads", queryItems: [URLQueryItem(name: "limit", value: String(limit))])
        var request = URLRequest(url: url)
        attachAuthHeader(&request)
        let response: UploadListResponse = try await perform(request)
        return response.items
    }

    func uploadDocument(
        data: Data,
        filename: String,
        chunkSize: Int = 350,
        chunkOverlap: Int = 60
    ) async throws -> UploadRecord {
        let query = [
            URLQueryItem(name: "chunk_size", value: String(chunkSize)),
            URLQueryItem(name: "chunk_overlap", value: String(chunkOverlap)),
        ]
        let url = try buildURL(path: "/uploads", queryItems: query)
        var request = URLRequest(url: url)
        request.httpMethod = "POST"

        let boundary = "Boundary-\(UUID().uuidString)"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.httpBody = buildMultipartBody(
            boundary: boundary,
            name: "file",
            filename: filename,
            mimeType: mimeType(for: filename),
            data: data
        )
        attachAuthHeader(&request)
        return try await perform(request)
    }

    func deleteUpload(docId: String) async throws -> DeleteUploadResponse {
        let url = try buildURL(path: "/uploads/\(docId)")
        var request = URLRequest(url: url)
        request.httpMethod = "DELETE"
        attachAuthHeader(&request)
        return try await perform(request)
    }

    func webSocketURL(path: String) -> URL {
        var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) ?? URLComponents()
        let normalizedPath = path.hasPrefix("/") ? path : "/\(path)"
        let basePath = baseURL.path == "/" ? "" : baseURL.path
        components.path = basePath + normalizedPath
        if components.scheme == "https" {
            components.scheme = "wss"
        } else {
            components.scheme = "ws"
        }
        return components.url ?? baseURL
    }

    func webSocketRequest(path: String) throws -> URLRequest {
        let url = try buildURL(path: path)
        var request = URLRequest(url: url)
        attachAuthHeader(&request)
        return request
    }

    private func perform<T: Decodable>(_ request: URLRequest) async throws -> T {
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw APIError.invalidURL
            }
            guard (200..<300).contains(http.statusCode) else {
                let body = String(data: data, encoding: .utf8) ?? ""
                throw APIError.badStatus(http.statusCode, body)
            }
            do {
                return try decoder.decode(T.self, from: data)
            } catch {
                throw APIError.decoding(error)
            }
        } catch let apiError as APIError {
            throw apiError
        } catch {
            throw APIError.network(error)
        }
    }

    private func makeRequest(path: String, method: String, body: Data? = nil, attachToken: Bool = true) throws -> URLRequest {
        let url = try buildURL(path: path)
        var request = URLRequest(url: url)
        request.httpMethod = method
        if body != nil {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        request.httpBody = body
        if attachToken {
            attachAuthHeader(&request)
        }
        return request
    }

    private func buildURL(path: String, queryItems: [URLQueryItem] = []) throws -> URL {
        var components = URLComponents()
        components.scheme = baseURL.scheme
        components.host = baseURL.host
        components.port = baseURL.port
        let normalizedPath = path.hasPrefix("/") ? path : "/\(path)"
        let basePath = baseURL.path == "/" ? "" : baseURL.path
        components.path = basePath + normalizedPath
        components.queryItems = queryItems.isEmpty ? nil : queryItems
        guard let url = components.url else { throw APIError.invalidURL }
        return url
    }

    private func buildMultipartBody(boundary: String, name: String, filename: String, mimeType: String, data: Data) -> Data {
        var body = Data()
        let lineBreak = "\r\n"
        body.append("--\(boundary)\(lineBreak)")
        body.append("Content-Disposition: form-data; name=\"\(name)\"; filename=\"\(filename)\"\(lineBreak)")
        body.append("Content-Type: \(mimeType)\(lineBreak)\(lineBreak)")
        body.append(data)
        body.append("\(lineBreak)--\(boundary)--\(lineBreak)")
        return body
    }

    private func mimeType(for filename: String) -> String {
        let lower = filename.lowercased()
        if lower.hasSuffix(".pdf") { return "application/pdf" }
        if lower.hasSuffix(".epub") { return "application/epub+zip" }
        if lower.hasSuffix(".txt") { return "text/plain" }
        return "application/octet-stream"
    }

    private static let isoFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private func attachAuthHeader(_ request: inout URLRequest) {
        guard let token = tokenProvider()?.trimmingCharacters(in: .whitespacesAndNewlines), !token.isEmpty else {
            return
        }
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    }
}

private extension Data {
    mutating func append(_ string: String) {
        if let data = string.data(using: .utf8) {
            append(data)
        }
    }
}

private struct ChatPayload: Encodable {
    let question: String
    let top_k: Int
    let rerank: Bool
    let rerank_candidates: Int
}

private struct PlanPayload: Encodable {
    let description: String
    let window: String
}

private struct ReminderPayload: Encodable {
    let note: String
    let run_at: String?
}

private struct LoginPayload: Encodable {
    let user_id: String
    let password: String
}
