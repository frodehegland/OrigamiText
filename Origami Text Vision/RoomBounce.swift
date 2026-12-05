//
//  RoomBounce.swift
//  Origami Text Vision
//
//  Objects ▸ Bounce (4 Dec 2026, Frode: "makes the objects bounce a bit to
//  sounds, hopefully music, about 2cm max vertically, as an added special
//  effect"). The microphone hears the room — music played aloud, from this
//  headset or a speaker — and each paper hops up to 2 cm: what is heard is
//  measured, never recorded or kept. Only the card's `card.body` moves — as
//  the carried space's spring does — so its place, its collision and its
//  saved layout never change. Off at every launch: the microphone is never
//  asked for until it is on.
//
//  To the beat, not the loudness (5 Dec 2026, Frode: "the movement best
//  looks like it fits music, not just accurate movement"). It followed
//  loudness until then, so a swell or a voice moved the papers as much as a
//  drum, and each paper took the beat up to ten frames late, by its id,
//  which smeared every beat across the room. Now:
//
//  1. Onsets: each block of sound is taken apart by frequency (an FFT) and
//     what grew since the last block is summed — spectral flux — in three
//     bands: kick (40–150 Hz), snare (150 Hz–4 kHz), hi-hat (5–16 kHz).
//     A sound starting is a peak well above the moment's run.
//  2. Tempo and phase: the onsets of the last six seconds are compared with
//     themselves shifted (autocorrelation) for the beat's length, leaning to
//     about 120 BPM so half and double time are not taken; a beat clock runs
//     at that length and each onset near its tick nudges it into step
//     (after Adam Stark's BTrack).
//  3. The hop: a paper leaves the ground on the beat and lands on the next,
//     a gravity arc whose time in the air is the beat — the contact, which
//     the eye reads as the beat, falls on it. The clock is read a little
//     ahead, so the landing is not late for the headset's own delay. How
//     high is how hard the beat was hit; when, never.
//  4. The room: no more random lateness — the papers ripple across the room
//     within a 32nd note, left to right; the bar's first beat (the beat of
//     four that carries the most kick) hops highest; with Rel. Size on the
//     largest answer the kick, the smallest the hi-hat. With no steady beat
//     (speech, ambient sound, silence) nothing hops: the papers sway gently
//     with the loudness instead, and the two blend as the beat is found or
//     lost.
//

import Accelerate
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
    /// The onset frames the audio thread has made since the last frame.
    private let heard = OSAllocatedUnfairLock(initialState: [OnsetFrame]())
    private var listening = false
    private var subscription: EventSubscription?
    private let cardQuery = EntityQuery(where: .has(EPUBNodeIDComponent.self))

    /// The beat clock, fed the onset frames.
    private var tracker = BeatTracker(rate: 93.75)
    /// How far ahead the clock is read: the headset's frames still to show
    /// and the sound's way from the speaker, so a landing is not late.
    static let lead: Double = 0.04
    /// The blobs' spring lags its pull a little: read further ahead.
    static let blobLead: Double = 0.04
    /// The papers ripple across the room within this much of a beat (a 32nd
    /// note): left first, right last, one wave rather than a smear.
    static let rippleSpan: Double = 0.125

    /// The beat in hand: which, and how hard each band hit it (kick, snare,
    /// hi-hat, 0…1). A hop leaves before its beat is heard, so it starts at
    /// a guess from the last one and rises to the hit as it comes.
    private var beatIndex: Int?
    private var amps = SIMD3<Float>.zero
    /// The kick each of the four beats of a bar has carried of late: the
    /// most is the bar's first beat.
    private var barKick = [Float](repeating: 0, count: 4)
    /// How sure the beat is, smoothed: 1 hops, 0 sways.
    private var beatMix: Float = 0
    /// The loudness sway, for when there is no beat.
    private var sway: Float = 0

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
            let analyzer = OnsetAnalyzer(sampleRate: Float(format.sampleRate))
            tracker = BeatTracker(rate: format.sampleRate / Double(OnsetAnalyzer.hop))
            beatIndex = nil
            amps = .zero
            barKick = [0, 0, 0, 0]
            heard.withLock { $0.removeAll() }
            input.installTap(onBus: 0, bufferSize: 1024, format: format,
                             block: Self.tap(heard, analyzer: analyzer, latency: session.inputLatency))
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
    /// carries none of its isolation. Each block is timed by the clock the
    /// frames are (host time, less the microphone's own delay), so a beat
    /// is placed where it was played however late the block arrives.
    nonisolated private static func tap(_ heard: OSAllocatedUnfairLock<[OnsetFrame]>,
                                        analyzer: OnsetAnalyzer,
                                        latency: TimeInterval) -> AVAudioNodeTapBlock {
        return { buffer, when in
            guard let samples = buffer.floatChannelData?[0] else { return }
            let count = Int(buffer.frameLength)
            guard count > 0 else { return }
            let time = when.isHostTimeValid
                ? AVAudioTime.seconds(forHostTime: when.hostTime) - latency
                : CACurrentMediaTime() - Double(count) / Double(analyzer.sampleRate)
            let frames = analyzer.process(samples, count: count, time: time)
            guard !frames.isEmpty else { return }
            heard.withLock {
                $0.append(contentsOf: frames)
                // Nobody reading (the room closed): keep only the last few seconds.
                if $0.count > 600 { $0.removeFirst($0.count - 600) }
            }
        }
    }

    // MARK: Hopping

    private func step(scene: RealityKit.Scene, dt frame: Float) {
        guard isOn || !worn.isEmpty, frame > 0 else { return }
        let dt = min(frame, 1 / 20)
        if listening {
            let frames = heard.withLock { pending -> [OnsetFrame] in
                let taken = pending
                pending.removeAll(keepingCapacity: true)
                return taken
            }
            for onsetFrame in frames { tracker.add(onsetFrame) }
        }
        let now = CACurrentMediaTime()
        tracker.settle(now: now)

        // How sure the beat is, eased over about a second each way.
        let sure: Float = isOn ? tracker.confidence : 0
        beatMix += (sure - beatMix) * min(1, 1.5 * dt)
        // The sway: the loudness's rises, smoothed to about 3 Hz.
        let loud: Float = isOn ? tracker.swell : 0
        sway += (loud - sway) * min(1, 2 * .pi * 3 * dt)

        // The beat in hand, read a little ahead.
        let beat = tracker.beat(at: now + Self.lead)
        var accent: Float = 0.85
        if let beat, let period = tracker.period {
            if beat.index != beatIndex {
                // A new beat: the last one's kick counted to its place in
                // the bar; this one expected like it until it is heard.
                if let last = beatIndex {
                    let place = ((last % 4) + 4) % 4
                    for i in barKick.indices { barKick[i] *= 0.94 }
                    barKick[place] += amps.x
                }
                beatIndex = beat.index
                amps *= 0.6
            }
            // Rising to the hit as it is heard, for the first third of the
            // flight — later, a change would show as a jolt.
            if beat.phase < 0.35 {
                let beatTime = tracker.time(ofBeat: beat.index)
                amps = simd_max(amps, tracker.strongest(from: beatTime - 0.12 * period,
                                                        to: beatTime + 0.3 * period))
            }
            let mean = barKick.reduce(0, +) / 4
            if let most = barKick.indices.max(by: { barKick[$0] < barKick[$1] }), mean > 0.05 {
                let place = ((beat.index % 4) + 4) % 4
                accent = place == most && barKick[most] > mean * 1.25 ? 1 : 0.75
            }
        } else {
            beatIndex = nil
            amps *= max(0, 1 - 4 * dt)
        }
        let beatsPerSecond = tracker.period.map { 1 / $0 } ?? 2

        let cards = scene.performQuery(cardQuery).map { $0 }
        // Rel. Size on: where each card's scale stands between the room's
        // smallest and largest, so the smallest hear treble, the largest bass.
        var scales: [String: Float] = [:]
        // And across the room, left to right, for the ripple.
        var across: [ObjectIdentifier: Float] = [:]
        var leftmost = Float.greatestFiniteMagnitude, rightmost = -Float.greatestFiniteMagnitude
        for card in cards {
            if let id = card.components[EPUBNodeIDComponent.self]?.id, let scale = relativeScale(id) {
                scales[id] = scale
            }
            let x = card.position(relativeTo: nil).x
            across[ObjectIdentifier(card)] = x
            leftmost = min(leftmost, x)
            rightmost = max(rightmost, x)
        }
        let smallest = scales.values.min() ?? 1, largest = scales.values.max() ?? 1
        let width = rightmost - leftmost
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
            // Each paper a little stronger or weaker than the next, by its
            // id — never later.
            let strength = 0.7 + Float((Self.stableHash(id) >> 8) % 300) / 1000
            // Which band it answers. Rel. Size off: the whole (kick or
            // snare, whichever hit). On: blended smoothly by size — kick for
            // the largest, hi-hat for the smallest, the whole between.
            let whole = max(amps.x, amps.y)
            let hit: Float
            if let scale = scales[id] {
                let w = largest - smallest > 0.0001 ? (scale - smallest) / (largest - smallest) : 0.5
                let toBass = w * w, toTreble = (1 - w) * (1 - w), toWhole = 2 * w * (1 - w)
                hit = toBass * amps.x + toTreble * amps.z + toWhole * whole
            } else {
                hit = whole
            }
            // Its place in the ripple, as a part of the beat.
            let offset = width > 0.01
                ? Self.rippleSpan * Double(((across[ObjectIdentifier(card)] ?? leftmost) - leftmost) / width)
                : 0
            let isBlob = blobs.contains(id)
            let phase: Double? = beat.map { beat in
                let ahead = isBlob ? Self.blobLead * beatsPerSecond : 0
                let p = beat.phase - offset + ahead
                return p - p.rounded(.down)
            }
            let size = isOn ? Self.maxHeight * strength : 0
            // On the beat: the arc, up from the contact and down to the next.
            // Without one: the sway, a third as high.
            let arc = phase.map { Float(4 * $0 * (1 - $0)) } ?? 0
            let rising = size * (beatMix * hit * accent * arc + (1 - beatMix) * 0.35 * sway)
            // The contact's pulse: sharp at the beat, gone in a tenth of a
            // second — the swell and the blobs' pull.
            let pulse: Float = phase.map { Float(exp(-$0 / beatsPerSecond / 0.08)) } ?? 0
            var height = rising
            if isBlob {
                // Down on the beat, sprung: pulled toward the beat's depth,
                // overshooting home between beats.
                let target = -size * (beatMix * hit * accent * pulse + (1 - beatMix) * 0.35 * sway)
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
            // A slight swell on the contact, or with the sway.
            let swellBy = beatMix * hit * accent * pulse + (1 - beatMix) * 0.3 * sway
            let swell = isOn ? 1 + Self.maxSwell * strength * swellBy : 1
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

// MARK: - Onsets, on the audio thread

/// One analysed moment of sound: when (host-time seconds), how much grew in
/// each band since the moment before (kick, snare, hi-hat), and how loud.
nonisolated struct OnsetFrame: Sendable {
    var time: Double
    var flux: SIMD3<Float>
    var rms: Float
}

/// Spectral flux: windows of 1024 samples, every 512, through an FFT; each
/// band's log magnitudes compared with the window before, the growth summed.
/// Used only from the tap, which runs one block at a time.
nonisolated final class OnsetAnalyzer: @unchecked Sendable {
    static let size = 1024
    static let hop = 512
    let sampleRate: Float
    private let fft: vDSP.FFT<DSPSplitComplex>?
    private let window: [Float]
    private var windowed: [Float]
    private var real: [Float]
    private var imag: [Float]
    private var power: [Float]
    private var previous: [Float]
    /// Samples not yet analysed, and the time of the first.
    private var pending: [Float] = []
    private var pendingStart: Double = 0
    private let kick: Range<Int>, snare: Range<Int>, hat: Range<Int>

    init(sampleRate: Float) {
        self.sampleRate = sampleRate
        let half = Self.size / 2
        fft = vDSP.FFT(log2n: vDSP_Length(log2(Float(Self.size))), radix: .radix2, ofType: DSPSplitComplex.self)
        window = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: Self.size, isHalfWindow: false)
        windowed = [Float](repeating: 0, count: Self.size)
        real = [Float](repeating: 0, count: half)
        imag = [Float](repeating: 0, count: half)
        power = [Float](repeating: 0, count: half)
        previous = [Float](repeating: 0, count: half)
        func bin(_ hz: Float) -> Int { min(half, max(1, Int(hz / sampleRate * Float(Self.size)))) }
        kick = bin(40)..<bin(150)
        snare = bin(150)..<bin(4000)
        hat = bin(5000)..<bin(16000)
    }

    func process(_ samples: UnsafePointer<Float>, count: Int, time: Double) -> [OnsetFrame] {
        // A gap the samples held don't explain (a restart, a dropped
        // block): begin again from this block.
        let expected = pendingStart + Double(pending.count) / Double(sampleRate)
        if pending.isEmpty || abs(expected - time) > 0.05 {
            pending.removeAll(keepingCapacity: true)
            pendingStart = time
        }
        pending.append(contentsOf: UnsafeBufferPointer(start: samples, count: count))
        var frames: [OnsetFrame] = []
        while pending.count >= Self.size {
            // Timed at the window's middle, where the Hann window weighs most.
            let middle = pendingStart + Double(Self.size / 2) / Double(sampleRate)
            if let frame = analyse(time: middle) { frames.append(frame) }
            pending.removeFirst(Self.hop)
            pendingStart += Double(Self.hop) / Double(sampleRate)
        }
        return frames
    }

    private func analyse(time: Double) -> OnsetFrame? {
        guard let fft else { return nil }
        let half = Self.size / 2
        pending.withUnsafeBufferPointer { samples in
            vDSP.multiply(samples[0..<Self.size], window, result: &windowed)
        }
        let rms = vDSP.rootMeanSquare(pending[0..<Self.size])
        real.withUnsafeMutableBufferPointer { realBuffer in
            imag.withUnsafeMutableBufferPointer { imagBuffer in
                guard let r = realBuffer.baseAddress, let i = imagBuffer.baseAddress else { return }
                var split = DSPSplitComplex(realp: r, imagp: i)
                windowed.withUnsafeBufferPointer { input in
                    input.baseAddress?.withMemoryRebound(to: DSPComplex.self, capacity: half) {
                        vDSP_ctoz($0, 2, &split, 1, vDSP_Length(half))
                    }
                }
                fft.forward(input: split, output: &split)
                vDSP.squareMagnitudes(split, result: &power)
            }
        }
        // Log-compressed magnitudes: a quiet sound's growth counts as a
        // loud one's.
        let scale = 2 / Float(Self.size)
        var flux = SIMD3<Float>.zero
        for k in 1..<half {
            let magnitude = log1p(1000 * scale * power[k].squareRoot())
            let growth = max(0, magnitude - previous[k])
            previous[k] = magnitude
            if kick.contains(k) { flux.x += growth }
            else if snare.contains(k) { flux.y += growth }
            else if hat.contains(k) { flux.z += growth }
        }
        // Per bin, so a wide band does not outweigh a narrow one.
        flux /= SIMD3<Float>(Float(max(1, kick.count)), Float(max(1, snare.count)), Float(max(1, hat.count)))
        return OnsetFrame(time: time, flux: flux, rms: rms)
    }
}

// MARK: - The beat clock

/// Onsets picked from the frames; the beat's length from their
/// autocorrelation; a clock at that length nudged into step by each onset
/// near its tick.
struct BeatTracker {
    /// Onset frames a second.
    let rate: Double

    /// The combined onset strength of the last six seconds, for the tempo.
    private var odf: [Float] = []
    private var odfTimes: [Double] = []
    private var bandMean = SIMD3<Float>(repeating: 0.001)
    private var bandPeak = SIMD3<Float>(repeating: 2)
    /// The last three combined values, for picking a peak.
    private var last3: [(time: Double, value: Float, bands: SIMD3<Float>)] = []
    private var runMean: Float = 3
    private var lastOnset: Double = -10
    private var onsetTimes: [Double] = []
    /// Each band's strength (0…1) at each frame of the last second and a
    /// half, for how hard a beat was hit.
    private var strengths: [(time: Double, bands: SIMD3<Float>)] = []

    /// The beat's length in seconds, once found; a tick of the clock.
    private(set) var period: Double?
    private var anchor: Double?
    private var candidate: (period: Double, count: Int)?
    private var framesSinceTempo = 0
    private var rawConfidence: Float = 0
    /// The onsets' likeness to themselves a beat apart (0…1), and where it
    /// starts to count as a beat and is a sure one. Measured 5 Dec 2026 on
    /// made sound: steady drums 0.75–1 once settled (0.3 in their first
    /// seconds), irregular talk 0.05–0.2 — real music in a room will fall
    /// between, so these may want moving once heard on the headset.
    private(set) var likeness: Float = 0
    static let sureFrom: Float = 0.22
    static let sureAt: Float = 0.45
    /// Times running the comb has put the beat elsewhere.
    private var phaseVotes = 0
    /// 0…1: how steady a beat is heard now.
    private(set) var confidence: Float = 0

    /// Loudness, fast and slow, and its recent peak: `swell` is how far
    /// the fast stands over the slow.
    private var fastRMS: Float = 0
    private var slowRMS: Float = 0
    private var rmsPeak: Float = 0.002
    private(set) var swell: Float = 0

    /// No onset for this long: no beat is heard (a break, or talk).
    static let lostAfter: Double = 2.5
    /// And for this long: the clock is forgotten, the next music starts anew.
    static let forgetAfter: Double = 8

    init(rate: Double) {
        self.rate = rate
    }

    mutating func add(_ frame: OnsetFrame) {
        let perFrame = Float(1 / rate)
        // Each band against its own run of the last few seconds, so a loud
        // hi-hat does not drown the kick.
        bandMean += (frame.flux - bandMean) * min(1, perFrame / 3)
        let normal = frame.flux / (bandMean + SIMD3<Float>(repeating: 1e-5))
        bandPeak = simd_max(normal, simd_max(bandPeak * (1 - perFrame * 0.2), SIMD3<Float>(repeating: 2)))
        let bands = simd_clamp((normal - 1) / (bandPeak - 1), SIMD3<Float>.zero, SIMD3<Float>(repeating: 1))
        strengths.append((frame.time, bands))
        if let first = strengths.first, frame.time - first.time > 1.5 { strengths.removeFirst() }

        // Kick and snare carry the beat; the hi-hat a little.
        let combined = 1.5 * normal.x + normal.y + 0.5 * normal.z
        odf.append(combined)
        odfTimes.append(frame.time)
        let limit = Int(6 * rate)
        if odf.count > limit {
            odf.removeFirst(odf.count - limit)
            odfTimes.removeFirst(odfTimes.count - limit)
        }

        // A peak: the middle of three, over the moment's run.
        last3.append((frame.time, combined, bands))
        if last3.count > 3 { last3.removeFirst() }
        if last3.count == 3 {
            let middle = last3[1]
            let threshold = max(runMean * 1.5, 4.5)
            if middle.value > last3[0].value, middle.value >= last3[2].value, middle.value > threshold,
               middle.time - lastOnset > 0.1 {
                onset(at: middle.time, strength: min(1, (middle.value - threshold) / threshold + 0.3))
            }
        }
        runMean += (combined - runMean) * min(1, perFrame / 0.25)

        // Loudness for the sway.
        let raw = frame.rms > 0.0008 ? frame.rms : 0
        fastRMS += (raw - fastRMS) * min(1, perFrame * 2 * .pi * 3)
        slowRMS += (raw - slowRMS) * min(1, perFrame * 2 * .pi * 0.4)
        rmsPeak = max(fastRMS, rmsPeak * (1 - perFrame * 0.1), 0.002)
        swell = min(1, max(0, (fastRMS - 0.8 * slowRMS) / rmsPeak) * 2)

        framesSinceTempo += 1
        if framesSinceTempo >= Int(rate / 4), odf.count >= Int(4 * rate) {
            framesSinceTempo = 0
            findTempo()
        }
    }

    /// Kept up to date each frame: a beat lost when the onsets stop, the
    /// clock forgotten when they stay stopped.
    mutating func settle(now: Double) {
        let quiet = now - lastOnset
        let recent = onsetTimes.filter { now - $0 < 3 }.count
        confidence = quiet < Self.lostAfter && recent >= 4 && period != nil ? rawConfidence : 0
        if quiet > Self.forgetAfter, period != nil {
            period = nil
            anchor = nil
            candidate = nil
        }
    }

    /// Where the clock stands at `time`: which beat, and how far through it.
    func beat(at time: Double) -> (index: Int, phase: Double)? {
        guard let period, let anchor else { return nil }
        let beats = (time - anchor) / period
        let index = beats.rounded(.down)
        return (Int(index), beats - index)
    }

    func time(ofBeat index: Int) -> Double {
        guard let period, let anchor else { return 0 }
        return anchor + Double(index) * period
    }

    /// How hard each band hit between two times (its strongest frame).
    func strongest(from start: Double, to end: Double) -> SIMD3<Float> {
        var most = SIMD3<Float>.zero
        for entry in strengths where entry.time >= start && entry.time <= end {
            most = simd_max(most, entry.bands)
        }
        return most
    }

    private mutating func onset(at time: Double, strength: Float) {
        lastOnset = time
        onsetTimes.append(time)
        onsetTimes.removeAll { time - $0 > 4 }
        guard let period else { return }
        guard let anchor else {
            anchor = time
            return
        }
        // Nudged toward an onset near a tick — a quarter of the way for a
        // full hit; one between ticks moves nothing.
        let k = ((time - anchor) / period).rounded()
        let tick = anchor + k * period
        let error = time - tick
        if abs(error) < 0.2 * period {
            self.anchor = tick + Double(0.25 * strength) * error
        } else {
            self.anchor = tick
        }
    }

    /// The beat's length: the lag at which the onsets most resemble
    /// themselves (and, half as much, at twice it), weighed toward 120 BPM
    /// an octave either side; changed only when the new length holds for
    /// a second.
    private mutating func findTempo() {
        let n = odf.count
        let mean = odf.reduce(0, +) / Float(n)
        let x = odf.map { $0 - mean }
        let shortest = max(2, Int(rate * 60 / 180))
        let longest = min(Int(rate * 60 / 60), n / 3)
        guard longest > shortest + 2 else { return }
        func acf(_ lag: Int) -> Float {
            guard lag < n else { return 0 }
            return vDSP.dot(x[0..<(n - lag)], x[lag..<n]) / Float(n - lag)
        }
        let zero = acf(0)
        guard zero > 0 else { return }
        var scores: [Float] = []
        for lag in shortest...longest {
            let bpm = rate * 60 / Double(lag)
            let octaves = log2(bpm / 120)
            let weight = Float(exp(-0.5 * octaves * octaves))
            scores.append(weight * (acf(lag) + 0.5 * acf(2 * lag)))
        }
        guard let best = scores.indices.max(by: { scores[$0] < scores[$1] }) else { return }
        // Between the frames, by the parabola through the best and its two
        // neighbours.
        var lag = Double(best + shortest)
        if best > 0, best < scores.count - 1 {
            let a = scores[best - 1], b = scores[best], c = scores[best + 1]
            let denominator = a - 2 * b + c
            if abs(denominator) > 1e-9 { lag += Double(0.5 * (a - c) / denominator) }
        }
        let found = lag / rate
        // How sure: how much the onsets resemble themselves a beat apart.
        likeness = acf(best + shortest) / zero
        rawConfidence = min(1, max(0, (likeness - Self.sureFrom) / (Self.sureAt - Self.sureFrom)))
        defer { findPhase() }

        guard let current = period else {
            period = found
            return
        }
        if abs(found / current - 1) < 0.06 {
            period = current * 0.85 + found * 0.15
            candidate = nil
        } else if let held = candidate, abs(found / held.period - 1) < 0.06 {
            if held.count >= 3 {
                // Kept at the beat's tick, so the clock does not leap.
                if let anchor, let tick = beat(at: odfTimes.last ?? anchor) {
                    self.anchor = time(ofBeat: tick.index)
                }
                period = found
                candidate = nil
            } else {
                candidate = (found, held.count + 1)
            }
        } else {
            candidate = (found, 1)
        }
    }

    /// Where the beats fall: of every way a comb at the beat's length can
    /// lie over the last six seconds, the one whose teeth land on the most
    /// onset strength — the kick and snare's beats, not the hi-hat between
    /// them, which the first onset heard often is. The clock is moved to it
    /// only when it is out by more than a little, twice running; smaller
    /// slips are the onsets' nudges' work.
    private mutating func findPhase() {
        guard let period else { return }
        let n = odf.count
        let frames = period * rate
        guard frames >= 2, Double(n) > frames * 2 else { return }
        var bestOffset = 0
        var bestSum: Float = -1
        for offset in 0..<Int(frames) {
            var sum: Float = 0
            var at = Double(n - 1 - offset)
            while at >= 0 {
                let index = Int(at.rounded())
                if index >= 0 && index < n { sum += odf[index] }
                at -= frames
            }
            if sum > bestSum {
                bestSum = sum
                bestOffset = offset
            }
        }
        let bestTime = odfTimes[n - 1 - bestOffset]
        guard let anchor else {
            self.anchor = bestTime
            return
        }
        var out = ((bestTime - anchor) / period).truncatingRemainder(dividingBy: 1)
        if out >= 0.5 { out -= 1 }
        if out < -0.5 { out += 1 }
        if abs(out) > 0.15 {
            phaseVotes += 1
            if phaseVotes >= 2 || confidence == 0 {
                self.anchor = bestTime
                phaseVotes = 0
            }
        } else {
            phaseVotes = 0
        }
    }
}
