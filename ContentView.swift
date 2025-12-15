import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @EnvironmentObject private var env: AgentEnvironment

    var body: some View {
        TabView {
            TodayScreen(api: env.api)
                .id(env.baseURLString)
                .tabItem { Label("Today", systemImage: "sun.max") }
            UploadsScreen(api: env.api)
                .id(env.baseURLString)
                .tabItem { Label("Knowledge", systemImage: "tray.and.arrow.down") }
            RemindersScreen(api: env.api)
                .id(env.baseURLString)
                .tabItem { Label("Reminders", systemImage: "bell") }
            SettingsScreen()
                .tabItem { Label("Settings", systemImage: "gear") }
        }
    }
}

struct TodayScreen: View {
    @EnvironmentObject private var env: AgentEnvironment
    @StateObject private var remindersStore: RemindersStore
    @State private var planText: String = ""
    @State private var isPlanning = false
    @State private var planError: String?
    @State private var showingChat = false

    init(api: AgentAPI) {
        _remindersStore = StateObject(wrappedValue: RemindersStore(api: api))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header

                    planSection

                    remindersSection

                    knowledgeSection

                    Button {
                        showingChat = true
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Ask or adjust")
                                    .font(.headline)
                                Text("Chat with your agent, uses your Knowledge uploads.")
                                    .font(.subheadline)
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                            Image(systemName: "arrow.forward.circle.fill")
                                .font(.title2)
                                .foregroundColor(.accentColor)
                        }
                        .padding()
                        .background(.thinMaterial)
                        .cornerRadius(14)
                    }
                }
                .padding()
            }
            .navigationTitle("Today")
            .task { await remindersStore.refresh() }
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        Task { await remindersStore.refresh() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .disabled(remindersStore.isLoading)
                }
            }
            .sheet(isPresented: $showingChat) {
                NavigationStack {
                    ChatScreen(api: env.api)
                }
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(greeting())
                .font(.largeTitle).bold()
            Text("This app is where you talk to your personal agent about your day.")
                .foregroundColor(.secondary)
        }
    }

    private var planSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Here’s what we planned", systemImage: "checklist")
                    .font(.headline)
                Spacer()
                if isPlanning {
                    ProgressView()
                } else {
                    Button("Refresh") { generatePlan() }
                        .font(.subheadline)
                }
            }
            if !planText.isEmpty {
                PlanCard(plan: planText)
            } else {
                Text("No plan yet. Ask the agent to draft a short plan for today.")
                    .foregroundColor(.secondary)
                    .font(.subheadline)
            }
            if let planError {
                Text(planError)
                    .font(.footnote)
                    .foregroundColor(.red)
            }
        }
    }

    private var remindersSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Upcoming reminders", systemImage: "bell.fill")
                .font(.headline)
            if remindersStore.reminders.isEmpty {
                Text(remindersStore.isLoading ? "Loading..." : "No reminders yet")
                    .foregroundColor(.secondary)
            } else {
                ForEach(remindersStore.reminders.prefix(3)) { reminder in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(reminder.note ?? reminder.name)
                            .font(.subheadline).bold()
                        Text(relTime(reminder.runAt))
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .padding()
                    .background(Color.orange.opacity(0.08))
                    .cornerRadius(10)
                }
            }
        }
    }

    private var knowledgeSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Knowledge", systemImage: "tray.and.arrow.down")
                .font(.headline)
            Text("Your uploads power the answers. Add more in Knowledge to improve context.")
                .font(.subheadline)
                .foregroundColor(.secondary)
        }
    }

    private func greeting() -> String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 5..<12: return "Good morning"
        case 12..<17: return "Good afternoon"
        case 17..<22: return "Good evening"
        default: return "Welcome back"
        }
    }

    private func relTime(_ date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        return formatter.localizedString(for: date, relativeTo: Date())
    }

    private func generatePlan() {
        guard !isPlanning else { return }
        planError = nil
        isPlanning = true
        Task {
            do {
                let response = try await env.api.createPlan(description: "help me organize my day", window: "today")
                await MainActor.run {
                    planText = response.plan
                }
            } catch {
                await MainActor.run {
                    planError = error.localizedDescription
                }
            }
            await MainActor.run { isPlanning = false }
        }
    }
}

struct ChatScreen: View {
    @StateObject private var store: ChatStore
    @State private var draft = ""
    @State private var planInput = ""
    @FocusState private var inputFocused: Bool

    init(api: AgentAPI) {
        _store = StateObject(wrappedValue: ChatStore(api: api))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(store.messages) { message in
                            ChatBubble(message: message)
                        }
                    }
                }

                if !store.chunks.isEmpty {
                    ContextList(chunks: store.chunks)
                }

                if !store.planText.isEmpty {
                    PlanCard(plan: store.planText)
                }

                if let error = store.lastError {
                    Text(error)
                        .font(.footnote)
                        .foregroundColor(.red)
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("Answers use your Knowledge uploads when relevant.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    HStack {
                        TextField("Ask anything", text: $draft, axis: .vertical)
                            .textFieldStyle(.roundedBorder)
                            .focused($inputFocused)
                        Button(action: sendDraft) {
                            if store.isSending {
                                ProgressView()
                            } else {
                                Image(systemName: "paperplane.fill")
                            }
                        }
                        .disabled(store.isSending)
                    }

                    HStack {
                        TextField("Plan for tomorrow?", text: $planInput)
                            .textFieldStyle(.roundedBorder)
                        Button("Plan") {
                            Task { await store.generatePlan(for: planInput) }
                        }
                        .disabled(store.isPlanning)
                    }
                }
            }
            .padding()
            .navigationTitle("Agent")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Reset") { store.reset() }
                }
            }
        }
    }

    private func sendDraft() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        draft = ""
        Task { await store.send(text) }
    }
}

struct UploadsScreen: View {
    @StateObject private var store: UploadsStore
    @State private var showImporter = false

    init(api: AgentAPI) {
        _store = StateObject(wrappedValue: UploadsStore(api: api))
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        showImporter = true
                    } label: {
                        HStack {
                            Image(systemName: "square.and.arrow.up")
                            Text(store.isUploading ? "Uploading..." : "Upload PDF/TXT")
                            Spacer()
                            if store.isUploading {
                                ProgressView()
                            }
                        }
                    }
                    .disabled(store.isUploading || store.isLoading)
                } footer: {
                    Text("Files go to the base collection. Supported: PDF, EPUB, TXT.")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }

                Section("Files") {
                    if store.uploads.isEmpty {
                        Text(store.isLoading ? "Loading..." : "No uploads yet")
                            .foregroundColor(.secondary)
                    }
                    ForEach(store.uploads) { upload in
                        HStack(alignment: .top, spacing: 10) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(upload.originalName)
                                    .font(.headline)
                                HStack(spacing: 8) {
                                    Text("\(upload.chunkCount) chunks")
                                    Text(sizeLabel(upload.size))
                                    Text(upload.collection)
                                }
                                .font(.caption)
                                .foregroundColor(.secondary)
                                Text(upload.createdAt, style: .relative)
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                            if store.deleting.contains(upload.docId) {
                                ProgressView()
                            }
                        }
                        .swipeActions {
                            Button(role: .destructive) {
                                Task { await store.delete(record: upload) }
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                            .disabled(store.deleting.contains(upload.docId))
                        }
                    }
                }
            }
            .navigationTitle("Knowledge")
            .task { await store.refresh() }
            .refreshable { await store.refresh() }
            .fileImporter(
                isPresented: $showImporter,
                allowedContentTypes: [.pdf, .plainText, .epub],
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case .success(let urls):
                    if let url = urls.first {
                        Task { await store.upload(fileURL: url) }
                    }
                case .failure(let error):
                    store.lastError = error.localizedDescription
                }
            }
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(action: { Task { await store.refresh() } }) {
                        Image(systemName: "arrow.clockwise")
                    }
                    .disabled(store.isLoading)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if let error = store.lastError {
                    Text(error)
                        .padding(8)
                        .background(Color.red.opacity(0.1))
                        .foregroundColor(.red)
                        .cornerRadius(8)
                        .padding()
                }
            }
        }
    }

    private func sizeLabel(_ bytes: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }
}

struct RemindersScreen: View {
    @StateObject private var store: RemindersStore
    @State private var note = ""
    @State private var runAt = Date().addingTimeInterval(300)
    @State private var useTime = false

    init(api: AgentAPI) {
        _store = StateObject(wrappedValue: RemindersStore(api: api))
    }

    var body: some View {
        NavigationStack {
            List {
                Section("New reminder") {
                    TextField("Note", text: $note)
                    Toggle("Custom time", isOn: $useTime)
                    if useTime {
                        DatePicker("Run at", selection: $runAt)
                    }
                    Button(action: addReminder) {
                        if store.isLoading {
                            ProgressView()
                        } else {
                            Label("Create", systemImage: "plus")
                        }
                    }
                    .disabled(store.isLoading)
                }

                Section("Scheduled") {
                    if store.reminders.isEmpty {
                        Text("No reminders yet")
                            .foregroundColor(.secondary)
                    }
                    ForEach(store.reminders) { reminder in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(reminder.note ?? reminder.name)
                                .font(.headline)
                            HStack {
                                Label(reminder.status.capitalized, systemImage: "clock")
                                Spacer()
                                Text(reminder.runAt, style: .relative)
                            }
                            .font(.footnote)
                            .foregroundColor(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("Reminders")
            .task { await store.refresh() }
            .refreshable { await store.refresh() }
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    if store.isLoading {
                        ProgressView()
                    } else {
                        Button(action: { Task { await store.refresh() } }) {
                            Image(systemName: "arrow.clockwise")
                        }
                    }
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if let error = store.lastError {
                    Text(error)
                        .padding(8)
                        .background(Color.red.opacity(0.1))
                        .foregroundColor(.red)
                        .cornerRadius(8)
                        .padding()
                }
            }
        }
    }

    private func addReminder() {
        let when = useTime ? runAt : nil
        let text = note
        note = ""
        Task {
            await store.create(note: text, runAt: when)
        }
    }
}

struct LogsScreen: View {
    @StateObject private var stream: LogStream

    init(api: AgentAPI) {
        _stream = StateObject(wrappedValue: LogStream(api: api))
    }

    var body: some View {
        NavigationStack {
            List(stream.entries) { entry in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(entry.level)
                            .font(.caption)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(levelColor(entry.level).opacity(0.15))
                            .foregroundColor(levelColor(entry.level))
                            .cornerRadius(6)
                        Spacer()
                        Text(entry.ts, style: .time)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    Text(entry.message)
                        .font(.subheadline)
                    if !entry.meta.isEmpty {
                        Text(entry.meta.map { "\($0.key): \($0.value)" }.joined(separator: ", "))
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    }
                }
                .padding(.vertical, 4)
            }
            .navigationTitle("Logs")
            .onAppear {
                stream.start()
                Task { await stream.reloadOnce() }
            }
            .onDisappear { stream.stop() }
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(action: { Task { await stream.reloadOnce() } }) {
                        Image(systemName: "arrow.clockwise")
                    }
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if let error = stream.lastError {
                    Text(error)
                        .padding(8)
                        .background(Color.red.opacity(0.1))
                        .foregroundColor(.red)
                        .cornerRadius(8)
                        .padding()
                }
            }
        }
    }

    private func levelColor(_ level: String) -> Color {
        switch level.lowercased() {
        case "warning": return .orange
        case "error": return .red
        default: return .blue
        }
    }
}

struct SettingsScreen: View {
    @EnvironmentObject private var env: AgentEnvironment
    @State private var urlText: String = ""
    @State private var userId: String = ""
    @State private var password: String = ""
    @State private var isLoggingIn = false
    @State private var authError: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("API base URL") {
                    TextField("http://192.168.0.10:8000", text: $urlText)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Text("Use your LAN IP so the device can reach the agent.")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
                Section("Аккаунт") {
                    if let current = env.currentUser, env.isAuthenticated {
                        Label("Вход выполнен как \(current)", systemImage: "checkmark.seal.fill")
                            .foregroundColor(.green)
                    }
                    TextField("user_id", text: $userId)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("Пароль", text: $password)
                    HStack {
                        Button(action: login) {
                            if isLoggingIn {
                                ProgressView()
                            } else {
                                Label("Войти", systemImage: "person.crop.circle.badge.checkmark")
                            }
                        }
                        .disabled(isLoggingIn || userId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                        Button(role: .destructive, action: env.logout) {
                            Label("Выйти", systemImage: "rectangle.portrait.and.arrow.right")
                        }
                        .disabled(!env.isAuthenticated)
                    }
                    if let authError {
                        Text(authError)
                            .font(.footnote)
                            .foregroundColor(.red)
                    }
                }
            }
            .navigationTitle("Settings")
            .onAppear {
                urlText = env.baseURLString
                userId = env.currentUser ?? ""
            }
            .onDisappear { applyChange() }
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Save", action: applyChange)
                }
            }
        }
    }

    private func applyChange() {
        let trimmed = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        env.baseURLString = trimmed
    }

    private func login() {
        authError = nil
        let loginUser = userId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !loginUser.isEmpty else {
            authError = "Введите user_id"
            return
        }
        isLoggingIn = true
        Task {
            do {
                try await env.login(userId: loginUser, password: password)
                password = ""
            } catch {
                await MainActor.run {
                    authError = error.localizedDescription
                }
            }
            await MainActor.run { isLoggingIn = false }
        }
    }
}

struct ChatBubble: View {
    let message: ChatMessage

    var body: some View {
        HStack {
            if message.role == .assistant { Spacer() }
            VStack(alignment: .leading, spacing: 4) {
                Text(message.role == .user ? "You" : "Agent")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Text(message.text)
                    .padding(10)
                    .background(message.role == .user ? Color.blue.opacity(0.15) : Color.gray.opacity(0.15))
                    .foregroundColor(.primary)
                    .cornerRadius(12)
            }
            if message.role == .user { Spacer() }
        }
    }
}

struct ContextList: View {
    let chunks: [Chunk]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Context", systemImage: "doc.text.magnifyingglass")
                Spacer()
            }
            ForEach(chunks.prefix(3)) { chunk in
                VStack(alignment: .leading, spacing: 4) {
                    Text(chunk.text)
                        .font(.footnote)
                    HStack {
                        Text(chunk.source)
                        if let distance = chunk.distance {
                            Text(String(format: "%.3f", distance))
                        }
                    }
                    .font(.caption2)
                    .foregroundColor(.secondary)
                }
                .padding(8)
                .background(Color.orange.opacity(0.08))
                .cornerRadius(8)
            }
        }
        .padding()
        .background(Color.orange.opacity(0.05))
        .cornerRadius(12)
    }
}

struct PlanCard: View {
    let plan: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Plan", systemImage: "checklist")
                .font(.headline)
            Text(plan)
                .font(.subheadline)
                .multilineTextAlignment(.leading)
        }
        .padding()
        .background(Color.green.opacity(0.08))
        .cornerRadius(12)
    }
}
