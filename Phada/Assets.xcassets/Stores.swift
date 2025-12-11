import Foundation
import SwiftUI

@MainActor
final class ChatStore: ObservableObject {
    @Published var messages: [ChatMessage] = []
    @Published var chunks: [Chunk] = []
    @Published var planText: String = ""
    @Published var isSending = false
    @Published var isPlanning = false
    @Published var lastError: String?

    private let api: AgentAPI

    init(api: AgentAPI) {
        self.api = api
    }

    func send(_ text: String) async {
        let question = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, !isSending else { return }
        messages.append(ChatMessage(role: .user, text: question, timestamp: Date()))
        isSending = true
        lastError = nil
        do {
            let response = try await api.sendChat(question: question)
            messages.append(ChatMessage(role: .assistant, text: response.answer, timestamp: Date()))
            chunks = response.chunks
        } catch {
            lastError = error.localizedDescription
        }
        isSending = false
    }

    func generatePlan(for description: String, window: String = "tomorrow") async {
        let trimmed = description.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isPlanning else { return }
        isPlanning = true
        lastError = nil
        do {
            let plan = try await api.createPlan(description: trimmed, window: window)
            planText = plan.plan
        } catch {
            lastError = error.localizedDescription
        }
        isPlanning = false
    }

    func reset() {
        messages.removeAll()
        chunks.removeAll()
        planText = ""
        lastError = nil
        isSending = false
        isPlanning = false
    }
}

@MainActor
final class RemindersStore: ObservableObject {
    @Published var reminders: [Reminder] = []
    @Published var isLoading = false
    @Published var lastError: String?

    private let api: AgentAPI

    init(api: AgentAPI) {
        self.api = api
    }

    func refresh() async {
        guard !isLoading else { return }
        isLoading = true
        lastError = nil
        do {
            reminders = try await api.fetchReminders()
        } catch {
            lastError = error.localizedDescription
        }
        isLoading = false
    }

    func create(note: String, runAt: Date?) async {
        guard !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        isLoading = true
        do {
            _ = try await api.createReminder(note: note, runAt: runAt)
            reminders = try await api.fetchReminders()
        } catch {
            lastError = error.localizedDescription
        }
        isLoading = false
    }
}

@MainActor
final class LogStream: ObservableObject {
    @Published var entries: [LogEntry] = []
    @Published var isStreaming = false
    @Published var lastError: String?

    private let api: AgentAPI
    private let decoder = JSONDecoder()
    private var task: URLSessionWebSocketTask?

    init(api: AgentAPI) {
        self.api = api
    }

    func start() {
        stop()
        lastError = nil
        do {
            let request = try api.webSocketRequest(path: "/ws/logs")
            task = api.session.webSocketTask(with: request)
            task?.resume()
            isStreaming = true
            listen()
        } catch {
            lastError = error.localizedDescription
        }
    }

    func stop() {
        task?.cancel(with: .goingAway, reason: nil)
        task = nil
        isStreaming = false
    }

    func reloadOnce() async {
        do {
            entries = try await api.fetchLogs()
        } catch {
            lastError = error.localizedDescription
        }
    }

    private func listen() {
        task?.receive { [weak self] result in
            guard let self else { return }
            switch result {
            case .failure(let error):
                Task { @MainActor in
                    self.lastError = error.localizedDescription
                    self.isStreaming = false
                }
            case .success(let message):
                if let data = self.normalize(message) {
                    Task { @MainActor in self.applyPayload(data) }
                }
                self.listen()
            }
        }
    }

    private func applyPayload(_ data: Data) {
        if let payload = try? decoder.decode(LogResponse.self, from: data) {
            // prepend newest entries
            let merged = (payload.items + entries).sorted { $0.ts > $1.ts }
            entries = Array(merged.prefix(200))
            return
        }
    }

    private func normalize(_ message: URLSessionWebSocketTask.Message) -> Data? {
        switch message {
        case .data(let data):
            return data
        case .string(let text):
            return text.data(using: .utf8)
        @unknown default:
            return nil
        }
    }
}

@MainActor
final class UploadsStore: ObservableObject {
    @Published var uploads: [UploadRecord] = []
    @Published var isLoading = false
    @Published var isUploading = false
    @Published var deleting: Set<String> = []
    @Published var lastError: String?

    private let api: AgentAPI
    private let allowedExtensions: Set<String> = ["pdf", "txt", "epub"]

    init(api: AgentAPI) {
        self.api = api
    }

    func refresh() async {
        guard !isLoading else { return }
        isLoading = true
        lastError = nil
        do {
            uploads = try await api.fetchUploads()
        } catch {
            lastError = error.localizedDescription
        }
        isLoading = false
    }

    func upload(fileURL: URL) async {
        guard !isUploading else { return }
        let ext = fileURL.pathExtension.lowercased()
        guard allowedExtensions.contains(ext) else {
            lastError = "Поддерживаются только PDF и TXT"
            return
        }

        isUploading = true
        lastError = nil
        do {
            let data = try loadData(fileURL)
            let record = try await api.uploadDocument(data: data, filename: fileURL.lastPathComponent)
            uploads.insert(record, at: 0)
        } catch {
            lastError = error.localizedDescription
        }
        isUploading = false
    }

    func delete(record: UploadRecord) async {
        guard !deleting.contains(record.docId) else { return }
        deleting.insert(record.docId)
        lastError = nil
        do {
            _ = try await api.deleteUpload(docId: record.docId)
            uploads.removeAll { $0.docId == record.docId }
        } catch {
            lastError = error.localizedDescription
        }
        deleting.remove(record.docId)
    }

    private func loadData(_ url: URL) throws -> Data {
        var needsStop = url.startAccessingSecurityScopedResource()
        defer {
            if needsStop {
                url.stopAccessingSecurityScopedResource()
            }
        }
        return try Data(contentsOf: url)
    }
}
