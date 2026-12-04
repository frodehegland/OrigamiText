//
//  VimeoStereo.swift
//  Origami Text Vision
//
//  A Vimeo spatial video in 3D, in the page and in its window (4 Dec 2026,
//  Frode: "the spatial video from vimeo in the page does not look 3d
//  anymore"). Vimeo's web player is flat whatever it plays; Author plays
//  Vimeo's own file in Apple's player, which shows both eyes of a spatial
//  (MV-HEVC) video. Brought here from Author (AuthorMobile/Views/Others/
//  VideoEmbeds.swift, VimeoAccess), with Origami Text's own token: Author's
//  is in Author's keychain, which this app cannot read. Without a token, the
//  web player, as before.
//

import SwiftUI
import AVKit
import Security

/// The Vimeo access token, kept in this app's keychain, and the streams it
/// opens. Read only when a Vimeo video is played — never at launch.
@MainActor
enum VimeoAccess {
    private static let service = "info.futuretextlab.origamitext.vimeo"

    static var token: String {
        get {
            let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                        kSecAttrService as String: service,
                                        kSecReturnData as String: true,
                                        kSecMatchLimit as String: kSecMatchLimitOne]
            var result: AnyObject?
            guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
                  let data = result as? Data else { return "" }
            return String(decoding: data, as: UTF8.self)
        }
        set {
            let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                       kSecAttrService as String: service]
            SecItemDelete(base as CFDictionary)
            let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            var item = base
            item[kSecValueData as String] = Data(trimmed.utf8)
            SecItemAdd(item as CFDictionary, nil)
        }
    }

    /// The streams already found this session, by video.
    private static var found: [String: URL] = [:]

    /// The video's own file or stream from Vimeo's API, as Author finds it —
    /// nil without a token, or when Vimeo will not give it. A video Vimeo
    /// does not mark spatial plays its uploaded original when that holds both
    /// eyes (Vimeo's own renditions of it are flat); else HLS, else the
    /// largest file.
    static func stream(for video: YouTubeVideo) async -> URL? {
        guard video.isVimeo else { return nil }
        let key = video.id + (video.hash ?? "")
        if let known = found[key] { return known }
        let token = token
        guard !token.isEmpty else { return nil }
        let path = video.id + (video.hash.map { ":\($0)" } ?? "")
        guard let url = URL(string: "https://api.vimeo.com/videos/\(path)?fields=play,files,download,spatial")
        else { return nil }
        var request = URLRequest(url: url)
        request.setValue("bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/vnd.vimeo.*+json;version=3.4", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }

        let play = json["play"] as? [String: Any]
        let isSpatial = json["spatial"] is [String: Any]
        var chosen: URL?
        if !isSpatial, let original = (json["download"] as? [[String: Any]])?
            .first(where: { ($0["quality"] as? String) == "source" || ($0["rendition"] as? String) == "source" })?["link"] as? String,
           let originalURL = URL(string: original),
           await holdsStereo(originalURL) {
            chosen = originalURL
        }
        func largest(_ files: [[String: Any]]?) -> URL? {
            (files ?? [])
                .filter { ($0["link"] as? String) != nil }
                .max { ($0["width"] as? Int ?? 0) < ($1["width"] as? Int ?? 0) }
                .flatMap { ($0["link"] as? String).flatMap(URL.init(string:)) }
        }
        if chosen == nil, let hls = (play?["hls"] as? [String: Any])?["link"] as? String { chosen = URL(string: hls) }
        if chosen == nil { chosen = largest(play?["progressive"] as? [[String: Any]]) }
        let files = json["files"] as? [[String: Any]]
        if chosen == nil, let hls = files?.first(where: { ($0["quality"] as? String) == "hls" })?["link"] as? String {
            chosen = URL(string: hls)
        }
        if chosen == nil { chosen = largest(files) }
        if let chosen { found[key] = chosen }
        return chosen
    }

    /// Whether a file's video holds both eyes (MV-HEVC), read from its header.
    static func holdsStereo(_ url: URL) async -> Bool {
        guard let tracks = try? await asset(url).loadTracks(withMediaCharacteristic: .containsStereoMultiviewVideo)
        else { return false }
        return !tracks.isEmpty
    }

    /// Vimeo serves an uploaded original untyped, which AVFoundation will not
    /// open; told it is a QuickTime movie, it opens, stereo track and all.
    static func asset(_ url: URL) -> AVURLAsset {
        let isOriginal = url.path.contains("/download/") || url.query?.contains("source=1") == true
        // Dropbox serves a shared file as plain bytes, too (4 Dec 2026): told
        // what it is by its own extension, AVFoundation opens it.
        let host = url.host?.lowercased() ?? ""
        if host.hasSuffix("dropbox.com") || host.hasSuffix("dropboxusercontent.com") {
            let type = url.pathExtension.lowercased() == "mov" ? "video/quicktime" : "video/mp4"
            return AVURLAsset(url: url, options: [AVURLAssetOverrideMIMETypeKey: type])
        }
        return AVURLAsset(url: url, options: isOriginal ? [AVURLAssetOverrideMIMETypeKey: "video/quicktime"] : nil)
    }

    static func player(_ url: URL, start: Int?) -> AVPlayer {
        let player = AVPlayer(playerItem: AVPlayerItem(asset: asset(url)))
        if let start { player.seek(to: CMTime(seconds: Double(start), preferredTimescale: 600)) }
        return player
    }
}

/// Apple's player, for a Vimeo stream: a spatial video in stereo.
struct NativeVideoPlayer: UIViewControllerRepresentable {
    let url: URL
    var start: Int?

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        let player = VimeoAccess.player(url, start: start)
        controller.player = player
        player.play()
        return controller
    }

    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {}

    static func dismantleUIViewController(_ controller: AVPlayerViewController, coordinator: ()) {
        controller.player?.pause()
    }
}

/// Settings ▸ Videos: the Vimeo access token, as Author's.
struct VimeoSettingsSection: View {
    @State private var token = ""
    @State private var loaded = false

    var body: some View {
        Section {
            SecureField("Vimeo Access Token", text: $token)
                .textContentType(.password)
                .onSubmit { VimeoAccess.token = token }
                .onChange(of: token) { _, value in if loaded { VimeoAccess.token = value } }
        } header: {
            Text("Videos")
        } footer: {
            Text("With a personal access token from your Vimeo account (developer.vimeo.com ▸ My Apps ▸ your app ▸ Generate an access token, Authenticated, with Private and Video Files scopes), your own Vimeo videos play in Apple's player — a spatial video in stereo, in the page and in its window. Without it, Vimeo's web player, flat. The same token as Author's; each app keeps its own copy.")
        }
        // Read when Settings opens, not at launch.
        .task {
            token = VimeoAccess.token
            loaded = true
        }
    }
}
