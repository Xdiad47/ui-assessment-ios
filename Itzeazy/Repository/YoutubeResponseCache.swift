import Foundation
import CryptoKit

/// Keeps each YouTube answer from the Itzeazy backend on the phone for 24 hours, so opening the
/// Video Tutorials screens again doesn't call the backend (and spend YouTube quota) every time.
/// Mirrors Android's `YoutubeResponseCache.kt`.
///
/// - Fresh copy (under 24 h old): used as is, no network call.
/// - Older copy: fetched again and saved over the old one.
/// - Fetch fails but an older copy exists: the older copy is shown instead of an error.
/// Only successful answers are ever saved. The folder is the app's Caches directory, which iOS may
/// clear when storage is low; the app then simply fetches again.
actor YoutubeResponseCache {

    static let shared = YoutubeResponseCache()

    private let timeToLive: TimeInterval = 24 * 60 * 60
    private var inFlight: [String: Task<Data, Error>] = [:]

    private let directory: URL? = {
        guard let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        let folder = base.appendingPathComponent("youtube_cache", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }()

    /// `validate` runs on a fresh answer before it is saved (e.g. a trial decode), so a bad answer is never kept.
    func data(for url: URL, session: URLSession, validate: (Data) throws -> Void) async throws -> Data {
        let key = url.absoluteString
        let saved = read(key)
        if let saved, Date().timeIntervalSince(saved.savedAt) < timeToLive {
            return saved.data
        }

        do {
            // One caller per key at a time, so Home and a category screen asking for the same data
            // together make a single backend call.
            if let existing = inFlight[key] { return try await existing.value }

            let task = Task<Data, Error> {
                let (data, response) = try await session.data(from: url)
                guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                    throw URLError(.badServerResponse)
                }
                return data
            }
            inFlight[key] = task
            defer { inFlight[key] = nil }

            let data = try await task.value
            try validate(data)
            write(key, data)
            return data
        } catch {
            if let saved {
                print("[YoutubeCache] Fetch failed for \(key), showing the saved copy: \(error.localizedDescription)")
                return saved.data
            }
            throw error
        }
    }

    private func file(for key: String) -> URL? {
        let name = SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
        return directory?.appendingPathComponent(name + ".json")
    }

    private func read(_ key: String) -> (savedAt: Date, data: Data)? {
        guard let file = file(for: key),
              let attributes = try? FileManager.default.attributesOfItem(atPath: file.path),
              let savedAt = attributes[.modificationDate] as? Date,
              let data = try? Data(contentsOf: file) else { return nil }
        return (savedAt, data)
    }

    private func write(_ key: String, _ data: Data) {
        guard let file = file(for: key) else { return }
        try? data.write(to: file, options: .atomic)
    }
}
