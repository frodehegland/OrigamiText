//
//  CubeLines.swift
//  Origami Text Vision
//
//  Two of the cube's view options (7 Dec 2026, Frode):
//  Soft Edge — "soft edges around nodes, to show not fully known values":
//  a column of uncertainty (an error, a ± range, a confidence) worn by each
//  point as a halo in its own colour, two faint shells, wider and fainter
//  the larger the value; a value of nought, or none, no halo.
//  Lines — "lines joining nodes that belong together (e.g. each country
//  through the years), drawn in 3D, or flattened onto a chosen two-axis
//  plane": the rows sharing a Lines value joined in order, in space or
//  laid flat on the frame's back wall (X–Y), floor (X–Z) or side (Y–Z).
//

#if os(visionOS)
import RealityKit
import UIKit

/// Where a cube's lines are drawn.
enum CubeLinePlane: String, CaseIterable, Codable, Identifiable {
    case space, xy, xz, yz

    var id: String { rawValue }

    /// The two axes it keeps, or all three.
    var axes: [Int] {
        switch self {
        case .space: [0, 1, 2]
        case .xy: [0, 1]
        case .xz: [0, 2]
        case .yz: [1, 2]
        }
    }

    /// The axis a series follows when no date stands on one of its axes.
    var firstAxis: Int { axes[0] }

    /// A point laid on the plane: the axis it drops, at the frame's far
    /// side — the back wall, the floor, the left wall.
    func flatten(_ place: SIMD3<Float>, half: Float) -> SIMD3<Float> {
        var flat = place
        switch self {
        case .space: break
        case .xy: flat.z = -half
        case .xz: flat.y = -half
        case .yz: flat.x = -half
        }
        return flat
    }
}

extension DataCubes {
    /// One point's halo: where, how far it reaches, how uncertain (0–1),
    /// and its colour group.
    struct Halo {
        var place: SIMD3<Float>
        var radius: Float
        var t: Float
        var colour: Int
    }

    /// One row on a line: its series, its place along it, and where it is.
    struct LineStop {
        var series: String
        var order: Double
        var row: Int
        var place: SIMD3<Float>
        var colour: Int
    }

    /// Halos in five steps of uncertainty, one pair of meshes per colour and
    /// step: an inner shell a little stronger, an outer one fainter — the
    /// edge read as soft. The more uncertain, the wider and the fainter.
    static func haloEntities(_ halos: [Halo], swatches: [UIColor], plain: UIColor) -> [ModelEntity] {
        let sphere = pointShapes[4]
        let corners = sphere.corners.map { $0 / 0.9 }
        var groups: [Int: [Halo]] = [:]
        for halo in halos {
            let step = min(4, Int(halo.t * 5))
            groups[halo.colour * 8 + step, default: []].append(halo)
        }
        var entities: [ModelEntity] = []
        for (key, members) in groups {
            let colour = key / 8, step = key % 8
            let swatch = swatches.indices.contains(colour) ? swatches[colour] : plain
            let outer = 0.20 - 0.025 * Float(step)
            for (reach, opacity) in [(Float(1), outer), (Float(0.6), outer * 1.7)] {
                var positions: [SIMD3<Float>] = []
                var indices: [UInt32] = []
                positions.reserveCapacity(members.count * corners.count)
                indices.reserveCapacity(members.count * sphere.faces.count)
                for halo in members {
                    let base = UInt32(positions.count)
                    positions += corners.map { halo.place + $0 * (halo.radius * reach) }
                    indices += sphere.faces.map { base + $0 }
                }
                var descriptor = MeshDescriptor(name: "dataCubeHalo\(key)-\(reach)")
                descriptor.positions = MeshBuffers.Positions(positions)
                descriptor.primitives = .triangles(indices)
                guard let mesh = try? MeshResource.generate(from: [descriptor]) else { continue }
                var material = UnlitMaterial(color: swatch)
                material.blending = .transparent(opacity: .init(floatLiteral: opacity))
                material.faceCulling = .none
                // Halos never hide what is behind or within them.
                material.writesDepth = false
                entities.append(ModelEntity(mesh: mesh, materials: [material]))
            }
        }
        return entities
    }

    /// Each series' rows joined in order, one mesh per colour: every step a
    /// thin cross of two ribbons, so it reads from any side. Returns how
    /// many lines there are (series of two rows or more).
    static func lineEntities(_ stops: [LineStop], width: Float, swatches: [UIColor],
                             plain: UIColor) -> (entities: [ModelEntity], count: Int) {
        var series: [String: [LineStop]] = [:]
        for stop in stops where !stop.series.trimmingCharacters(in: .whitespaces).isEmpty {
            series[stop.series, default: []].append(stop)
        }
        var positions: [Int: [SIMD3<Float>]] = [:]
        var indices: [Int: [UInt32]] = [:]
        var count = 0
        let w = width / 2
        for (_, members) in series where members.count > 1 {
            let ordered = members.sorted { $0.order != $1.order ? $0.order < $1.order : $0.row < $1.row }
            // A series wears its first row's colour.
            let colour = ordered[0].colour
            var drew = false
            for (a, b) in zip(ordered, ordered.dropFirst()) {
                let d = b.place - a.place
                let length = simd_length(d)
                guard length > 1e-5 else { continue }
                let along = d / length
                var across = simd_cross(along, [0, 1, 0])
                if simd_length(across) < 1e-3 { across = simd_cross(along, [1, 0, 0]) }
                across = simd_normalize(across)
                let other = simd_normalize(simd_cross(along, across))
                for side in [across, other] {
                    let base = UInt32(positions[colour]?.count ?? 0)
                    positions[colour, default: []] += [a.place - side * w, a.place + side * w,
                                                       b.place - side * w, b.place + side * w]
                    indices[colour, default: []] += [base, base + 1, base + 3, base, base + 3, base + 2]
                }
                drew = true
            }
            if drew { count += 1 }
        }
        var entities: [ModelEntity] = []
        for (colour, points) in positions {
            var descriptor = MeshDescriptor(name: "dataCubeLines\(colour)")
            descriptor.positions = MeshBuffers.Positions(points)
            descriptor.primitives = .triangles(indices[colour] ?? [])
            guard let mesh = try? MeshResource.generate(from: [descriptor]) else { continue }
            var material = UnlitMaterial(color: swatches.indices.contains(colour) ? swatches[colour] : plain)
            material.blending = .transparent(opacity: .init(floatLiteral: 0.75))
            material.faceCulling = .none
            entities.append(ModelEntity(mesh: mesh, materials: [material]))
        }
        return (entities, count)
    }
}
#endif
