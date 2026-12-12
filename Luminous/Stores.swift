import Foundation
import ImageIO
import Observation
import Security
import UniformTypeIdentifiers
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

#if canImport(UIKit)
typealias PlatformImage = UIImage
#else
typealias PlatformImage = NSImage
#endif

// MARK: - Keychain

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

    #if os(macOS)
    /// En macOS se guarda en un archivo con permisos 0600 (solo el usuario), sin diálogos
    /// del llavero ni problemas de entitlements al firmar la app ad hoc.
    private static var tokenURL: URL {
        BackgroundStore.directoryURL.appendingPathComponent("github-pat")
    }

    static var token: String {
        get {
            guard let data = try? Data(contentsOf: tokenURL),
                  let value = String(data: data, encoding: .utf8) else { return "" }
            return value.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        set {
            let value = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if value.isEmpty {
                try? FileManager.default.removeItem(at: tokenURL)
            } else {
                BackgroundStore.ensureDirectory()
                try? Data(value.utf8).write(to: tokenURL, options: .atomic)
                try? FileManager.default.setAttributes(
                    [.posixPermissions: 0o600],
                    ofItemAtPath: tokenURL.path
                )
            }
        }
    }
    #else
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
    #endif
}

// MARK: - Favoritos

/// Favoritos locales por "owner/repo". Usa la misma clave y formato que la versión anterior
/// (`favoriteRepos` con un JSON de `[String]`), así no se pierden al actualizar.
@MainActor
@Observable
final class FavoritesStore {
    private(set) var names: [String]
    private let key = "favoriteRepos"

    init() {
        let data = UserDefaults.standard.data(forKey: key) ?? Data()
        names = (try? JSONDecoder().decode([String].self, from: data)) ?? []
    }

    func contains(_ repo: Repo) -> Bool {
        names.contains { $0.caseInsensitiveCompare(repo.fullName) == .orderedSame }
    }

    func toggle(_ repo: Repo) {
        if let index = names.firstIndex(where: { $0.caseInsensitiveCompare(repo.fullName) == .orderedSame }) {
            names.remove(at: index)
        } else {
            names.append(repo.fullName)
        }
        UserDefaults.standard.set(try? JSONEncoder().encode(names), forKey: key)
    }
}

// MARK: - Fondo

enum BackgroundStore {
    static let key = "customBackgroundEnabled"
    static let brightnessKey = "customBackgroundBrightness"
    static let filename = "customBackground.jpg"

    static var documentsURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    /// macOS guarda todo en `~/Library/Application Support/GitGlass`; iOS mantiene Documents.
    static var directoryURL: URL {
        #if os(macOS)
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("GitGlass", isDirectory: true)
        #else
        documentsURL
        #endif
    }

    static var fileURL: URL {
        directoryURL.appendingPathComponent(filename)
    }

    static func ensureDirectory() {
        #if os(macOS)
        try? FileManager.default.createDirectory(
            at: directoryURL,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        #endif
    }

    /// Guarda la imagen como JPEG (máx. 2000 px por lado) vía ImageIO, válido en iOS y macOS.
    @discardableResult
    static func save(data: Data) -> Bool {
        ensureDirectory()
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return false }

        let thumbnailOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 2000
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(
            source,
            0,
            thumbnailOptions as CFDictionary
        ) else { return false }

        guard let destination = CGImageDestinationCreateWithURL(
            fileURL as CFURL,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else { return false }

        CGImageDestinationAddImage(
            destination,
            image,
            [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary
        )
        return CGImageDestinationFinalize(destination)
    }

    static func load() -> PlatformImage? {
        #if canImport(UIKit)
        UIImage(contentsOfFile: fileURL.path)
        #else
        NSImage(contentsOf: fileURL)
        #endif
    }

    static func remove() {
        try? FileManager.default.removeItem(at: fileURL)
    }
}
