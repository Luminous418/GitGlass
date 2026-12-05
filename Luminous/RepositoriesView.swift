import SwiftUI

enum RepoFilter: String, CaseIterable, Identifiable {
    case mine = "Míos"
    case collaborations = "Colaboraciones"
    case favorites = "Favoritos"

    var id: String { rawValue }
}

enum RepoSort: String, CaseIterable, Identifiable {
    case pushed = "Último push"
    case stars = "Estrellas"
    case name = "Nombre"

    var id: String { rawValue }
}

struct RepositoriesView: View {
    @Environment(AppModel.self) private var model
    @Environment(FavoritesStore.self) private var favorites

    @State private var filter: RepoFilter = .mine
    @State private var sort: RepoSort = .pushed
    @State private var ascending = false
    @State private var search = ""
    @State private var selectedRepo: Repo?

    var body: some View {
        NavigationStack {
            ZStack {
                content
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .containerBackground(for: .navigation) { AppBackground() }
            .navigationTitle("Repositorios")
            .searchable(text: $search, prompt: "Nombre, descripción o lenguaje")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("Ordenar por", selection: $sort) {
                            ForEach(RepoSort.allCases) { option in
                                Text(option.rawValue).tag(option)
                            }
                        }
                        Divider()
                        Picker("Dirección", selection: $ascending) {
                            Text("Descendente").tag(false)
                            Text("Ascendente").tag(true)
                        }
                        .pickerStyle(.inline)
                    } label: {
                        Label("Ordenar", systemImage: "arrow.up.arrow.down")
                    }
                }
            }
            .navigationDestination(item: $selectedRepo) { repo in
                RepoDetailView(repo: repo)
            }
            .task { await model.load() }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.phase {
        case .loading:
            ProgressView("Cargando repositorios...")
        case .failed(let message):
            ErrorView(message: message) {
                Task { await model.load(force: true) }
            }
        case .empty:
            EmptyStateView(
                icon: "tray",
                title: "No hay repositorios",
                subtitle: nil
            )
        case .loaded:
            VStack(spacing: 8) {
                Picker("Filtro", selection: $filter) {
                    ForEach(RepoFilter.allCases) { option in
                        Text(option.rawValue).tag(option)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)

                if visible.isEmpty {
                    EmptyStateView(
                        icon: "line.3.horizontal.decrease.circle",
                        title: "Sin resultados",
                        subtitle: search.isEmpty
                            ? "No hay repos en este filtro."
                            : "Ningún repositorio coincide con «\(search)»."
                    )
                    .frame(maxHeight: .infinity)
                } else {
                    List {
                        ForEach(visible) { repo in
                            RepoRow(
                                repo: repo,
                                isFavorite: favorites.contains(repo),
                                onOpen: { selectedRepo = repo },
                                onToggleFavorite: { favorites.toggle(repo) }
                            )
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                }
            }
            .refreshable { await model.load(force: true) }
        }
    }

    private var visible: [Repo] {
        var items: [Repo]
        switch filter {
        case .mine:
            items = model.mine
        case .collaborations:
            items = model.collaborations
        case .favorites:
            items = model.repos.filter { favorites.contains($0) }
        }

        let query = search.trimmingCharacters(in: .whitespaces)
        if !query.isEmpty {
            items = items.filter { matches($0, query) }
        }

        return items.sorted(by: compare)
    }

    private func matches(_ repo: Repo, _ query: String) -> Bool {
        repo.name.localizedCaseInsensitiveContains(query)
            || repo.fullName.localizedCaseInsensitiveContains(query)
            || (repo.description?.localizedCaseInsensitiveContains(query) ?? false)
            || (repo.language?.localizedCaseInsensitiveContains(query) ?? false)
    }

    private func compare(_ lhs: Repo, _ rhs: Repo) -> Bool {
        let (a, b) = ascending ? (lhs, rhs) : (rhs, lhs)
        switch sort {
        case .pushed:
            let left = a.pushedAt ?? ""
            let right = b.pushedAt ?? ""
            if left != right { return left < right }
            return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        case .stars:
            if a.stargazersCount != b.stargazersCount { return a.stargazersCount < b.stargazersCount }
            return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        case .name:
            return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
    }
}

// MARK: - Fila

struct RepoRow: View {
    let repo: Repo
    let isFavorite: Bool
    let onOpen: () -> Void
    let onToggleFavorite: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Button(action: onOpen) {
                RepoRowContent(repo: repo)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Abrir \(repo.fullName)")

            Button(action: onToggleFavorite) {
                Image(systemName: isFavorite ? "heart.fill" : "heart")
                    .font(.title3)
                    .foregroundStyle(isFavorite ? .pink : .secondary)
                    .frame(width: 40, height: 40)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(isFavorite ? "Quitar de favoritos" : "Añadir a favoritos")
        }
        .padding(.vertical, 2)
    }
}

struct RepoRowContent: View {
    let repo: Repo

    var body: some View {
        GlassCard(cornerRadius: 20, padding: 16) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Text(repo.name)
                        .font(.headline)
                        .lineLimit(1)
                    if repo.isPrivate {
                        Image(systemName: "lock.fill")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    if repo.isFork {
                        Image(systemName: "tuningfork")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 4)
                    Text(repo.owner.login)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                if let description = repo.description, !description.isEmpty {
                    Text(description)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }

                HStack(spacing: 12) {
                    if let language = repo.language {
                        Label(language, systemImage: "circle.fill")
                    }
                    Label("\(repo.stargazersCount.formatted())", systemImage: "star")
                    Label("\(repo.forksCount.formatted())", systemImage: "tuningfork")
                    Spacer(minLength: 4)
                    if let pushedAt = repo.pushedAt {
                        Text(DateFormatting.relative(pushedAt))
                            .lineLimit(1)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Detalle de repo

struct RepoDetailView: View {
    let repo: Repo

    @Environment(\.openURL) private var openURL
    @State private var commits: [CommitItem] = []
    @State private var state: LoadState = .loading

    var body: some View {
        ZStack {
            content
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .containerBackground(for: .navigation) { AppBackground() }
        .navigationTitle(repo.name)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    @ViewBuilder
    private var content: some View {
        switch state {
        case .loading:
            ProgressView("Cargando commits...")
        case .failed(let message):
            ErrorView(message: message) {
                Task { await load() }
            }
        case .empty:
            EmptyStateView(
                icon: "doc.text",
                title: "Sin commits",
                subtitle: "Este repositorio no tiene commits."
            )
        case .loaded:
            ScrollView {
                VStack(spacing: 16) {
                    RepoRowContent(repo: repo)

                    ForEach(commits) { commit in
                        Button {
                            if let url = URL(string: commit.htmlURL) {
                                openURL(url)
                            }
                        } label: {
                            GlassCard(cornerRadius: 18, padding: 16) {
                                CommitRowContent(commit: commit)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding()
            }
            .refreshable { await load() }
        }
    }

    private func load() async {
        state = .loading
        do {
            let fetched = try await GitHubService.shared.fetchCommits(for: repo)
            guard !fetched.isEmpty else {
                state = .empty
                return
            }
            commits = fetched
            state = .loaded
        } catch {
            state = .failed(error.localizedDescription)
        }
    }
}

struct CommitRowContent: View {
    let commit: CommitItem

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.green)
            VStack(alignment: .leading, spacing: 3) {
                Text(commit.firstLine)
                    .font(.subheadline)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text("\(commit.authorName) · \(DateFormatting.relative(commit.date))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }
}
