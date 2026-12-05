import Foundation
import Observation
import Security
import UIKit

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

    static var fileURL: URL {
        documentsURL.appendingPathComponent(filename)
    }

    @discardableResult
    static func save(_ image: UIImage) -> Bool {
        guard let resized = resized(image),
              let data = resized.jpegData(compressionQuality: 0.8) else { return false }
        do {
            try data.write(to: fileURL, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    static func load() -> UIImage? {
        UIImage(contentsOfFile: fileURL.path)
    }

    static func remove() {
        try? FileManager.default.removeItem(at: fileURL)
    }

    static func resized(_ image: UIImage) -> UIImage? {
        let maxDimension: CGFloat = 2000
        let size = image.size
        let largest = max(size.width, size.height)
        guard largest > maxDimension else { return image }
        let scale = maxDimension / largest
        let newSize = CGSize(width: size.width * scale, height: size.height * scale)
        let renderer = UIGraphicsImageRenderer(size: newSize)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: newSize))
        }
    }
}
