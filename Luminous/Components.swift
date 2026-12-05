import SwiftUI
import UIKit

// MARK: - Tarjetas y fondo

struct GlassCard<Content: View>: View {
    var cornerRadius: CGFloat
    var padding: CGFloat
    var content: Content

    init(cornerRadius: CGFloat = 28, padding: CGFloat = 20, @ViewBuilder content: () -> Content) {
        self.cornerRadius = cornerRadius
        self.padding = padding
        self.content = content()
    }

    var body: some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(padding)
            .glassEffect(.regular, in: .rect(cornerRadius: cornerRadius))
    }
}

struct MeshBackground: View {
    var body: some View {
        MeshGradient(
            width: 3,
            height: 3,
            points: [
                [0, 0], [0.5, 0], [1, 0],
                [0, 0.5], [0.5, 0.5], [1, 0.5],
                [0, 1], [0.5, 1], [1, 1]
            ],
            colors: [
                .purple, .indigo, .cyan,
                .mint, .blue, .teal,
                .pink, .orange, .yellow
            ]
        )
        .ignoresSafeArea()
    }
}

struct AppBackground: View {
    @AppStorage(BackgroundStore.key) private var customBackgroundEnabled = false
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if customBackgroundEnabled, let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
                    .ignoresSafeArea()
            } else {
                MeshBackground()
            }
        }
        .onAppear {
            if customBackgroundEnabled {
                image = BackgroundStore.load()
            }
        }
        .onChange(of: customBackgroundEnabled) { _, enabled in
            image = enabled ? BackgroundStore.load() : nil
        }
    }
}

// MARK: - Estados

enum LoadState {
    case loading
    case loaded
    case empty
    case failed(String)
}

struct StatBadge: View {
    let title: String
    let value: Int
    let symbol: String

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.caption)
                Text(value.formatted())
                    .font(.headline)
            }
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

struct ErrorView: View {
    let message: String
    let retry: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 40))
                .foregroundStyle(.orange)
            Text(message)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            if !GitHubService.shared.hasToken {
                Text("Pega tu token de GitHub en Ajustes.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Button("Reintentar", action: retry)
                .buttonStyle(.borderedProminent)
        }
        .padding()
    }
}

struct EmptyStateView: View {
    let icon: String
    let title: String
    let subtitle: String?

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 40))
                .foregroundStyle(.secondary)
            Text(title)
                .font(.headline)
            if let subtitle {
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .padding()
    }
}

// MARK: - Fechas

enum DateFormatting {
    private static let isoFractional: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private static let isoPlain: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    static func parse(_ iso: String?) -> Date? {
        guard let iso, !iso.isEmpty else { return nil }
        return isoFractional.date(from: iso) ?? isoPlain.date(from: iso)
    }

    static func relative(_ iso: String?) -> String {
        guard let date = parse(iso) else { return "" }
        return date.formatted(.relative(presentation: .named))
    }

    static func day(_ iso: String?) -> String {
        guard let date = parse(iso) else { return iso ?? "" }
        return date.formatted(.dateTime.day().month(.abbreviated).year())
    }
}

// MARK: - Mapa de contribuciones

struct ContributionGraphView: View {
    let calendar: ContributionCalendar

    @State private var selected: ContributionDay?

    private let cell: CGFloat = 10
    private let spacing: CGFloat = 3

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: spacing) {
                        ForEach(Array(calendar.weeks.enumerated()), id: \.offset) { index, week in
                            VStack(spacing: spacing) {
                                ForEach(0..<7, id: \.self) { weekday in
                                    dayCell(week.contributionDays.first { $0.weekday == weekday })
                                        .id("\(index)-\(weekday)")
                                }
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }
                .onAppear {
                    let lastIndex = max(calendar.weeks.count - 1, 0)
                    proxy.scrollTo("\(lastIndex)-6", anchor: .trailing)
                }
            }

            HStack(spacing: 8) {
                if let selected {
                    Text("\(DateFormatting.day(selected.date)) · \(selected.contributionCount) contrib.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text("Toca un día para ver el detalle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 8)

                HStack(spacing: 3) {
                    Text("Menos")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    ForEach(0..<5, id: \.self) { level in
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .fill(levelColor(level))
                            .frame(width: 8, height: 8)
                    }
                    Text("Más")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(calendar.totalContributions) contribuciones en el último año")
    }

    private func dayCell(_ day: ContributionDay?) -> some View {
        RoundedRectangle(cornerRadius: 2.5, style: .continuous)
            .fill(day.map { levelColor(level(for: $0.contributionCount)) } ?? .clear)
            .frame(width: cell, height: cell)
            .overlay {
                if let day, selected?.date == day.date {
                    RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                        .strokeBorder(.white, lineWidth: 1)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture {
                if let day { selected = day }
            }
    }

    private func level(for count: Int) -> Int {
        switch count {
        case 0: return 0
        case 1...2: return 1
        case 3...5: return 2
        case 6...9: return 3
        default: return 4
        }
    }

    private func levelColor(_ level: Int) -> Color {
        switch level {
        case 0: return .white.opacity(0.12)
        case 1: return .teal.opacity(0.35)
        case 2: return .teal.opacity(0.55)
        case 3: return .teal.opacity(0.75)
        default: return .teal
        }
    }
}

// MARK: - Utilidades

extension Array {
    /// Trocea el array en tandas del tamaño indicado.
    func chunked(into size: Int) -> [[Element]] {
        guard size > 0 else { return [self] }
        return stride(from: 0, to: count, by: size).map { start in
            Array(self[start..<Swift.min(start + size, count)])
        }
    }
}
