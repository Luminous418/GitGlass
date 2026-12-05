import Foundation
import Observation

/// Estado compartido de la sesión: perfil, repos, contribuciones y pins.
/// Las cuatro pestañas leen de aquí para no repetir las mismas peticiones.
@MainActor
@Observable
final class AppModel {
    enum Phase: Equatable {
        case loading
        case loaded
        case empty
        case failed(String)
    }

    private(set) var user: GitHubUser?
    private(set) var repos: [Repo] = []
    private(set) var orgs: Set<String> = []
    private(set) var contributions: ContributionsCollection?
    private(set) var allTimeCommits: Int?
    private(set) var pins: [Repo] = []
    private(set) var phase: Phase = .loading
    private(set) var contributionsError: String?

    private var lastLoaded: Date?
    private var isRunning = false

    private static let allTimeKey = "gitglass.allTimeCommits"
    private static let cacheLifetime: TimeInterval = 5 * 60

    // MARK: - Derivados

    var login: String { user?.login ?? "" }
    var needsToken: Bool { !GitHubService.shared.hasToken }

    /// Repos tuyos: los de tu cuenta y los de las organizaciones a las que perteneces.
    var mine: [Repo] {
        guard user != nil else { return [] }
        return repos.filter { isMine($0) }
    }

    var collaborations: [Repo] {
        guard user != nil else { return [] }
        return repos.filter { !isMine($0) }
    }

    var totalStars: Int { mine.reduce(0) { $0 + $1.stargazersCount } }
    var totalForks: Int { mine.reduce(0) { $0 + $1.forksCount } }

    var memberSince: String? {
        guard let createdAt = DateFormatting.parse(user?.createdAt) else { return nil }
        return createdAt.formatted(.dateTime.month(.wide).year())
    }

    func isMine(_ repo: Repo) -> Bool {
        guard let me = user?.login.lowercased() else { return false }
        let owner = repo.owner.login.lowercased()
        return owner == me || orgs.contains(owner)
    }

    // MARK: - Carga

    func load(force: Bool = false) async {
        if needsToken {
            phase = .failed("Pega tu token de GitHub en Ajustes para empezar.")
            return
        }
        guard !isRunning else { return }
        if !force, let lastLoaded, Date().timeIntervalSince(lastLoaded) < Self.cacheLifetime, !repos.isEmpty {
            return
        }

        isRunning = true
        defer { isRunning = false }
        phase = .loading
        contributionsError = nil

        do {
            let user = try await GitHubService.shared.fetchUser()
            async let reposTask = GitHubService.shared.fetchRepos()
            async let orgsTask = GitHubService.shared.fetchOrgs()
            let (fetchedRepos, organizations) = try await (reposTask, orgsTask)

            self.user = user
            self.repos = fetchedRepos
            self.orgs = Set(organizations.map { $0.lowercased() })
            self.phase = fetchedRepos.isEmpty ? .empty : .loaded
            self.lastLoaded = Date()
        } catch {
            phase = .failed(error.localizedDescription)
            return
        }

        await loadPins()
        await loadContributions()
    }

    /// Al cambiar el token: se olvida todo y se vuelve a pedir.
    func reload() async {
        lastLoaded = nil
        user = nil
        repos = []
        orgs = []
        pins = []
        contributions = nil
        allTimeCommits = nil
        await load(force: true)
    }

    // MARK: - Piezas secundarias

    private func loadPins() async {
        guard let user else { return }
        do {
            let names = try await GitHubService.shared.fetchPinnedRepoNames(login: user.login)
            var resolved: [Repo] = []
            for name in names {
                if let repo = repos.first(where: { $0.fullName.caseInsensitiveCompare(name) == .orderedSame }) {
                    resolved.append(repo)
                } else if let repo = try? await GitHubService.shared.fetchRepo(fullName: name) {
                    resolved.append(repo)
                }
            }
            pins = resolved
        } catch {
            pins = []
        }
    }

    private func loadContributions() async {
        guard let user else { return }

        let now = Date()
        let yearAgo = now.addingTimeInterval(-365 * 24 * 60 * 60)

        do {
            contributions = try await GitHubService.shared.fetchContributions(login: user.login, from: yearAgo, to: now)
        } catch {
            contributionsError = error.localizedDescription
            return
        }

        if let cached = Self.cachedAllTime(login: user.login) {
            allTimeCommits = cached
            return
        }

        do {
            let total = try await Self.allTimeCommitCount(login: user.login, createdAt: DateFormatting.parse(user.createdAt))
            allTimeCommits = total
            Self.storeAllTime(total, login: user.login)
        } catch {
            // El histórico es secundario: si falla, se deja sin número.
        }
    }

    /// Suma `totalCommitContributions` en ventanas de un año (GraphQL no admite ventanas mayores).
    private static func allTimeCommitCount(login: String, createdAt: Date?) async throws -> Int {
        let now = Date()
        let calendar = Calendar(identifier: .gregorian)
        var cursor = createdAt ?? calendar.date(byAdding: .year, value: -1, to: now) ?? now
        var total = 0
        var windows = 0

        while cursor < now && windows < 20 {
            windows += 1
            let next = calendar.date(byAdding: .year, value: 1, to: cursor) ?? now
            let end = min(next, now)
            if end <= cursor { break }

            let collection = try await GitHubService.shared.fetchContributions(login: login, from: cursor, to: end)
            total += collection.totalCommitContributions
            cursor = end
        }

        return total
    }

    private struct AllTimeCache: Codable {
        let login: String
        let commits: Int
        let savedAt: Date
    }

    private static func cachedAllTime(login: String) -> Int? {
        guard let data = UserDefaults.standard.data(forKey: allTimeKey),
              let cache = try? JSONDecoder().decode(AllTimeCache.self, from: data),
              cache.login == login,
              Date().timeIntervalSince(cache.savedAt) < 24 * 60 * 60 else {
            return nil
        }
        return cache.commits
    }

    private static func storeAllTime(_ commits: Int, login: String) {
        let cache = AllTimeCache(login: login, commits: commits, savedAt: Date())
        UserDefaults.standard.set(try? JSONEncoder().encode(cache), forKey: allTimeKey)
    }
}
