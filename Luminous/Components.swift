import SwiftUI
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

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
    }
}

struct AppBackground: View {
    @AppStorage(BackgroundStore.key) private var customBackgroundEnabled = false
    @AppStorage(BackgroundStore.brightnessKey) private var brightness = 0.0
    @State private var image: PlatformImage?

    var body: some View {
        GeometryReader { proxy in
            // Lienzo fijo = ventana. El contenedor de navegación cambia de alto al colapsar el
            // título grande; si la foto se ajustara a él, se reescalaría (el "movimiento").
            let size = Self.windowSize ?? proxy.size

            ZStack {
                if customBackgroundEnabled, let image {
                    Image(platformImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: size.width, height: size.height)
                        .clipped()
                } else {
                    MeshBackground()
                        .frame(width: size.width, height: size.height)
                }
            }
            .frame(width: size.width, height: size.height)
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
            .overlay {
                if brightness < 0 {
                    Color.black.opacity(min(-brightness, 0.85))
                } else if brightness > 0 {
                    Color.white.opacity(min(brightness, 0.85))
                }
            }
        }
        .ignoresSafeArea()
        .onAppear {
            if customBackgroundEnabled {
                image = BackgroundStore.load()
            }
        }
        .onChange(of: customBackgroundEnabled) { _, enabled in
            image = enabled ? BackgroundStore.load() : nil
        }
    }

    private static var windowSize: CGSize? {
        #if canImport(UIKit)
        let windows = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
        return windows.first(where: { $0.isKeyWindow })?.bounds.size
        #else
        // En macOS la ventana no colapsa el título como en iOS: el tamaño del proxy sirve.
        return nil
        #endif
    }
}

#if canImport(UIKit)
extension Image {
    init(platformImage: UIImage) { self.init(uiImage: platformImage) }
}
#else
extension Image {
    init(platformImage: NSImage) { self.init(nsImage: platformImage) }
}
#endif

// MARK: - Ayudas multiplataforma

extension View {
    /// Pinta el fondo de la app detrás del contenido. En macOS lo pone la ventana entera
    /// (incluida la barra de título) desde `ContentView`.
    @ViewBuilder
    func appBackgroundContainer() -> some View {
        #if canImport(UIKit)
        containerBackground(for: .navigation) { AppBackground() }
        #else
        self
        #endif
    }

    /// `.navigationBarTitleDisplayMode(.inline)` solo existe en iOS.
    @ViewBuilder
    func appInlineNavigationTitle() -> some View {
        #if os(iOS)
        navigationBarTitleDisplayMode(.inline)
        #else
        self
        #endif
    }

    /// El campo del token no debe autocapitalizar ni corregir en iOS.
    @ViewBuilder
    func appNoTextAutocapitalization() -> some View {
        #if os(iOS)
        textInputAutocapitalization(.never)
        #else
        self
        #endif
    }
}

extension ToolbarItemPlacement {
    /// `topBarTrailing` no existe en macOS; `primaryAction` es su equivalente.
    static var appTrailing: ToolbarItemPlacement {
        #if os(macOS)
        .primaryAction
        #else
        .topBarTrailing
        #endif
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
    enum Icon {
        case symbol(String)
        case fork
    }

    let title: String
    let value: Int
    let icon: Icon

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 4) {
                switch icon {
                case .symbol(let name):
                    Image(systemName: name)
                        .font(.caption)
                case .fork:
                    ForkGlyph(size: 12)
                }
                Text(value.formatted())
                    .font(.headline)
            }
            .foregroundStyle(.white)
            Text(title)
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.7))
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// Símbolo de fork con la forma del octicon `repo-forked` de GitHub
/// (tres nodos unidos por una línea), en vez del `tuningfork` de SF Symbols.
struct ForkGlyph: View {
    var size: CGFloat = 12
    var color: Color = .white

    var body: some View {
        Canvas { context, canvasSize in
            let scale = min(canvasSize.width, canvasSize.height) / 16
            let lineWidth = 1.5 * scale
            let nodeRadius = 0.75 * scale

            func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: x * scale, y: y * scale)
            }

            var path = Path()
            path.move(to: point(4.25, 4.0))
            path.addLine(to: point(4.25, 6.25))
            path.addLine(to: point(11.75, 6.25))
            path.addLine(to: point(11.75, 4.0))
            path.move(to: point(8, 6.25))
            path.addLine(to: point(8, 11.25))

            context.stroke(
                path,
                with: .color(color),
                style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round)
            )

            for node in [point(4.25, 3.25), point(11.75, 3.25), point(8, 12)] {
                let rect = CGRect(
                    x: node.x - nodeRadius,
                    y: node.y - nodeRadius,
                    width: nodeRadius * 2,
                    height: nodeRadius * 2
                )
                context.fill(Path(ellipseIn: rect), with: .color(color))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Icono de fork + número, para las filas de repos.
struct ForkCount: View {
    let count: Int
    var size: CGFloat = 11
    var color: Color = .white

    var body: some View {
        HStack(spacing: 3) {
            ForkGlyph(size: size, color: color)
            Text(count.formatted())
        }
    }
}

/// Punto del color oficial de GitHub + nombre del lenguaje.
struct LanguageBadge: View {
    let language: String
    var dotSize: CGFloat = 8

    var body: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(LanguageColors.color(for: language))
                .frame(width: dotSize, height: dotSize)
            Text(language)
        }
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
                .foregroundStyle(.white.opacity(0.85))
            if !GitHubService.shared.hasToken {
                Text("Pega tu token de GitHub en Ajustes.")
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.7))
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
                .foregroundStyle(.white.opacity(0.6))
            Text(title)
                .font(.headline)
                .foregroundStyle(.white)
            if let subtitle {
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.75))
                    .multilineTextAlignment(.center)
            }
        }
        .padding()
        .frame(maxWidth: .infinity)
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
                        .foregroundStyle(.white.opacity(0.8))
                } else {
                    Text("Toca un día para ver el detalle")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.8))
                }

                Spacer(minLength: 8)

                HStack(spacing: 3) {
                    Text("Menos")
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.6))
                    ForEach(0..<5, id: \.self) { level in
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .fill(levelColor(level))
                            .frame(width: 8, height: 8)
                    }
                    Text("Más")
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.6))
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
