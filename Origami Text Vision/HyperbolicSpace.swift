#if os(visionOS)
// HyperbolicSpace.swift — Floating's room as hyperbolic space (30 Nov 2026, Frode).
//
// After Lamping, Rao and Pirolli's Hyperbolic Browser and Munzner's H3: the
// series is laid out as a tree in hyperbolic 3-space — the series at the
// root, its volumes, their articles, then the concepts each article names
// (each concept under one of the articles naming it, the rest reached by
// its threads) — and shown in the Poincaré ball, a ball before the reader
// holding the whole infinite space: what is near its centre large and
// spread out, everything else drawn in toward its edge, never cut off.
// Bringing a thing to the centre is a hyperbolic translation (a Möbius
// map of the ball), so its neighbours open out round it while the rest
// slide back toward the edge.
//
// Pure functions over ids and points in the unit ball; the room maps the
// ball onto a sphere of `HyperbolicSpace.ballRadius` metres.

import simd

enum HyperbolicSpace {
    /// The ball: room size on first entering (30 Nov 2026, Frode), 3 m
    /// across with the reader inside it — its centre, where the focus
    /// stands, a little ahead of the reader, and a touch below the eyes.
    static let ballRadius: Float = 1.5
    static let ballDistance: Float = 0.9
    static let ballDrop: Float = 0.1
    /// The smallest a thing is drawn, near the ball's edge.
    static let smallest: Float = 0.25

    // MARK: Möbius maths in the unit ball

    /// Möbius addition a ⊕ b: the hyperbolic translation taking the
    /// centre to a, applied to b.
    static func add(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> SIMD3<Double> {
        let ab = simd_dot(a, b)
        let aa = simd_length_squared(a)
        let bb = simd_length_squared(b)
        let numerator = (1 + 2 * ab + bb) * a + (1 - aa) * b
        let denominator = 1 + 2 * ab + aa * bb
        return clamp(numerator / max(denominator, 1e-12))
    }

    /// The point `distance` (hyperbolic) from the centre along `direction`.
    static func point(_ direction: SIMD3<Double>, distance: Double) -> SIMD3<Double> {
        simd_normalize(direction) * tanh(distance / 2)
    }

    /// Kept strictly inside the ball, where the arithmetic stays sound.
    static func clamp(_ p: SIMD3<Double>) -> SIMD3<Double> {
        let r = simd_length(p)
        return r < 0.9995 ? p : p / r * 0.9995
    }

    /// A point of the ball as the reader sees it with `centre` brought to
    /// the middle: (−centre) ⊕ p.
    static func seen(_ p: SIMD3<Double>, centre: SIMD3<Double>) -> SIMD3<Double> {
        add(-centre, p)
    }

    /// How large a thing at a point of the ball is drawn: the ball's own
    /// scale there, 1 at the centre and shrinking to the edge.
    static func scale(at p: SIMD3<Double>) -> Float {
        max(smallest, Float(1 - simd_length_squared(p)))
    }

    // MARK: The tree

    /// One node of the tree: its id (nil for a hub that is not drawn — the
    /// series, a volume) and its children.
    final class Node {
        let id: String?
        var children: [Node] = []
        init(_ id: String?) { self.id = id }
        /// Leaves beneath, itself counted when it has none.
        var weight: Int { children.isEmpty ? 1 : children.reduce(0) { $0 + $1.weight } }
    }

    /// The series' tree: volumes (in order), their articles, and under each
    /// article the concepts placed with it.
    static func tree(volumes: [(volume: String, articles: [String])],
                     conceptsUnder: [String: [String]]) -> Node {
        let root = Node(nil)
        for volume in volumes {
            let hub = Node(nil)
            for article in volume.articles {
                let node = Node(article)
                node.children = (conceptsUnder[article] ?? []).map { Node($0) }
                hub.children.append(node)
            }
            if !hub.children.isEmpty { root.children.append(hub) }
        }
        // A single volume needs no hub of its own.
        if root.children.count == 1, let only = root.children.first { return only }
        return root
    }

    /// Each concept under one of the articles naming it: the one carrying
    /// the fewest concepts so far, so no article is crowded.
    static func conceptsUnder(_ conceptArticles: [String: Set<String>], order: [String]) -> [String: [String]] {
        var under: [String: [String]] = [:]
        for concept in order {
            guard let articles = conceptArticles[concept], !articles.isEmpty else { continue }
            let home = articles.sorted().min { (under[$0]?.count ?? 0) < (under[$1]?.count ?? 0) }
            if let home { under[home, default: []].append(concept) }
        }
        return under
    }

    /// The tree laid out in the ball, the root at its centre: each node's
    /// children on a cap of directions pointing away from its parent, a
    /// hyperbolic step out — the whole sphere round the root. Each node's
    /// place is reached by composing translations, so every cap turns the
    /// way its parent faced.
    static func layout(_ root: Node) -> [String: SIMD3<Double>] {
        var out: [String: SIMD3<Double>] = [:]
        /// `chain`: the translations from the centre out to this node, the
        /// root's first; `outward`: the direction away from its parent in
        /// its own frame.
        func place(_ node: Node, chain: [SIMD3<Double>], outward: SIMD3<Double>?, depth: Int) {
            if let id = node.id {
                var p = SIMD3<Double>.zero
                for step in chain.reversed() { p = add(step, p) }
                out[id] = p
            }
            guard !node.children.isEmpty else { return }
            let count = node.children.count
            // Further out for a node with many beneath, so they have room.
            let step = 0.75 + 0.1 * log(Double(max(node.weight, 1)))
            let directions: [SIMD3<Double>]
            if let outward {
                // A cap about the outward direction, wider for more children.
                let half = min(Double.pi * 0.42, 0.35 + 0.12 * Double(count).squareRoot())
                directions = cap(count: count, around: outward, halfAngle: half)
            } else {
                directions = sphere(count: count)
            }
            // The heaviest children take the middle of the cap.
            let ordered = node.children.enumerated()
                .sorted { $0.element.weight > $1.element.weight }.map(\.offset)
            for (slot, index) in ordered.enumerated() {
                let direction = directions[slot]
                let q = point(direction, distance: step)
                place(node.children[index], chain: chain + [q], outward: direction, depth: depth + 1)
            }
        }
        place(root, chain: [], outward: nil, depth: 0)
        return out
    }

    /// Evenly spread directions over the whole sphere (a Fibonacci spiral),
    /// the first straight ahead (−z, toward the reader's front).
    static func sphere(count: Int) -> [SIMD3<Double>] {
        guard count > 1 else { return [SIMD3(0, 0, -1)] }
        let golden = Double.pi * (3 - 5.0.squareRoot())
        return (0..<count).map { i in
            let z = 1 - 2 * (Double(i) + 0.5) / Double(count)
            let r = (1 - z * z).squareRoot()
            let a = golden * Double(i)
            // The spiral's pole turned to face front.
            return SIMD3(r * cos(a), r * sin(a), -z)
        }
    }

    /// Directions spread over a cap about `axis`, the first on the axis.
    static func cap(count: Int, around axis: SIMD3<Double>, halfAngle: Double) -> [SIMD3<Double>] {
        let w = simd_normalize(axis)
        let helper = abs(w.y) < 0.9 ? SIMD3<Double>(0, 1, 0) : SIMD3<Double>(1, 0, 0)
        let u = simd_normalize(simd_cross(w, helper))
        let v = simd_cross(w, u)
        guard count > 1 else { return [w] }
        let golden = Double.pi * (3 - 5.0.squareRoot())
        let low = cos(halfAngle)
        return (0..<count).map { i in
            // Even in area over the cap: cos θ evenly from 1 down to cos(half).
            let c = 1 - (1 - low) * Double(i) / Double(count - 1)
            let s = (1 - c * c).squareRoot()
            let a = golden * Double(i)
            return simd_normalize(w * c + (u * cos(a) + v * sin(a)) * s)
        }
    }
}

#endif
