import SwiftUI

struct ProfileView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            ZStack {
                content
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .containerBackground(for: .navigation) { AppBackground() }
            .navigationTitle("Perfil")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        if let url = URL(string: model.user?.htmlURL ?? "https://github.com") {
                            openURL(url)
                        }
                    } label: {
                        Image(systemName: "arrow.up.right.square")
                    }
                    .disabled(model.user == nil)
                }
            }
            .task { await model.load() }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.phase {
        case .loading:
            ProgressView("Cargando perfil...")
        case .failed(let message):
            ErrorView(message: message) {
                Task { await model.load(force: true) }
            }
        case .empty:
            EmptyStateView(
                icon: "tray",
                title: "No hay repositorios",
                subtitle: "La cuenta no tiene repos visibles para este token."
            )
        case .loaded:
            ScrollView {
                VStack(spacing: 16) {
                    if let user = model.user {
                        ProfileHeaderCard(
                            user: user,
                            repoCount: model.mine.count,
                            stars: model.totalStars,
                            forks: model.totalForks,
                            memberSince: model.memberSince
                        )
                    }

                    ContributionsCard(
                        contributions: model.contributions,
                        allTimeCommits: model.allTimeCommits,
                        memberSince: model.memberSince,
                        errorMessage: model.contributionsError
                    )

                    if !model.pins.isEmpty {
                        PinsSection(pins: model.pins)
                    }
                }
                .padding()
            }
            .refreshable { await model.load(force: true) }
        }
    }
}

// MARK: - Cabecera

struct ProfileHeaderCard: View {
    let user: GitHubUser
    let repoCount: Int
    let stars: Int
    let forks: Int
    let memberSince: String?

    var body: some View {
        GlassCard {
            VStack(spacing: 14) {
                AsyncImage(url: URL(string: user.avatarURL)) { image in
                    image
                        .resizable()
                        .scaledToFill()
                } placeholder: {
                    Image(systemName: "person.crop.circle.fill")
                        .resizable()
                        .scaledToFit()
                        .foregroundStyle(.white.opacity(0.6))
                }
                .frame(width: 88, height: 88)
                .clipShape(Circle())
                .overlay(Circle().strokeBorder(.white.opacity(0.3), lineWidth: 1))

                VStack(spacing: 4) {
                    Text(user.name ?? user.login)
                        .font(.title2.bold())
                        .foregroundStyle(.white)
                    Text("@\(user.login)")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.75))
                }

                if let bio = user.bio, !bio.isEmpty {
                    Text(bio)
                        .font(.subheadline)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.white.opacity(0.8))
                }

                HStack(spacing: 8) {
                    StatBadge(title: "Repos", value: repoCount, icon: .symbol("book.closed"))
                    StatBadge(title: "Estrellas", value: stars, icon: .symbol("star.fill"))
                    StatBadge(title: "Forks", value: forks, icon: .fork)
                }
                .padding(.top, 2)

                HStack(spacing: 16) {
                    Label("\(user.followers.formatted()) seguidores", systemImage: "person.2")
                    Label("\(user.following.formatted()) siguiendo", systemImage: "person")
                }
                .font(.caption)
                .foregroundStyle(.white.opacity(0.75))

                if let memberSince {
                    Text("Desde \(memberSince)")
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.55))
                }
            }
            .frame(maxWidth: .infinity)
        }
    }
}

// MARK: - Contribuciones

struct ContributionsCard: View {
    let contributions: ContributionsCollection?
    let allTimeCommits: Int?
    let memberSince: String?
    let errorMessage: String?

    var body: some View {
        GlassCard(cornerRadius: 24) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Contribuciones")
                        .font(.headline)
                        .foregroundStyle(.white)
                    Spacer()
                    Text("Último año")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.7))
                }

                if let contributions {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(contributions.contributionCalendar.totalContributions.formatted())
                            .font(.system(size: 34, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                        Text("contribuciones")
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.75))
                    }

                    ContributionGraphView(calendar: contributions.contributionCalendar)

                    Divider()

                    HStack(spacing: 8) {
                        MiniStat(value: contributions.totalCommitContributions, title: "commits")
                        MiniStat(value: contributions.totalIssueContributions, title: "issues")
                        MiniStat(value: contributions.totalPullRequestContributions, title: "PRs")
                    }

                    if let allTimeCommits, let memberSince {
                        Text("Total histórico: \(allTimeCommits.formatted()) commits desde \(memberSince).")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.7))
                    }
                } else if let errorMessage {
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                        Text(errorMessage)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .font(.footnote)
                    .foregroundStyle(.orange)
                } else {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Calculando contribuciones...")
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.75))
                    }
                }
            }
        }
    }
}

struct MiniStat: View {
    let value: Int
    let title: String

    var body: some View {
        VStack(spacing: 2) {
            Text(value.formatted())
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
            Text(title)
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.65))
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Pins

struct PinsSection: View {
    let pins: [Repo]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Fijados")
                .font(.headline)
                .foregroundStyle(.white)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(pins) { repo in
                        NavigationLink {
                            RepoDetailView(repo: repo)
                        } label: {
                            PinnedRepoCard(repo: repo)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct PinnedRepoCard: View {
    let repo: Repo

    var body: some View {
        GlassCard(cornerRadius: 20, padding: 16) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Text(repo.name)
                        .font(.headline)
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    if repo.isPrivate {
                        Image(systemName: "lock.fill")
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.7))
                    }
                }

                Text(repo.description ?? "Sin descripción")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.8))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 12) {
                    if let language = repo.language {
                        LanguageBadge(language: language, dotSize: 7)
                    }
                    Label("\(repo.stargazersCount.formatted())", systemImage: "star")
                    ForkCount(count: repo.forksCount, size: 10, color: .white.opacity(0.75))
                }
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.75))

                Text(repo.owner.login)
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.55))
            }
            .frame(width: 200, alignment: .leading)
        }
    }
}
