import Foundation

struct GitHubService {
    static let shared = GitHubService()

    private let base = URL(string: "https://api.github.com")!
    private var token: String { GitHubAuth.token }

    var hasToken: Bool { !token.isEmpty }

    private static let isoFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    // MARK: - Plumbing

    private func makeRequest(url: URL, method: String = "GET", body: Data? = nil) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.httpBody = body
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        return request
    }

    private func request(_ path: String, query: [URLQueryItem] = []) -> URLRequest {
        var url = base.appending(path: path)
        if !query.isEmpty {
            url.append(queryItems: query)
        }
        return makeRequest(url: url)
    }

    /// Recorre el header `Link` hasta el final (o hasta `maxPages`).
    private func fetchAll<T: Decodable>(_ request: URLRequest, as type: T.Type, maxPages: Int = 10) async throws -> [T] {
        var items: [T] = []
        var nextURL: URL? = request.url
        var page = 0

        while let url = nextURL, page < maxPages {
            page += 1
            let (data, response) = try await URLSession.shared.data(for: makeRequest(url: url))
            try validate(response, data: data)
            items.append(contentsOf: try JSONDecoder().decode([T].self, from: data))
            nextURL = (response as? HTTPURLResponse)?.nextPageURL
        }

        return items
    }

    // MARK: - Usuario

    func fetchUser() async throws -> GitHubUser {
        let request = request("/user")
        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response, data: data)
        return try JSONDecoder().decode(GitHubUser.self, from: data)
    }

    /// Logins de las organizaciones de la cuenta, para separar "míos" de "colaboraciones".
    func fetchOrgs() async throws -> [String] {
        let orgs = try await fetchAll(
            request("/user/orgs", query: [URLQueryItem(name: "per_page", value: "100")]),
            as: GitHubOrg.self,
            maxPages: 2
        )
        return orgs.map(\.login)
    }

    // MARK: - Repositorios

    /// Repos propios, en los que colaboras y los de las organizaciones a las que perteneces.
    func fetchRepos(perPage: Int = 100) async throws -> [Repo] {
        try await fetchAll(
            request("/user/repos", query: [
                URLQueryItem(name: "affiliation", value: "owner,collaborator,organization_member"),
                URLQueryItem(name: "visibility", value: "all"),
                URLQueryItem(name: "sort", value: "pushed"),
                URLQueryItem(name: "per_page", value: "\(perPage)")
            ]),
            as: Repo.self
        )
    }

    func fetchRepo(fullName: String) async throws -> Repo {
        let request = request("/repos/\(fullName)")
        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response, data: data)
        return try JSONDecoder().decode(Repo.self, from: data)
    }

    func fetchCommits(for repo: Repo, perPage: Int = 30) async throws -> [CommitItem] {
        let request = request("/repos/\(repo.fullName)/commits", query: [
            URLQueryItem(name: "per_page", value: "\(perPage)")
        ])
        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response, data: data)
        return try JSONDecoder().decode([CommitItem].self, from: data)
    }

    // MARK: - Issues y pull requests

    /// Issues y PRs abiertos de un repo (`/issues` devuelve ambos; se distinguen por `pull_request`).
    func fetchIssues(fullName: String, perPage: Int = 30) async throws -> [IssueItem] {
        let request = request("/repos/\(fullName)/issues", query: [
            URLQueryItem(name: "state", value: "open"),
            URLQueryItem(name: "sort", value: "updated"),
            URLQueryItem(name: "direction", value: "desc"),
            URLQueryItem(name: "per_page", value: "\(perPage)")
        ])
        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response, data: data)
        return try JSONDecoder().decode([IssueItem].self, from: data)
    }

    // MARK: - Actividad

    /// Commits recientes de autoría del usuario. La búsqueda cubre privados y organizaciones,
    /// y a diferencia de `/users/{login}/events` sí trae el mensaje del commit.
    func fetchRecentCommits(login: String, perPage: Int = 100) async throws -> [CommitSearchItem] {
        let request = request("/search/commits", query: [
            URLQueryItem(name: "q", value: "author:\(login)"),
            URLQueryItem(name: "sort", value: "committer-date"),
            URLQueryItem(name: "order", value: "desc"),
            URLQueryItem(name: "per_page", value: "\(perPage)")
        ])
        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response, data: data)
        return try JSONDecoder().decode(CommitSearchResponse.self, from: data).items
    }

    // MARK: - GraphQL

    private func graphQL<T: Decodable>(_ query: String, variables: [String: Any], as type: T.Type) async throws -> T {
        let body = try JSONSerialization.data(withJSONObject: ["query": query, "variables": variables])
        let request = makeRequest(url: base.appending(path: "graphql"), method: "POST", body: body)
        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response, data: data)

        let decoded = try JSONDecoder().decode(GraphQLResponse<T>.self, from: data)
        if let errors = decoded.errors, !errors.isEmpty {
            throw GitHubError.graphQL(errors.map(\.message).joined(separator: " · "))
        }
        guard let payload = decoded.data else {
            throw GitHubError.badResponse
        }
        return payload
    }

    /// Contribuciones de una ventana (GraphQL no permite ventanas de más de un año).
    func fetchContributions(login: String, from: Date, to: Date) async throws -> ContributionsCollection {
        let query = """
        query($login: String!, $from: DateTime!, $to: DateTime!) {
          user(login: $login) {
            contributionsCollection(from: $from, to: $to) {
              totalCommitContributions
              totalIssueContributions
              totalPullRequestContributions
              contributionCalendar {
                totalContributions
                weeks {
                  contributionDays {
                    date
                    contributionCount
                    color
                    weekday
                  }
                }
              }
            }
          }
        }
        """

        let data = try await graphQL(
            query,
            variables: [
                "login": login,
                "from": Self.isoFormatter.string(from: from),
                "to": Self.isoFormatter.string(from: to)
            ],
            as: ContributionsQueryData.self
        )

        guard let collection = data.user?.contributionsCollection else {
            throw GitHubError.notFound
        }
        return collection
    }

    /// Repos fijados en el perfil (los pins reales de GitHub, incluidas las organizaciones).
    func fetchPinnedRepoNames(login: String) async throws -> [String] {
        let query = """
        query($login: String!) {
          user(login: $login) {
            pinnedItems(first: 6, types: [REPOSITORY]) {
              nodes {
                ... on Repository {
                  nameWithOwner
                }
              }
            }
          }
        }
        """

        let data = try await graphQL(query, variables: ["login": login], as: PinnedQueryData.self)
        guard let items = data.user?.pinnedItems else { return [] }
        return items.nodes.compactMap(\.nameWithOwner)
    }

    // MARK: - Validación

    private func validate(_ response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else { return }
        guard !(200..<300).contains(http.statusCode) else { return }

        let message = (try? JSONDecoder().decode(APIErrorMessage.self, from: data))?.message

        switch http.statusCode {
        case 401:
            throw GitHubError.unauthorized
        case 403, 429:
            if http.value(forHTTPHeaderField: "X-RateLimit-Remaining") == "0" {
                let resetAt = http.value(forHTTPHeaderField: "X-RateLimit-Reset")
                    .flatMap { Double($0) }
                    .map { Date(timeIntervalSince1970: $0) }
                throw GitHubError.rateLimited(resetAt)
            }
            throw GitHubError.forbidden(message)
        case 404:
            throw GitHubError.notFound
        case 409:
            throw GitHubError.emptyRepository
        default:
            throw GitHubError.other(http.statusCode, message)
        }
    }
}

private struct APIErrorMessage: Decodable {
    let message: String?
}

private extension HTTPURLResponse {
    /// URL de la página siguiente según el header `Link` (`rel="next"`), si existe.
    var nextPageURL: URL? {
        guard let link = value(forHTTPHeaderField: "Link") else { return nil }
        for part in link.split(separator: ",") where part.contains("rel=\"next\"") {
            guard let open = part.firstIndex(of: "<"),
                  let close = part.firstIndex(of: ">"),
                  open < close else { continue }
            return URL(string: String(part[part.index(after: open)..<close]))
        }
        return nil
    }
}

enum GitHubError: LocalizedError {
    case unauthorized
    case rateLimited(Date?)
    case forbidden(String?)
    case notFound
    case emptyRepository
    case graphQL(String)
    case badResponse
    case other(Int, String?)

    var errorDescription: String? {
        switch self {
        case .unauthorized:
            return "Token de GitHub no válido o sin permisos."
        case .rateLimited(let resetAt):
            if let resetAt {
                let time = resetAt.formatted(date: .omitted, time: .shortened)
                return "Límite de peticiones de GitHub alcanzado. Se restablece a las \(time)."
            }
            return "Límite de peticiones de GitHub alcanzado. Espera unos minutos."
        case .forbidden(let message):
            let base = "Sin permiso (403). ¿Falta el scope «repo» o la autorización SSO de la organización?"
            guard let message, !message.isEmpty else { return base }
            return "\(base) GitHub dice: \(message)"
        case .notFound:
            return "Sin acceso (404): el repo no existe o el token no puede leerlo (¿scope «repo»?)."
        case .emptyRepository:
            return "El repositorio está vacío (409)."
        case .graphQL(let message):
            return "GitHub GraphQL: \(message)"
        case .badResponse:
            return "GitHub devolvió una respuesta vacía."
        case .other(let code, let message):
            guard let message, !message.isEmpty else { return "Error de GitHub (código \(code))." }
            return "Error de GitHub (código \(code)): \(message)"
        }
    }
}
