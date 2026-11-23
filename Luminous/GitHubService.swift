import Foundation
import Security

struct Repo: Decodable, Identifiable {
    let id: Int
    let name: String
    let fullName: String
    let description: String?
    let language: String?
    let htmlURL: String
    let updatedAt: String

    enum CodingKeys: String, CodingKey {
        case id, name
        case fullName = "full_name"
        case description, language
        case htmlURL = "html_url"
        case updatedAt = "updated_at"
    }

    /// Dueño del repo: la parte izquierda de "owner/repo".
    var ownerLogin: String {
        fullName.split(separator: "/").first.map(String.init) ?? ""
    }
}

struct GitHubUser: Decodable {
    let login: String
    let avatarURL: String
    let htmlURL: String

    enum CodingKeys: String, CodingKey {
        case login
        case avatarURL = "avatar_url"
        case htmlURL = "html_url"
    }
}

struct CommitItem: Decodable, Identifiable {
    let sha: String
    let message: String
    let authorName: String
    let date: String
    let htmlURL: String

    enum CodingKeys: String, CodingKey {
        case sha, commit
        case htmlURL = "html_url"
    }

    enum CommitKeys: String, CodingKey {
        case message, author
    }

    enum AuthorKeys: String, CodingKey {
        case name, date
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        sha = try container.decode(String.self, forKey: .sha)
        let commit = try container.nestedContainer(keyedBy: CommitKeys.self, forKey: .commit)
        message = try commit.decode(String.self, forKey: .message)
        htmlURL = try container.decode(String.self, forKey: .htmlURL)
        let author = try commit.nestedContainer(keyedBy: AuthorKeys.self, forKey: .author)
        authorName = try author.decode(String.self, forKey: .name)
        date = try author.decode(String.self, forKey: .date)
    }

    var id: String { sha }
}

struct GitHubService {
    static let shared = GitHubService()

    private let base = URL(string: "https://api.github.com")!
    private var token: String { GitHubAuth.token }

    var hasToken: Bool { !token.isEmpty }

    private func makeRequest(url: URL) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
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

    func fetchUser() async throws -> GitHubUser {
        let request = request("/user")
        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response, data: data)
        return try JSONDecoder().decode(GitHubUser.self, from: data)
    }

    /// Repos propios, en los que colaboras y los de las organizaciones a las que perteneces.
    ///
    /// Antes se pedían solo los 10 primeros y sin paginar, así que los repos de una org
    /// se quedaban fuera de la lista. Ahora se recorre el header `Link` hasta el final.
    func fetchRepos(perPage: Int = 100, maxPages: Int = 10) async throws -> [Repo] {
        let query = [
            URLQueryItem(name: "affiliation", value: "owner,collaborator,organization_member"),
            URLQueryItem(name: "visibility", value: "all"),
            URLQueryItem(name: "sort", value: "updated"),
            URLQueryItem(name: "per_page", value: "\(perPage)")
        ]

        var nextURL: URL? = request("/user/repos", query: query).url
        var repos: [Repo] = []
        var page = 0

        while let url = nextURL, page < maxPages {
            page += 1
            let (data, response) = try await URLSession.shared.data(for: makeRequest(url: url))
            try validate(response, data: data)
            repos.append(contentsOf: try JSONDecoder().decode([Repo].self, from: data))
            nextURL = (response as? HTTPURLResponse)?.nextPageURL
        }

        return repos
    }

    /// Un repo concreto por "owner/repo". Se usa en Favoritos para un favorito que
    /// ya no aparece en la lista paginada (por ejemplo, un repo de la org sin cambios recientes).
    func fetchRepo(fullName: String) async throws -> Repo {
        let request = request("/repos/\(fullName)")
        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response, data: data)
        return try JSONDecoder().decode(Repo.self, from: data)
    }

    func fetchCommits(for repo: Repo, perPage: Int = 5) async throws -> [CommitItem] {
        let request = request("/repos/\(repo.fullName)/commits", query: [
            URLQueryItem(name: "per_page", value: "\(perPage)")
        ])
        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response, data: data)
        return try JSONDecoder().decode([CommitItem].self, from: data)
    }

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
        case .other(let code, let message):
            guard let message, !message.isEmpty else { return "Error de GitHub (código \(code))." }
            return "Error de GitHub (código \(code)): \(message)"
        }
    }
}

struct KeychainHelper {
    static let shared = KeychainHelper()

    private let service = "com.luminous.Luminous"

    func save(_ value: String, for key: String) {
        guard let data = value.data(using: .utf8) else { return }
        let baseQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key
        ]
        let updateQuery: [String: Any] = [kSecValueData as String: data]
        let status = SecItemUpdate(baseQuery as CFDictionary, updateQuery as CFDictionary)
        if status == errSecItemNotFound {
            var addQuery = baseQuery
            addQuery[kSecValueData as String] = data
            SecItemAdd(addQuery as CFDictionary, nil)
        }
    }

    func read(_ key: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    func delete(_ key: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key
        ]
        SecItemDelete(query as CFDictionary)
    }
}

enum GitHubAuth {
    private static let key = "githubPat"

    static var token: String {
        get { KeychainHelper.shared.read(key) ?? "" }
        set {
            if newValue.isEmpty {
                KeychainHelper.shared.delete(key)
            } else {
                KeychainHelper.shared.save(newValue, for: key)
            }
        }
    }
}