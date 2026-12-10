// OrigamiTextLibraryImport.swift — File ▸ Bring In Origami Text Library…
// (10 Dec 2026, Frode: Origami Text becomes Reader).
//
// Reader is Origami Text under the Mac App Store Reader's own identity, so
// its sandbox is a new folder: the library Origami Text kept — books, drafts,
// concepts, people, the map's places, every store in its Application
// Support — and its settings stay in Origami Text's container, which a
// sandboxed app may read only once the reader has chosen it. This brings
// them in, once: the reader confirms Origami Text's Library folder (already
// selected in the panel), Reader copies its Application Support in beside
// its own — anything of the same name already here moved aside first, never
// overwritten — and takes its settings, and then quits without saving, so
// nothing in memory writes over what has just arrived. Origami Text itself
// is left exactly as it was.
//
// Not carried, because the system ties them to the app that made them:
// folder permissions (the community folder, the concepts folder, Reader's
// library) and passwords and keys in the Keychain. Reader asks for those
// again as Origami Text did the first time.

import AppKit

extension AppModel {

    /// Origami Text's bundle id: its sandbox container is named for it.
    nonisolated static let origamiTextBundleID = "info.futuretextlab.origamitext"

    /// The real home folder — inside the sandbox NSHomeDirectory() is the
    /// container's.
    private static var realHome: URL {
        if let entry = getpwuid(getuid()), let dir = entry.pointee.pw_dir {
            return URL(fileURLWithPath: String(cString: dir), isDirectory: true)
        }
        return URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
    }

    /// Origami Text's Library folder in its container.
    private static var origamiTextLibrary: URL {
        realHome.appending(path: "Library/Containers/\(origamiTextBundleID)/Data/Library", directoryHint: .isDirectory)
    }

    func bringInOrigamiTextLibrary() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = Self.origamiTextLibrary
        panel.prompt = "Bring In"
        panel.message = "Choose Origami Text\u{2019}s Library folder (it is already selected) and click Bring In. "
            + "Reader copies its books, drafts, concepts, people and settings; Origami Text is left as it was."
        guard panel.runModal() == .OK, let chosen = panel.url else { return }

        let scoped = chosen.startAccessingSecurityScopedResource()
        let fm = FileManager.default
        // The Library folder, the Data folder above it, or Application
        // Support itself — whichever was chosen.
        var support: URL?
        var preferences: URL?
        for library in [chosen, chosen.appending(path: "Library", directoryHint: .isDirectory)] {
            let candidate = library.appending(path: "Application Support", directoryHint: .isDirectory)
            if fm.fileExists(atPath: candidate.path) {
                support = candidate
                preferences = library.appending(path: "Preferences/\(Self.origamiTextBundleID).plist")
                break
            }
        }
        if support == nil, chosen.lastPathComponent == "Application Support" { support = chosen }
        let items = (support.flatMap { try? fm.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil) } ?? [])
            .filter { $0.lastPathComponent != ".DS_Store" }
        guard !items.isEmpty else {
            if scoped { chosen.stopAccessingSecurityScopedResource() }
            NSSound.beep()
            showNote("That folder holds no Origami Text library. It is in your Library ▸ Containers ▸ \(Self.origamiTextBundleID) ▸ Data ▸ Library.")
            return
        }

        let bytes = Self.allocatedSize(of: items)
        let size = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
        let alert = NSAlert()
        alert.messageText = "Bring in Origami Text\u{2019}s library?"
        alert.informativeText = "\(items.count) items, \(size), are copied into Reader, with Origami Text\u{2019}s settings. "
            + "Anything here of the same name is first moved aside into a folder \u{201C}Before Origami Text\u{201D}, not lost.\n\n"
            + "Reader then quits. Open it again to find your library; choose your community folder and concepts folder once more, "
            + "and enter any AI keys again — macOS keeps those for the app that was given them."
        alert.addButton(withTitle: "Bring In and Quit")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else {
            if scoped { chosen.stopAccessingSecurityScopedResource() }
            return
        }

        showNote("Bringing in Origami Text\u{2019}s library (\(size))…")
        let prefs = preferences
        Task.detached(priority: .userInitiated) {
            let result = Self.copyLibrary(items: items, preferences: prefs)
            await MainActor.run {
                if scoped { chosen.stopAccessingSecurityScopedResource() }
                let done = NSAlert()
                if result.failed.isEmpty {
                    done.messageText = "Origami Text\u{2019}s library is in Reader"
                    done.informativeText = "\(result.copied) items and \(result.settings) settings brought in"
                        + (result.movedAside > 0 ? "; \(result.movedAside) moved aside into \u{201C}Before Origami Text\u{201D}" : "")
                        + ". Reader quits now — open it again."
                } else {
                    done.alertStyle = .warning
                    done.messageText = "Some of Origami Text\u{2019}s library could not be brought in"
                    done.informativeText = "Not copied: " + result.failed.joined(separator: ", ")
                        + ". Everything else is in Reader. Reader quits now — open it again."
                }
                done.addButton(withTitle: "Quit Reader")
                done.runModal()
                // Out without the quitting saves: the stores in memory are
                // the empty ones this launch began with, and would write
                // over what has just come in.
                UserDefaults.standard.synchronize()
                _exit(0)
            }
        }
    }

    /// The bytes the items take on disk.
    nonisolated private static func allocatedSize(of items: [URL]) -> Int64 {
        var total: Int64 = 0
        let keys: [URLResourceKey] = [.totalFileAllocatedSizeKey, .isDirectoryKey]
        for item in items {
            if let values = try? item.resourceValues(forKeys: Set(keys)), values.isDirectory != true {
                total += Int64(values.totalFileAllocatedSize ?? 0)
                continue
            }
            guard let walk = FileManager.default.enumerator(at: item, includingPropertiesForKeys: keys) else { continue }
            for case let file as URL in walk {
                total += Int64((try? file.resourceValues(forKeys: [.totalFileAllocatedSizeKey]))?.totalFileAllocatedSize ?? 0)
            }
        }
        return total
    }

    /// Copies each item into Reader's Application Support — Origami Text's
    /// own-named folder (its voices) as Reader's — moving aside anything of
    /// the same name first; then its settings, but none of its folder
    /// permissions (bookmarks resolve only for the app that made them) nor
    /// the system's own keys.
    nonisolated private static func copyLibrary(items: [URL], preferences: URL?)
        -> (copied: Int, movedAside: Int, settings: Int, failed: [String]) {
        let fm = FileManager.default
        guard let mine = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return (0, 0, 0, items.map(\.lastPathComponent))
        }
        try? fm.createDirectory(at: mine, withIntermediateDirectories: true)
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: ".")
        let aside = mine.appending(path: "Before Origami Text \(stamp)", directoryHint: .isDirectory)
        var copied = 0, movedAside = 0
        var failed: [String] = []
        for item in items {
            let name = item.lastPathComponent == "Origami Text" ? "Reader" : item.lastPathComponent
            let destination = mine.appending(path: name)
            do {
                if fm.fileExists(atPath: destination.path) {
                    try fm.createDirectory(at: aside, withIntermediateDirectories: true)
                    try fm.moveItem(at: destination, to: aside.appending(path: name))
                    movedAside += 1
                }
                try fm.copyItem(at: item, to: destination)
                copied += 1
            } catch {
                failed.append(item.lastPathComponent)
            }
        }
        var settings = 0
        if let preferences, let stored = NSDictionary(contentsOf: preferences) as? [String: Any] {
            let defaults = UserDefaults.standard
            for (key, value) in stored {
                let lowered = key.lowercased()
                guard !key.hasPrefix("NS"), !key.hasPrefix("Apple"), !key.hasPrefix("com.apple"),
                      !lowered.contains("bookmark") else { continue }
                defaults.set(value, forKey: key)
                settings += 1
            }
        }
        return (copied, movedAside, settings, failed)
    }
}
