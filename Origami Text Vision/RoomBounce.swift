//
//  RoomBounce.swift
//  Origami Text Vision
//
//  Objects ▸ Bounce (4 Dec 2026, Frode: "makes the objects bounce a bit to
//  sounds, hopefully music, about 2cm max vertically, as an added special
//  effect"). The microphone hears the room — music played aloud, from this
//  headset or a speaker — and each paper hops up to 2 cm on the beat: what
//  is heard is measured, never recorded or kept. A steady hum moves
//  nothing; the hop answers a rise in loudness over the last moment, so
//  the papers fall back between beats. Each paper's hop comes a few frames
//  after another's, by its id, so the room ripples rather than jumps as
//  one. Only the card's `card.body` moves — as the carried space's spring
//  does — so its place, its collision and its saved layout never change.
//  Off at every launch: the microphone is never asked for until it is on.
//

import AVFoundation
import RealityKit
import SwiftUI
import os

@MainActor
final class RoomBounce {
    /// The highest a paper hops, in metres.
    static let maxHeight: Float = 0.02
    /// The card's moving part, as the room names it (`MapCardTick.bodyName`).
    static let bodyName = "card.body"

    /// On: the microphone listens and the papers hop.
    var isOn = false {
        didSet {
            guard isOn != oldValue else { return }
            if isOn { start() } else { stopListening() }
        }
    }
    /// The carried space's spring is moving the faces: hops wait.
    var paused: () -> Bool = { false }
    /// A card's Relative Size scale while Rel. Size is on; nil while off
    /// (4 Dec 2026, Frode: "larger objects react more to deep bass and
    /// smaller objects react more to high treble").
    var relativeScale: (String) -> Float? = { _ in nil }
    /// The most a card swells on a beat, as well as rising.
    static let maxSwell: Float = 0.08
    /// The microphone could not be had (refused, or none).
    var onUnavailable: (() -> Void)?
    /// The microphone was refused (4 Dec 2026, Frode: "it can often be a
    /// wrong tap to deny"). The system asks only once; after a refusal only
    /// Settings can allow it, so the reader is offered the way there.
    var onRefused: (() -> Void)?

    private let engine = AVAudioEngine()
    /// What the microphone has heard since the last frame, loudest RMS in
    /// each band, and the filters' state carried from buffer to buffer.
    private let heard = OSAllocatedUnfairLock(initialState: Heard())

    struct Heard: Sendable {
        var full: Float = 0
        var bass: Float = 0
        var treble: Float = 0
        var low: Float = 0
        var highIn: Float = 0
        var highOut: Float = 0
    }
    private var listening = false
    private var subscription: EventSubscription?
    private let cardQuery = EntityQuery(where: .has(EPUBNodeIDComponent.self))

    /// One band followed: quick to rise and to fall, against the last half
    /// second or so; the rise over it, against the largest rise of late, is
    /// the beat.
    private struct Follower {
        var fast: Float = 0
        var slow: Float = 0
        var risePeak: Float = 0.002
        var envelope: Float = 0
        /// How fast the beat lets go: bass is held a little longer.
        var release: Float = 9

        mutating func step(_ raw: Float, dt: Float, on: Bool) -> Float {
            fast += (raw - fast) * min(1, (raw > fast ? 40 : 12) * dt)
            slow += (raw - slow) * min(1, 1.8 * dt)
            let rise = max(0, fast - slow * 1.05)
            // Quiet music beats as high as loud; under a whisper, nothing.
            risePeak = max(rise, risePeak * (1 - 0.25 * dt), 0.0005)
            let target = on && raw > 0.0008 ? min(rise / risePeak, 1) : 0
            // Up at once, down a little slower: a hop, not a twitch.
            envelope += (target - envelope) * min(1, (target > envelope ? 45 : release) * dt)
            if !on { envelope = 0 }
            return envelope
        }
    }
    private var full = Follower()
    private var bass = Follower(release: 6)
    private var treble = Follower(release: 12)
    /// The last frames' beats (whole, bass, treble), so each paper may take
    /// one a little late.
    private var history = [SIMD3<Float>](repeating: .zero, count: 10)
    private var historyIndex = 0

    /// What a body wears now: the hop in its parent's space, and where it
    /// was left — a body put elsewhere meanwhile has a new home.
    private struct Worn {
        weak var body: Entity?
        var written: SIMD3<Float>
        var applied: SIMD3<Float>
        /// The swell worn now, and the scale it was left at.
        var writtenScale: SIMD3<Float>
        var swell: Float = 1
        /// A blob's hop rides a spring: where it is, and how fast.
        var springY: Float = 0
        var springV: Float = 0
    }

    /// Blobs bounce the other way and on a spring (4 Dec 2026, Frode:
    /// "reverse the motion so that the beat is when they move down, not up,
    /// and make them slightly more springy"): the beat pulls a blob down,
    /// and a light spring, under-damped, carries it back past its rest and
    /// settles it.
    static let blobOmega: Float = 20
    static let blobDamping: Float = 0.28
    private let blobQuery = EntityQuery(where: .has(BlobComponent.self))
    private var worn: [ObjectIdentifier: Worn] = [:]

    func install(in content: RealityViewContent) {
        guard subscription == nil else { return }
        subscription = content.subscribe(to: SceneEvents.Update.self) { [weak self] event in
            MainActor.assumeIsolated { self?.step(scene: event.scene, dt: Float(event.deltaTime)) }
        }
    }

    /// The hop a body wears now, in its parent's space — the spring takes
    /// its home without it.
    func restingOffset(_ body: Entity) -> SIMD3<Float> {
        guard let wearing = worn[ObjectIdentifier(body)], body.position == wearing.written else { return .zero }
        return wearing.applied
    }

    /// How far a card's face stands off its place in the room now, so its
    /// lines and stand follow it — nil while it rests.
    func faceShift(_ node: Entity) -> SIMD3<Float>? {
        guard !worn.isEmpty,
              let body = node.children.first(where: { $0.name == Self.bodyName }),
              let wearing = worn[ObjectIdentifier(body)],
              simd_length(wearing.applied) > 0.0005 else { return nil }
        return node.convert(direction: wearing.applied, to: nil)
    }

    // MARK: Listening

    private func start() {
        Task { @MainActor in
            // Asked every time Bounce is chosen: the first time the system
            // asks; refused before, it answers at once — and the reader is
            // shown how to allow it after all.
            guard await AVAudioApplication.requestRecordPermission() else {
                isOn = false
                onUnavailable?()
                onRefused?()
                return
            }
            guard isOn, !listening else { return }
            let session = AVAudioSession.sharedInstance()
            // Alongside whatever plays — the music itself may be ours.
            try? session.setCategory(.playAndRecord, mode: .default, options: [.mixWithOthers])
            try? session.setActive(true)
            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            guard format.channelCount > 0, format.sampleRate > 0 else {
                isOn = false
                onUnavailable?()
                return
            }
            input.installTap(onBus: 0, bufferSize: 1024, format: format,
                             block: Self.tap(heard, sampleRate: Float(format.sampleRate)))
            do {
                try engine.start()
                listening = true
            } catch {
                input.removeTap(onBus: 0)
                isOn = false
                onUnavailable?()
            }
        }
    }

    private func stopListening() {
        guard listening else { return }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        listening = false
    }

    /// The tap runs on the audio thread: made outside the main actor, so it
    /// carries none of its isolation.
    /// Three bands from one pass: the whole; the bass under a one-pole
    /// low-pass at 150 Hz; the treble over a one-pole high-pass at 3 kHz.
    nonisolated private static func tap(_ heard: OSAllocatedUnfairLock<Heard>, sampleRate: Float) -> AVAudioNodeTapBlock {
        let lowKeep = exp(-2 * Float.pi * 150 / sampleRate)
        let rc = 1 / (2 * Float.pi * 3000)
        let highKeep = rc / (rc + 1 / sampleRate)
        return { buffer, _ in
            guard let samples = buffer.floatChannelData?[0] else { return }
            let count = Int(buffer.frameLength)
            guard count > 0 else { return }
            var state = heard.withLock { $0 }
            var sum: Float = 0, bassSum: Float = 0, trebleSum: Float = 0
            for index in 0..<count {
                let x = samples[index]
                sum += x * x
                state.low = (1 - lowKeep) * x + lowKeep * state.low
                bassSum += state.low * state.low
                state.highOut = highKeep * (state.highOut + x - state.highIn)
                state.highIn = x
                trebleSum += state.highOut * state.highOut
            }
            let n = Float(count)
            let full = (sum / n).squareRoot()
            let bass = (bassSum / n).squareRoot()
            let treble = (trebleSum / n).squareRoot()
            heard.withLock {
                $0.low = state.low
                $0.highIn = state.highIn
                $0.highOut = state.highOut
                $0.full = max($0.full, full)
                $0.bass = max($0.bass, bass)
                $0.treble = max($0.treble, treble)
            }
        }
    }

    // MARK: Hopping

    private func step(scene: RealityKit.Scene, dt frame: Float) {
        guard isOn || !worn.isEmpty, frame > 0 else { return }
        let dt = min(frame, 1 / 20)
        let raw = listening ? heard.withLock { value -> SIMD3<Float> in
            let loudest = SIMD3<Float>(value.full, value.bass, value.treble)
            value.full = 0
            value.bass = 0
            value.treble = 0
            return loudest
        } : .zero
        let beats = SIMD3<Float>(full.step(raw.x, dt: dt, on: isOn),
                                 bass.step(raw.y, dt: dt, on: isOn),
                                 treble.step(raw.z, dt: dt, on: isOn))
        historyIndex = (historyIndex + 1) % history.count
        history[historyIndex] = beats

        let cards = scene.performQuery(cardQuery).map { $0 }
        // Rel. Size on: where each card's scale stands between the room's
        // smallest and largest, so the smallest hear treble, the largest bass.
        var scales: [String: Float] = [:]
        for card in cards {
            if let id = card.components[EPUBNodeIDComponent.self]?.id, let scale = relativeScale(id) {
                scales[id] = scale
            }
        }
        let smallest = scales.values.min() ?? 1, largest = scales.values.max() ?? 1
        // The blobs among them: their squash pivot's card.
        var blobs = Set<String>()
        for pivot in scene.performQuery(blobQuery) {
            var at: Entity? = pivot
            while let entity = at {
                if let id = entity.components[EPUBNodeIDComponent.self]?.id { blobs.insert(id); break }
                at = entity.parent
            }
        }

        let holding = paused()
        for card in cards {
            guard let id = card.components[EPUBNodeIDComponent.self]?.id,
                  let body = card.children.first(where: { $0.name == Self.bodyName }) else { continue }
            let key = ObjectIdentifier(body)
            var wearing = worn[key] ?? Worn(body: body, written: body.position, applied: .zero,
                                             writtenScale: body.scale)
            // Put somewhere else since (opened, carried, sprung home): that
            // place is its home now, wearing nothing; so too its size.
            if body.position != wearing.written { wearing.applied = .zero }
            if body.scale != wearing.writtenScale { wearing.swell = 1 }
            if holding {
                wearing.written = body.position
                wearing.writtenScale = body.scale
                worn[key] = wearing
                continue
            }
            let hash = Self.stableHash(id)
            let delay = Int(hash % UInt64(history.count - 1))
            let strength = 0.7 + Float((hash >> 8) % 300) / 1000
            let heardHere = history[(historyIndex - delay + history.count) % history.count]
            // The beat it answers. Rel. Size off: the whole. On: blended
            // smoothly by size — bass for the largest, treble for the
            // smallest, the whole between, so no card stands still.
            let beat: Float
            if let scale = scales[id] {
                let w = largest - smallest > 0.0001 ? (scale - smallest) / (largest - smallest) : 0.5
                let toBass = w * w, toTreble = (1 - w) * (1 - w), toWhole = 2 * w * (1 - w)
                beat = toBass * heardHere.y + toTreble * heardHere.z + toWhole * heardHere.x
            } else {
                beat = heardHere.x
            }
            var height = isOn ? Self.maxHeight * strength * beat : 0
            if blobs.contains(id) {
                // Down on the beat, sprung: pulled toward the beat's depth,
                // overshooting home between beats.
                let target = -height
                let slices = max(1, Int((dt * Self.blobOmega / 0.15).rounded(.up)))
                let h = dt / Float(slices)
                for _ in 0..<slices {
                    let accel = -Self.blobOmega * Self.blobOmega * (wearing.springY - target)
                        - 2 * Self.blobDamping * Self.blobOmega * wearing.springV
                    wearing.springV += accel * h
                    wearing.springY += wearing.springV * h
                }
                wearing.springY = min(max(wearing.springY, -Self.maxHeight * 1.5), Self.maxHeight * 1.5)
                if !wearing.springY.isFinite || !wearing.springV.isFinite {
                    wearing.springY = 0
                    wearing.springV = 0
                }
                height = wearing.springY
            }
            // A slight swell with the rise.
            let swell = isOn ? 1 + Self.maxSwell * strength * beat : 1
            if abs(swell - wearing.swell) > 0.0005 {
                body.scale *= swell / wearing.swell
                wearing.swell = swell
            }
            wearing.writtenScale = body.scale
            // Straight up in the room, whatever the card's turn or size.
            let hop = card.convert(direction: SIMD3<Float>(0, height, 0), from: nil)
            let change = hop - wearing.applied
            if simd_length(change) > 0.00002 {
                body.position += change
                wearing.applied = hop
            }
            wearing.written = body.position
            worn[key] = wearing
        }
        // Gone, or home and still with Bounce off: no longer followed.
        worn = worn.filter {
            $0.value.body?.parent != nil
                && (isOn || simd_length($0.value.applied) > 0.00002 || abs($0.value.swell - 1) > 0.0005
                    || abs($0.value.springV) > 0.0005)
        }
    }

    private static func stableHash(_ text: String) -> UInt64 {
        text.utf8.reduce(UInt64(1469598103934665603)) { ($0 ^ UInt64($1)) &* 1099511628211 }
    }
}
