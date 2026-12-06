//
//  CubeMap.swift
//  Origami Text Vision
//
//  Map (6 Dec 2026, Frode: "If the area in the document is not globally
//  related, but small territory, less than the size of a country … can we
//  draw maps in rectangles on the fly?" — then "build please, then later
//  3D"). A data cube's Shape that sets its rows on a flat rectangle of Apple
//  Maps, fitted to just their area: a mark per row in its colour and at its
//  size, the map Standard, Satellite or Hybrid, standing in the cube's frame
//  or lying flat at its foot like a paper map. The rows are taken as the
//  Globe takes them (latitude and longitude, or a column of place names);
//  a pinched mark is a pinched point — its name, and on a reading's Places
//  map, the reading turned to each mention in turn. A reading's bar has Globe
//  and Map side by side (6 Dec 2026); either turns one standing to the other.
//  Apple Maps is fetched as the map opens — nothing at launch.
//

#if os(visionOS)
import SwiftUI
import MapKit

/// Apple Maps' looks a cube's map can wear.
enum CubeMapStyle: String, Codable, CaseIterable {
    case standard, imagery, hybrid

    var mapStyle: MapStyle {
        switch self {
        case .standard: .standard(elevation: .flat, pointsOfInterest: .excludingAll)
        case .imagery: .imagery
        case .hybrid: .hybrid(pointsOfInterest: .excludingAll)
        }
    }
}

/// The map in its rectangle: the cube's marks on Apple Maps, fitted to them.
struct CubeMapPanel: View {
    let id: String
    /// At most this many marks — the largest first; Apple Maps slows past it.
    static let markLimit = 600

    var body: some View {
        let cubes = DataCubes.shared
        // Watched, so the marks follow every drawing of the cube.
        let _ = cubes.mapRevision[id]
        let cube = cubes.cubes[id]
        let export = cubes.globeExports[id] ?? GlobeExport()
        let side = CGFloat(cube?.side ?? 0.6) * CGFloat(DataCubes.pointsPerMetre)
        let marks = Self.marks(export)
        let note = cubes.mapNotes[id]
        VStack(spacing: 0) {
            Map(initialPosition: .region(Self.region(export)), interactionModes: [.pan, .zoom]) {
                ForEach(marks, id: \.self) { index in
                    Annotation("", coordinate: CLLocationCoordinate2D(latitude: export.lat[index],
                                                                      longitude: export.lon[index]),
                               anchor: .center) {
                        mark(export, index, noted: note?.index == index ? note?.text : nil)
                    }
                }
            }
            .mapStyle((cube?.mapStyle ?? .standard).mapStyle)
            .mapControlVisibility(.hidden)
            // A new set of rows fits the map again.
            .id(cubes.mapRevision[id] ?? 0)
            if export.lat.count > marks.count {
                Text("The \(marks.count.formatted()) largest of \(export.lat.count.formatted()) rows")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .padding(6)
            }
        }
        .frame(width: side, height: side * 0.75)
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .overlay {
            if export.lat.isEmpty {
                Text(cube?.formSummary.isEmpty == false ? cube?.formSummary ?? "" : "No rows to place")
                    .font(.title3)
                    .padding(20)
                    .glassBackgroundEffect()
            }
        }
    }

    /// One mark: a dot in the point's colour, its size by Size — and the
    /// place's name over it once pinched.
    @ViewBuilder private func mark(_ export: GlobeExport, _ index: Int, noted: String?) -> some View {
        let colour = export.rgb.count >= index * 3 + 3
            ? Color(red: export.rgb[index * 3], green: export.rgb[index * 3 + 1], blue: export.rgb[index * 3 + 2])
            : Color(red: 0.45, green: 0.8, blue: 1)
        let scale = export.scale.indices.contains(index) ? export.scale[index] : 1
        let size = CGFloat(14 * scale)
        VStack(spacing: 4) {
            if let noted {
                Text(noted)
                    .font(.system(size: 14, weight: .semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(.black.opacity(0.7), in: Capsule())
                    .foregroundStyle(.white)
                    .fixedSize()
            }
            Circle()
                .fill(colour)
                .overlay(Circle().stroke(.white.opacity(0.85), lineWidth: 1.5))
                // Chosen from the reading or pinched: ringed in yellow.
                .overlay {
                    if noted != nil {
                        Circle().stroke(Color.yellow, lineWidth: 3).padding(-6)
                    }
                }
                .frame(width: size, height: size)
                .frame(width: max(size, 24), height: max(size, 24))
                .contentShape(Circle())
                .hoverEffect(.highlight)
                .onTapGesture { DataCubes.shared.markPinched(id, index) }
        }
    }

    /// Which rows get a mark: all, or the largest `markLimit`.
    static func marks(_ export: GlobeExport) -> [Int] {
        let all = Array(export.lat.indices)
        guard all.count > markLimit else { return all }
        return Array(all.sorted { (export.scale[$0]) > (export.scale[$1]) }.prefix(markLimit))
    }

    /// The marks' area with a margin, never smaller than a town.
    static func region(_ export: GlobeExport) -> MKCoordinateRegion {
        guard !export.lat.isEmpty,
              let south = export.lat.min(), let north = export.lat.max(),
              let west = export.lon.min(), let east = export.lon.max() else {
            return MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: 20, longitude: 0),
                                      span: MKCoordinateSpan(latitudeDelta: 120, longitudeDelta: 160))
        }
        let centre = CLLocationCoordinate2D(latitude: (south + north) / 2, longitude: (west + east) / 2)
        let span = MKCoordinateSpan(latitudeDelta: min(170, max(0.05, (north - south) * 1.4)),
                                    longitudeDelta: min(350, max(0.05, (east - west) * 1.4)))
        return MKCoordinateRegion(center: centre, span: span)
    }
}
#endif
