import SwiftUI

@MainActor
final class AgentEnvironment: ObservableObject {
    @Published var baseURLString: String {
        didSet { persist(baseURLString) }
    }
    @Published var accessToken: String? {
        didSet { persistAuth() }
    }
    @Published var refreshToken: String? {
        didSet { persistAuth() }
    }
    @Published var currentUser: String? {
        didSet { persistAuth() }
    }

    private let storageKey = "agent.base.url"
    private let accessKey = "agent.auth.access"
    private let refreshKey = "agent.auth.refresh"
    private let userKey = "agent.auth.user"

    init(defaultURL: String = "http://localhost:8000") {
        let saved = UserDefaults.standard.string(forKey: storageKey)
        let candidate = saved?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let candidate, !candidate.isEmpty {
            baseURLString = candidate
        } else {
            baseURLString = defaultURL
            persist(defaultURL)
        }
        accessToken = UserDefaults.standard.string(forKey: accessKey)
        refreshToken = UserDefaults.standard.string(forKey: refreshKey)
        currentUser = UserDefaults.standard.string(forKey: userKey)
    }

    var baseURL: URL {
        URL(string: baseURLString) ?? URL(string: "http://localhost:8000")!
    }

    var api: AgentAPI {
        AgentAPI(baseURL: baseURL, tokenProvider: { [weak self] in self?.accessToken })
    }

    var isAuthenticated: Bool {
        guard let token = accessToken else { return false }
        return !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func login(userId: String, password: String) async throws {
        let tokens = try await AgentAPI(baseURL: baseURL).login(userId: userId, password: password)
        apply(tokens: tokens, userId: userId)
    }

    func logout() {
        accessToken = nil
        refreshToken = nil
        currentUser = nil
    }

    private func persist(_ value: String) {
        UserDefaults.standard.set(value, forKey: storageKey)
    }

    private func persistAuth() {
        UserDefaults.standard.set(accessToken, forKey: accessKey)
        UserDefaults.standard.set(refreshToken, forKey: refreshKey)
        UserDefaults.standard.set(currentUser, forKey: userKey)
    }

    private func apply(tokens: TokenResponse, userId: String) {
        accessToken = tokens.accessToken
        refreshToken = tokens.refreshToken
        currentUser = userId
    }
}
