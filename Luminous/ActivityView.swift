import SwiftUI

enum ActivityKind: String, CaseIterable, Identifiable {
    case commits = "Commits"
    case issues = "Issues"
    case pullRequests = "PRs"

    var id: String { rawValue }
}

struct ActivityView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL

    @State private var kind: ActivityKind = .commits
    @State private var commits: [FeedCommit] = []
    @State private var issues: [IssueItem] = []
    @State private var pullRequests: [IssueItem] = []
    @State private var state: LoadState = .loading
    @State private var errorText: String?
    @State private var didLoad = false

    var body: some View {
        NavigationStack {
            ZStack {
                content
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .containerBackground(for: .navigation) { AppBackground() }
            .navigationTitle("Actividad")
            .task {
                guard !didLoad else { return }
                didLoad = true
                await load()
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch state {
        case .loading:
            ProgressView("Cargando actividad...")
        case .failed(let message):
            ErrorView(message: message) {
                Task { await load() }
            }
        case .empty:
            EmptyStateView(
                icon: "waveform.path.ecg",
                title: "Sin actividad",
                subtitle: "No hay commits, issues ni PRs recientes en tus repositorios."
            )
        case .loaded:
            VStack(spacing: 8) {
                Picker("Tipo", selection: $kind) {
                    ForEach(ActivityKind.allCases) { option in
                        Text(option.rawValue).tag(option)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)

                if let errorText {
                    Text(errorText)
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal)
                }

                List {
                    switch kind {
                    case .commits:
                        if commits.isEmpty {
                            unsupported("Sin commits recientes", icon: "arrow.triangle.branch", detail: "No hay commits tuyos recientes.")
                        }
                        ForEach(commits) { commit in
                            Button {
                                if let url = URL(string: commit.htmlURL) { openURL(url) }
                            } label: {
                                GlassCard(cornerRadius: 18, padding: 14) {
                                    FeedCommitRow(commit: commit)
                                }
                            }
                            .buttonStyle(.plain)
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets(top: 5, leading: 16, bottom: 5, trailing: 16))
                        }

                    case .issues:
                        if issues.isEmpty {
                            unsupported("Sin issues abiertas", icon: "smallcircle.filled.circle", detail: "Ninguno de tus repos tiene issues abiertas.")
                        }
                        ForEach(issues) { issue in
                            Button {
                                if let url = URL(string: issue.htmlURL) { openURL(url) }
                            } label: {
                                GlassCard(cornerRadius: 18, padding: 14) {
                                    IssueFeedRow(issue: issue)
                                }
                            }
                            .buttonStyle(.plain)
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets(top: 5, leading: 16, bottom: 5, trailing: 16))
                        }

                    case .pullRequests:
                        if pullRequests.isEmpty {
                            unsupported("Sin pull requests abiertas", icon: "arrow.triangle.pull", detail: "Ninguno de tus repos tiene PRs abiertas.")
                        }
                        ForEach(pullRequests) { pr in
                            Button {
                                if let url = URL(string: pr.htmlURL) { openURL(url) }
                            } label: {
                                GlassCard(cornerRadius: 18, padding: 14) {
                                    IssueFeedRow(issue: pr)
                                }
                            }
                            .buttonStyle(.plain)
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets(top: 5, leading: 16, bottom: 5, trailing: 16))
                        }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
            .refreshable { await load() }
        }
    }

    @ViewBuilder
    private func unsupported(_ title: String, icon: String, detail: String) -> some View {
        GlassCard(cornerRadius: 20, padding: 10) {
            EmptyStateView(icon: icon, title: title, subtitle: detail)
        }
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .listRowInsets(EdgeInsets(top: 5, leading: 16, bottom: 5, trailing: 16))
    }

    // MARK: - Carga

    private func load() async {
        guard GitHubService.shared.hasToken else {
            state = .failed("Pega tu token de GitHub en Ajustes.")
            return
        }

        // Si se abre la pestaña antes de que termine la carga del perfil, se espera sin fallar.
        var waited = 0
        while model.login.isEmpty && waited < 30 {
            try? await Task.sleep(for: .milliseconds(200))
            waited += 1
        }
        guard !model.login.isEmpty else {
            state = .failed("No se pudo leer el perfil de GitHub.")
            return
        }

        state = .loading
        errorText = nil

        do {
            let items = try await GitHubService.shared.fetchRecentCommits(login: model.login)
            commits = Self.makeCommits(from: items)
        } catch {
            commits = []
            errorText = error.localizedDescription
        }

        do {
            let items = try await loadRepoIssues()
            issues = items
                .filter { !$0.isPullRequest }
                .sorted { (DateFormatting.parse($0.updatedAt) ?? .distantPast) > (DateFormatting.parse($1.updatedAt) ?? .distantPast) }
            pullRequests = items
                .filter { $0.isPullRequest }
                .sorted { (DateFormatting.parse($0.updatedAt) ?? .distantPast) > (DateFormatting.parse($1.updatedAt) ?? .distantPast) }
        } catch {
            issues = []
            pullRequests = []
            if errorText == nil {
                errorText = error.localizedDescription
            }
        }

        state = (commits.isEmpty && issues.isEmpty && pullRequests.isEmpty) ? .empty : .loaded
    }

    /// Issues y PRs abiertos de los repos que declaran alguno (así se evita pedir 30 repos en balde).
    private func loadRepoIssues() async throws -> [IssueItem] {
        let targets = model.repos
            .filter { $0.openIssuesCount > 0 }
            .sorted { ($0.pushedAt ?? "") > ($1.pushedAt ?? "") }

        guard !targets.isEmpty else { return [] }

        var all: [IssueItem] = []
        for batch in targets.chunked(into: 5) {
            await withTaskGroup(of: [IssueItem].self) { group in
                for repo in batch {
                    group.addTask {
                        (try? await GitHubService.shared.fetchIssues(fullName: repo.fullName)) ?? []
                    }
                }
                for await items in group {
                    all.append(contentsOf: items)
                }
            }
        }
        return all
    }

    private static func makeCommits(from items: [CommitSearchItem]) -> [FeedCommit] {
        items
            .map { item in
                FeedCommit(
                    id: "\(item.repository.fullName)-\(item.sha)",
                    repoName: item.repository.fullName,
                    message: item.commit.message.components(separatedBy: "\n").first ?? item.commit.message,
                    date: DateFormatting.parse(item.commit.author?.date) ?? .distantPast,
                    htmlURL: item.htmlURL
                )
            }
            .sorted { $0.date > $1.date }
    }
}

// MARK: - Filas del feed

struct FeedCommitRow: View {
    let commit: FeedCommit

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "arrow.triangle.branch")
                .foregroundStyle(.white.opacity(0.6))
            VStack(alignment: .leading, spacing: 3) {
                Text(commit.message)
                    .font(.subheadline)
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                HStack(spacing: 6) {
                    Text(commit.repoName)
                    Text("·")
                    Text(commit.date.formatted(.relative(presentation: .named)))
                }
                .font(.caption)
                .foregroundStyle(.white.opacity(0.7))
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }
}

struct IssueFeedRow: View {
    let issue: IssueItem

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: issue.isPullRequest ? "arrow.triangle.pull" : "smallcircle.filled.circle")
                .foregroundStyle(issue.isPullRequest ? .purple : .green)
            VStack(alignment: .leading, spacing: 3) {
                Text(issue.title)
                    .font(.subheadline)
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                HStack(spacing: 6) {
                    Text("\(issue.repoFullName)#\(issue.number)")
                    Text("·")
                    Text(DateFormatting.relative(issue.updatedAt))
                }
                .font(.caption)
                .foregroundStyle(.white.opacity(0.7))
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }
}
