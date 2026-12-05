import Foundation

// MARK: - Usuario

struct GitHubUser: Decodable, Identifiable, Hashable {
    let login: String
    let name: String?
    let bio: String?
    let avatarURL: String
    let htmlURL: String
    let followers: Int
    let following: Int
    let publicRepos: Int
    let createdAt: String

    var id: String { login }

    enum CodingKeys: String, CodingKey {
        case login, name, bio, followers, following
        case avatarURL = "avatar_url"
        case htmlURL = "html_url"
        case publicRepos = "public_repos"
        case createdAt = "created_at"
    }
}

struct GitHubOrg: Decodable {
    let login: String
}

// MARK: - Repositorio

struct Repo: Decodable, Identifiable, Hashable {
    let id: Int
    let name: String
    let fullName: String
    let owner: Owner
    let description: String?
    let language: String?
    let htmlURL: String
    let stargazersCount: Int
    let forksCount: Int
    let openIssuesCount: Int
    let isFork: Bool
    let isPrivate: Bool
    let isArchived: Bool
    let defaultBranch: String
    let pushedAt: String?
    let updatedAt: String

    struct Owner: Decodable, Hashable {
        let login: String
        let avatarURL: String?

        enum CodingKeys: String, CodingKey {
            case login
            case avatarURL = "avatar_url"
        }
    }

    enum CodingKeys: String, CodingKey {
        case id, name, owner, description, language
        case fullName = "full_name"
        case htmlURL = "html_url"
        case stargazersCount = "stargazers_count"
        case forksCount = "forks_count"
        case openIssuesCount = "open_issues_count"
        case isFork = "fork"
        case isPrivate = "private"
        case isArchived = "archived"
        case defaultBranch = "default_branch"
        case pushedAt = "pushed_at"
        case updatedAt = "updated_at"
    }
}

// MARK: - Commits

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

    var firstLine: String {
        message.components(separatedBy: "\n").first ?? message
    }

    var id: String { sha }
}

// MARK: - Issues y pull requests

struct IssueItem: Decodable, Identifiable, Hashable {
    let id: Int
    let number: Int
    let title: String
    let state: String
    let htmlURL: String
    let updatedAt: String
    let repositoryURL: String
    let isPullRequest: Bool

    enum CodingKeys: String, CodingKey {
        case id, number, title, state
        case htmlURL = "html_url"
        case updatedAt = "updated_at"
        case repositoryURL = "repository_url"
        case pullRequest = "pull_request"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int.self, forKey: .id)
        number = try container.decode(Int.self, forKey: .number)
        title = try container.decode(String.self, forKey: .title)
        state = try container.decode(String.self, forKey: .state)
        htmlURL = try container.decode(String.self, forKey: .htmlURL)
        updatedAt = try container.decode(String.self, forKey: .updatedAt)
        repositoryURL = try container.decode(String.self, forKey: .repositoryURL)
        isPullRequest = container.contains(.pullRequest)
    }

    /// "owner/name" a partir de `repository_url`.
    var repoFullName: String {
        let parts = repositoryURL.split(separator: "/")
        guard parts.count >= 2 else { return repositoryURL }
        return parts.suffix(2).joined(separator: "/")
    }
}

// MARK: - Búsqueda de commits

struct CommitSearchResponse: Decodable {
    let items: [CommitSearchItem]
}

struct CommitSearchItem: Decodable {
    struct Commit: Decodable {
        struct Author: Decodable {
            let date: String
        }
        let message: String
        let author: Author?
    }

    struct Repository: Decodable {
        let fullName: String
        let isPrivate: Bool

        enum CodingKeys: String, CodingKey {
            case fullName = "full_name"
            case isPrivate = "private"
        }
    }

    let sha: String
    let htmlURL: String
    let commit: Commit
    let repository: Repository

    enum CodingKeys: String, CodingKey {
        case sha, commit, repository
        case htmlURL = "html_url"
    }
}

/// Un commit ya listo para pintar en el feed.
struct FeedCommit: Identifiable, Hashable {
    let id: String
    let repoName: String
    let message: String
    let date: Date
    let htmlURL: String
}

// MARK: - Contribuciones (GraphQL)

struct ContributionDay: Decodable, Hashable {
    let date: String
    let contributionCount: Int
    let color: String
    let weekday: Int
}

struct ContributionWeek: Decodable {
    let contributionDays: [ContributionDay]
}

struct ContributionCalendar: Decodable {
    let totalContributions: Int
    let weeks: [ContributionWeek]
}

struct ContributionsCollection: Decodable {
    let totalCommitContributions: Int
    let totalIssueContributions: Int
    let totalPullRequestContributions: Int
    let contributionCalendar: ContributionCalendar
}

struct GraphQLResponse<T: Decodable>: Decodable {
    let data: T?
    let errors: [GraphQLErrorItem]?
}

struct GraphQLErrorItem: Decodable {
    let message: String
}

struct ContributionsQueryData: Decodable {
    struct User: Decodable {
        let contributionsCollection: ContributionsCollection
    }
    let user: User?
}

struct PinnedQueryData: Decodable {
    struct Items: Decodable {
        struct Node: Decodable {
            let nameWithOwner: String?
        }
        let nodes: [Node]
    }
    struct User: Decodable {
        let pinnedItems: Items
    }
    let user: User?
}
