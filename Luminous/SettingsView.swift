import SwiftUI
import UniformTypeIdentifiers
#if os(iOS)
import PhotosUI
import UIKit
#endif

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL

    @State private var pat = ""
    @State private var hasSavedPAT = false
    @State private var justSaved = false
    @AppStorage(BackgroundStore.key) private var customBackgroundEnabled = false
    @AppStorage(BackgroundStore.brightnessKey) private var backgroundBrightness = 0.0
    #if os(iOS)
    @State private var selectedItem: PhotosPickerItem?
    #else
    @State private var isImporterPresented = false
    #endif

    private var brightnessLabel: String {
        let percent = Int((backgroundBrightness * 100).rounded())
        return percent > 0 ? "+\(percent) %" : "\(percent) %"
    }

    private var appVersion: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        return "\(version) (\(build))"
    }

    private func applyBackground(from data: Data) {
        if BackgroundStore.save(data: data) {
            customBackgroundEnabled = true
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                ScrollView {
                    VStack(spacing: 16) {
                        tokenCard
                        backgroundCard
                        aboutCard
                    }
                    .padding()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .appBackgroundContainer()
            .navigationTitle("Ajustes")
            .task {
                pat = GitHubAuth.token
                hasSavedPAT = !pat.isEmpty
            }
        }
    }

    private var tokenCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 12) {
                Label("Token de GitHub", systemImage: "key.fill")
                    .font(.headline)
                    .foregroundStyle(.white)

                SecureField("Pega tu Personal Access Token", text: $pat)
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled()
                    .appNoTextAutocapitalization()

                #if os(macOS)
                Text("Se guarda solo en este dispositivo, en un archivo protegido (permisos 0600). No queda embebido en la app ni se sube a GitHub.")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.7))
                #else
                Text("Se guarda solo en este dispositivo (Keychain). No queda embebido en la app ni se sube a GitHub.")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.7))
                #endif

                Text("Para ver repos de organizaciones usa un PAT clásico con el scope «repo»: un token fine-grained solo accede al propietario con el que se creó.")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.7))

                HStack(spacing: 12) {
                    Button("Guardar") {
                        GitHubAuth.token = pat
                        hasSavedPAT = !pat.isEmpty
                        justSaved = true
                        Task {
                            await model.reload()
                            try? await Task.sleep(for: .seconds(2))
                            justSaved = false
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(pat.isEmpty || pat == GitHubAuth.token)

                    if hasSavedPAT {
                        Button("Borrar", role: .destructive) {
                            GitHubAuth.token = ""
                            pat = ""
                            hasSavedPAT = false
                            Task { await model.reload() }
                        }
                        .buttonStyle(.bordered)
                    }

                    Spacer()

                    if justSaved {
                        Label("Guardado", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                            .font(.caption)
                    }
                }

                Button {
                    openURL(URL(string: "https://github.com/settings/tokens")!)
                } label: {
                    Label("Crear un token en GitHub", systemImage: "arrow.up.right.square")
                        .font(.subheadline)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.tint)
            }
        }
    }

    private var backgroundCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 12) {
                Label("Fondo de la app", systemImage: "photo.on.rectangle.angled")
                    .font(.headline)
                    .foregroundStyle(.white)

                #if os(iOS)
                PhotosPicker(selection: $selectedItem, matching: .images) {
                    Label("Elegir foto de fondo", systemImage: "photo")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .onChange(of: selectedItem) { _, item in
                    guard let item else { return }
                    Task {
                        guard let data = try? await item.loadTransferable(type: Data.self) else { return }
                        applyBackground(from: data)
                    }
                }
                #else
                Button {
                    isImporterPresented = true
                } label: {
                    Label("Elegir foto de fondo", systemImage: "photo")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .fileImporter(isPresented: $isImporterPresented, allowedContentTypes: [.image]) { result in
                    guard case .success(let url) = result else { return }
                    let accessing = url.startAccessingSecurityScopedResource()
                    defer { if accessing { url.stopAccessingSecurityScopedResource() } }
                    guard let data = try? Data(contentsOf: url) else { return }
                    applyBackground(from: data)
                }
                #endif

                Button("Restaurar fondo predeterminado") {
                    BackgroundStore.remove()
                    customBackgroundEnabled = false
                    backgroundBrightness = 0
                }
                .buttonStyle(.bordered)
                .disabled(!customBackgroundEnabled && backgroundBrightness == 0)

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Label("Brillo del fondo", systemImage: "sun.max")
                            .font(.subheadline)
                            .foregroundStyle(.white)
                        Spacer()
                        Text(brightnessLabel)
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.7))
                    }

                    HStack(spacing: 8) {
                        Image(systemName: "moon.fill")
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.7))
                        Slider(value: $backgroundBrightness, in: -0.6...0.6, step: 0.05)
                            .accessibilityLabel("Brillo del fondo")
                        Image(systemName: "sun.max.fill")
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.7))
                    }
                }

                Text("El fondo elegido se guarda solo en este dispositivo.")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.7))
            }
        }
    }

    private var aboutCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 12) {
                Label("Acerca de", systemImage: "info.circle")
                    .font(.headline)
                    .foregroundStyle(.white)

                HStack {
                    Text("Versión")
                    Spacer()
                    Text(appVersion)
                        .foregroundStyle(.white.opacity(0.7))
                }
                .font(.subheadline)
                .foregroundStyle(.white)

                Button {
                    openURL(URL(string: "https://github.com/Luminous418/GitGlass")!)
                } label: {
                    Label("Repositorio en GitHub", systemImage: "arrow.up.right.square")
                        .font(.subheadline)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.tint)
            }
        }
    }
}
