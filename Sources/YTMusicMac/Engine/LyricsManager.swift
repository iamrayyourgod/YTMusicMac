import Combine
import Foundation

private struct LRCLibRecord: Decodable {
    let id: Int?
    let trackName: String?
    let artistName: String?
    let albumName: String?
    let duration: Double?
    let instrumental: Bool?
    let plainLyrics: String?
    let syncedLyrics: String?
}

@MainActor
final class LyricsManager {
    private let appState: AppState
    private var fetchTask: Task<Void, Never>?
    private var lastFetchedKey: String = ""
    private var cache: [String: (synced: [LyricLine], plain: [String], source: String)] = [:]
    private var cancellables = Set<AnyCancellable>()

    init(appState: AppState) {
        self.appState = appState
        setupObservers()
    }

    private func setupObservers() {
        appState.$track
            .receive(on: DispatchQueue.main)
            .sink { [weak self] track in
                guard let self else { return }
                self.handleTrackUpdate(track)
            }
            .store(in: &cancellables)

        appState.settings.$lyricsTimeOffset
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                self.updateActiveLine(currentTime: self.appState.track.currentTime)
            }
            .store(in: &cancellables)

        appState.$inPageLyricsText
            .receive(on: DispatchQueue.main)
            .sink { [weak self] text in
                guard let self, !text.isEmpty else { return }
                if self.appState.syncedLyrics.isEmpty && self.appState.plainLyrics.isEmpty {
                    let lines = text
                        .components(separatedBy: .newlines)
                        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                        .filter { !$0.isEmpty }
                    if !lines.isEmpty {
                        self.appState.plainLyrics = lines
                        self.appState.lyricsSourceLabel = "YouTube Music 歌词"
                    }
                }
            }
            .store(in: &cancellables)
    }

    private func handleTrackUpdate(_ track: TrackInfo) {
        guard track.hasTrack, !track.isAd else { return }

        let key = track.trackKey
        if key != lastFetchedKey {
            lastFetchedKey = key
            appState.inPageLyricsText = ""
            fetchLyrics(for: track)
        }

        updateActiveLine(currentTime: track.currentTime)
    }

    func refetchCurrentTrack() {
        let track = appState.track
        guard track.hasTrack else { return }
        cache.removeValue(forKey: track.trackKey)
        lastFetchedKey = track.trackKey
        fetchLyrics(for: track)
    }

    private func fetchLyrics(for track: TrackInfo) {
        fetchTask?.cancel()

        let key = track.trackKey
        if let cached = cache[key] {
            appState.syncedLyrics = cached.synced
            appState.plainLyrics = cached.plain
            appState.lyricsSourceLabel = cached.source
            appState.isFetchingLyrics = false
            updateActiveLine(currentTime: track.currentTime)
            return
        }

        appState.syncedLyrics = []
        appState.plainLyrics = []
        appState.currentLyricIndex = nil
        appState.lyricsSourceLabel = ""
        appState.isFetchingLyrics = true

        let cleanedTitle = Self.cleanTitle(track.title)
        let cleanedArtist = Self.cleanArtist(track.artist)
        let cleanedAlbum = track.album.trimmingCharacters(in: .whitespacesAndNewlines)
        let duration = track.duration

        fetchTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 320_000_000)
            guard let self, !Task.isCancelled else { return }

            let session = ProxyHelper.sharedSession(for: self.appState.settings)
            let result = await Self.queryLRCLib(
                session: session,
                title: cleanedTitle,
                artist: cleanedArtist,
                album: cleanedAlbum,
                duration: duration
            )

            guard !Task.isCancelled else { return }
            self.appState.isFetchingLyrics = false

            if let result {
                self.cache[key] = result
                self.appState.syncedLyrics = result.synced
                self.appState.plainLyrics = result.plain
                self.appState.lyricsSourceLabel = result.source
                self.updateActiveLine(currentTime: self.appState.track.currentTime)
            } else if !self.appState.inPageLyricsText.isEmpty {
                let lines = self.appState.inPageLyricsText
                    .components(separatedBy: .newlines)
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                self.appState.plainLyrics = lines
                self.appState.lyricsSourceLabel = "YouTube Music 歌词"
            } else {
                self.appState.lyricsSourceLabel = "未找到同步歌词"
            }
        }
    }

    private func updateActiveLine(currentTime: Double) {
        guard !appState.syncedLyrics.isEmpty else {
            appState.currentLyricIndex = nil
            return
        }

        let adjusted = currentTime + appState.settings.lyricsTimeOffset
        var active: Int? = nil

        var low = 0
        var high = appState.syncedLyrics.count - 1
        while low <= high {
            let mid = (low + high) / 2
            if appState.syncedLyrics[mid].time <= adjusted + 0.08 {
                active = mid
                low = mid + 1
            } else {
                high = mid - 1
            }
        }

        if appState.currentLyricIndex != active {
            appState.currentLyricIndex = active
        }
    }

    private static func queryLRCLib(
        session: URLSession,
        title: String,
        artist: String,
        album: String,
        duration: Double
    ) async -> (synced: [LyricLine], plain: [String], source: String)? {
        guard !title.isEmpty else { return nil }

        // 1. Exact /api/get
        if !artist.isEmpty {
            var comps = URLComponents(string: "https://lrclib.net/api/get")
            var items = [
                URLQueryItem(name: "track_name", value: title),
                URLQueryItem(name: "artist_name", value: artist)
            ]
            if !album.isEmpty {
                items.append(URLQueryItem(name: "album_name", value: album))
            }
            if duration > 10 {
                items.append(URLQueryItem(name: "duration", value: String(Int(duration.rounded()))))
            }
            comps?.queryItems = items

            if let url = comps?.url, let (data, resp) = try? await session.data(from: url),
               let http = resp as? HTTPURLResponse, http.statusCode == 200,
               let rec = try? JSONDecoder().decode(LRCLibRecord.self, from: data),
               let parsed = extractFromRecord(rec) {
                return parsed
            }
        }

        // 2. Search with track_name + artist_name (more accurate than freeform q)
        if !artist.isEmpty {
            if let found = await searchLRCLib(
                session: session,
                items: [
                    URLQueryItem(name: "track_name", value: title),
                    URLQueryItem(name: "artist_name", value: artist)
                ],
                duration: duration
            ) {
                return found
            }
        }

        // 3. Fallback freeform search with "title artist" then title only
        let queries = artist.isEmpty ? [title] : ["\(title) \(artist)", title]
        for query in queries {
            if let found = await searchLRCLib(
                session: session,
                items: [URLQueryItem(name: "q", value: query)],
                duration: duration
            ) {
                return found
            }
        }

        return nil
    }

    private static func searchLRCLib(
        session: URLSession,
        items: [URLQueryItem],
        duration: Double
    ) async -> (synced: [LyricLine], plain: [String], source: String)? {
        var comps = URLComponents(string: "https://lrclib.net/api/search")
        comps?.queryItems = items
        guard let url = comps?.url,
              let (data, resp) = try? await session.data(from: url),
              let http = resp as? HTTPURLResponse, http.statusCode == 200,
              let list = try? JSONDecoder().decode([LRCLibRecord].self, from: data),
              !list.isEmpty else {
            return nil
        }

        // Prefer synced lyrics with closest duration (within 25s if duration is known)
        let syncedCandidates = list.filter { !($0.syncedLyrics ?? "").isEmpty }
        if let bestSynced = syncedCandidates.min(by: { a, b in
            let da = abs((a.duration ?? duration) - duration)
            let db = abs((b.duration ?? duration) - duration)
            return da < db
        }) {
            if duration <= 10 || abs((bestSynced.duration ?? duration) - duration) <= 35 {
                if let parsed = extractFromRecord(bestSynced) {
                    return parsed
                }
            }
        }

        if let firstPlain = list.first(where: { !($0.plainLyrics ?? "").isEmpty }),
           let parsed = extractFromRecord(firstPlain) {
            return parsed
        }
        return nil
    }

    private static func extractFromRecord(_ record: LRCLibRecord) -> (synced: [LyricLine], plain: [String], source: String)? {
        if let synced = record.syncedLyrics, !synced.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let lines = parseLRC(synced)
            if !lines.isEmpty {
                return (lines, [], "LRCLIB 同步歌词")
            }
        }
        if let plain = record.plainLyrics, !plain.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let lines = plain
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            if !lines.isEmpty {
                return ([], lines, "LRCLIB 静态歌词")
            }
        }
        if record.instrumental == true {
            return ([LyricLine(time: 0, text: "♪ 纯音乐，请欣赏 ♪", translation: nil)], [], "纯音乐")
        }
        return nil
    }

    static func parseLRC(_ lrc: String) -> [LyricLine] {
        let pattern = #"\[(\d{1,3}):(\d{2})(?:[\.:](\d{1,3}))?\]"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }

        var rawEntries: [(Double, String)] = []

        for rawLine in lrc.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }

            let nsLine = line as NSString
            let matches = regex.matches(in: line, range: NSRange(location: 0, length: nsLine.length))
            guard !matches.isEmpty else { continue }

            let lastEnd = matches.last!.range.location + matches.last!.range.length
            let text = nsLine.substring(from: lastEnd).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }

            for match in matches {
                let minStr = nsLine.substring(with: match.range(at: 1))
                let secStr = nsLine.substring(with: match.range(at: 2))
                var fracSeconds = 0.0
                if match.range(at: 3).location != NSNotFound {
                    let fracStr = nsLine.substring(with: match.range(at: 3))
                    if let f = Double(fracStr) {
                        fracSeconds = fracStr.count == 2 ? f / 100.0 : (fracStr.count == 1 ? f / 10.0 : f / 1000.0)
                    }
                }
                if let mins = Double(minStr), let secs = Double(secStr) {
                    rawEntries.append((mins * 60.0 + secs + fracSeconds, text))
                }
            }
        }

        rawEntries.sort { $0.0 < $1.0 }

        var merged: [LyricLine] = []
        for (time, text) in rawEntries {
            if let last = merged.last, abs(last.time - time) < 0.05, last.translation == nil, last.text != text {
                merged[merged.count - 1].translation = text
            } else {
                merged.append(LyricLine(time: time, text: text, translation: nil))
            }
        }
        return merged
    }

    private static func cleanTitle(_ title: String) -> String {
        var result = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let patterns = [
            #"\s*[\(\[【（]\s*(?:Official\s+)?(?:Music\s+)?(?:Video|Audio|Lyric\s+Video|Lyrics|MV|HD|4K|Visualizer|Live|Remastered(?:\s+\d{4})?|官方MV|完整版|高清|歌词版|纯享版)\s*[\)\]】）]"#,
            #"\s*[\(\[（]\s*(?:feat\.|ft\.|featuring)[^\)\]）]*[\)\]）]"#
        ]
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
                let range = NSRange(location: 0, length: (result as NSString).length)
                result = regex.stringByReplacingMatches(in: result, range: range, withTemplate: "")
            }
        }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func cleanArtist(_ artist: String) -> String {
        var result = artist.trimmingCharacters(in: .whitespacesAndNewlines)
        // Strip "• Album • Year" if mediaSession concatenated them
        if let bullet = result.firstIndex(where: { $0 == "•" || $0 == "·" }) {
            result = String(result[..<bullet]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        for suffix in [" - Topic", "VEVO", " Official", "官方频道"] {
            if result.lowercased().hasSuffix(suffix.lowercased()) {
                result = String(result.dropLast(suffix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        for sep in [", ", "、", " & ", " / ", " x ", " feat. "] {
            if let range = result.range(of: sep, options: .caseInsensitive) {
                result = String(result[..<range.lowerBound])
                break
            }
        }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
