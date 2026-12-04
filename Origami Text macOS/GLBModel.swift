//
//  GLBModel.swift
//  Origami Text (macOS)
//
//  Designed by Frode Hegland.
//  Copyright © 2026 Frode Alexander Hegland. All rights reserved.
//
//  glTF binary (.glb) made something Apple's frameworks can show (2 Dec
//  2026, Frode, with a scanned Ted Nelson). Neither ModelIO, SceneKit,
//  RealityKit nor Quick Look reads glTF — measured on macOS 27 — so a .glb
//  in the page drew as nothing, and in a headset could not be lifted out.
//
//  The writer's .glb stays in the document byte for byte (the app is a
//  carrier, not a converter). Only for showing it is a USDZ made beside
//  it: the meshes with their world transforms baked in, one material per
//  glTF material (base colour, its texture, metallic, roughness, alpha),
//  written as a text USD layer with the textures as they came, packed as
//  USDZ wants — stored, every file's data on a 64-byte boundary.
//
//  The same file is in Core for Author Mobile (Core/…/GLBModel.swift):
//  kept identical by hand, as neither package can see the other.
//  The Mac's copy (4 Dec 2026: every 3D model live in the reading, a .glb
//  as the USDZ made from it). Brought to Origami Text Vision on 3 Dec 2026 (Frode: a 3D object added
//  on the Mac should be viewable on visionOS and dragged into space) —
//  Author's EPUBs carry the .glb itself. Only `nonisolated` is added here,
//  so the conversion runs off the main actor.
//

#if os(macOS)
import Foundation
import simd

nonisolated public enum GLBModel {

    /// glTF binary's magic: "glTF".
    public static func isGLB(_ data: Data) -> Bool {
        data.count >= 20 && data.prefix(4) == Data("glTF".utf8)
    }

    /// The model's extent in its own units (glTF's are metres, though a
    /// scan is often in millimetres), after its nodes' transforms.
    public static func extent(of glb: Data) -> SIMD3<Float>? {
        guard let scene = Scene(glb) else { return nil }
        let bounds = scene.bounds()
        return bounds.map { $0.max - $0.min }
    }

    /// A USDZ of the model, for display only. `extentInMetres` is what the
    /// writer said it measures, if they did: its largest side sets the
    /// scale. Without it, a model more than 10 m across is read as being in
    /// millimetres — a figure in a document is not a building — and stood
    /// on the floor, centred, as a USDZ is lifted into a room.
    public static func usdz(from glb: Data, extentInMetres: [Double]? = nil) -> Data? {
        guard let scene = Scene(glb), let bounds = scene.bounds() else { return nil }
        let size = bounds.max - bounds.min
        let largest = max(size.x, size.y, size.z)
        guard largest > 0 else { return nil }

        var scale = metresPerUnit(forLargestSide: largest)
        if let wanted = extentInMetres?.max(), wanted > 0 {
            scale = Float(wanted) / largest
        }
        let centre = SIMD3<Float>((bounds.min.x + bounds.max.x) / 2, bounds.min.y, (bounds.min.z + bounds.max.z) / 2)

        let (layer, textures) = scene.usda(offset: -centre, scale: scale)
        var entries: [(String, Data)] = [("model.usda", layer)]
        entries.append(contentsOf: textures)
        return StoredZip.archive(entries, alignment: 64)
    }

    /// glTF's unit is the metre, but a scan more than 10 m across is in
    /// millimetres (Ted Nelson came at 1,185 units tall); past 10 km of
    /// millimetres, whatever it is is made a metre.
    public static func metresPerUnit(forLargestSide largest: Float) -> Float {
        guard largest > 10 else { return 1 }
        return largest * 0.001 <= 10 ? 0.001 : 1 / largest
    }

    /// The USDZ for this .glb, made once and kept in the caches folder by
    /// the bytes' own fingerprint — a 27 MB scan takes a few seconds, and is
    /// shown again and again.
    public static func cachedUSDZ(for glb: Data, extentInMetres: [Double]? = nil) -> URL? {
        let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("AuthorGLBModels", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let extent = extentInMetres.map { $0.map { String(format: "%.4f", $0) }.joined(separator: "x") } ?? "auto"
        let name = "\(StoredZip.crc32(glb))-\(glb.count)-\(extent).usdz"
        let url = folder.appendingPathComponent(name)
        if FileManager.default.fileExists(atPath: url.path) { return url }
        guard let data = usdz(from: glb, extentInMetres: extentInMetres),
              (try? data.write(to: url, options: .atomic)) != nil else { return nil }
        return url
    }

    // MARK: - Reading glTF

    nonisolated private struct Accessor {
        let data: Data
        let offset: Int
        let stride: Int
        let count: Int
        let components: Int
        let componentType: Int
        let normalized: Bool
    }

    nonisolated private struct Primitive {
        var points: [SIMD3<Float>]
        var normals: [SIMD3<Float>]?
        var uvs: [SIMD2<Float>]?
        var indices: [UInt32]
        var material: Int
    }

    nonisolated private struct Scene {
        let json: [String: Any]
        let bin: Data
        var primitives: [Primitive] = []

        init?(_ data: Data) {
            guard GLBModel.isGLB(data) else { return nil }
            var json: [String: Any]?
            var bin = Data()
            var cursor = 12
            let total = min(data.count, Int(Self.u32(data, 8)))
            while cursor + 8 <= total {
                let length = Int(Self.u32(data, cursor))
                let type = Self.u32(data, cursor + 4)
                let start = cursor + 8
                guard start + length <= total else { break }
                let chunk = data.subdata(in: (data.startIndex + start)..<(data.startIndex + start + length))
                if type == 0x4E4F_534A {
                    json = (try? JSONSerialization.jsonObject(with: chunk)) as? [String: Any]
                } else if type == 0x004E_4942 {
                    bin = chunk
                }
                cursor = start + length
            }
            guard let json else { return nil }
            self.json = json
            self.bin = bin
            collect()
            guard !primitives.isEmpty else { return nil }
        }

        private static func u32(_ data: Data, _ offset: Int) -> UInt32 {
            data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self) }.littleEndian
        }

        private func array(_ key: String) -> [[String: Any]] { json[key] as? [[String: Any]] ?? [] }

        // Nodes from the scene's roots down, each mesh in world space.
        private mutating func collect() {
            let nodes = array("nodes")
            let scenes = array("scenes")
            let sceneIndex = json["scene"] as? Int ?? 0
            var roots = (scenes.indices.contains(sceneIndex) ? scenes[sceneIndex]["nodes"] as? [Int] : nil) ?? []
            if roots.isEmpty {
                // No scene: every node no other node has as a child.
                let children = Set(nodes.flatMap { $0["children"] as? [Int] ?? [] })
                roots = nodes.indices.filter { !children.contains($0) }
            }
            var visited = Set<Int>()
            func visit(_ index: Int, _ parent: simd_float4x4) {
                guard nodes.indices.contains(index), visited.insert(index).inserted else { return }
                let node = nodes[index]
                let world = parent * Self.transform(of: node)
                if let mesh = node["mesh"] as? Int { add(mesh: mesh, world) }
                for child in node["children"] as? [Int] ?? [] { visit(child, world) }
            }
            for root in roots { visit(root, matrix_identity_float4x4) }
        }

        private static func transform(of node: [String: Any]) -> simd_float4x4 {
            if let m = (node["matrix"] as? [NSNumber])?.map(\.floatValue), m.count == 16 {
                return simd_float4x4(columns: (SIMD4(m[0], m[1], m[2], m[3]), SIMD4(m[4], m[5], m[6], m[7]),
                                               SIMD4(m[8], m[9], m[10], m[11]), SIMD4(m[12], m[13], m[14], m[15])))
            }
            let t = (node["translation"] as? [NSNumber])?.map(\.floatValue) ?? [0, 0, 0]
            let r = (node["rotation"] as? [NSNumber])?.map(\.floatValue) ?? [0, 0, 0, 1]
            let s = (node["scale"] as? [NSNumber])?.map(\.floatValue) ?? [1, 1, 1]
            guard t.count == 3, r.count == 4, s.count == 3 else { return matrix_identity_float4x4 }
            var translation = matrix_identity_float4x4
            translation.columns.3 = SIMD4(t[0], t[1], t[2], 1)
            let rotation = simd_float4x4(simd_quatf(ix: r[0], iy: r[1], iz: r[2], r: r[3]))
            let scale = simd_float4x4(diagonal: SIMD4(s[0], s[1], s[2], 1))
            return translation * rotation * scale
        }

        private mutating func add(mesh index: Int, _ world: simd_float4x4) {
            let meshes = array("meshes")
            guard meshes.indices.contains(index) else { return }
            let normalMatrix = simd_float3x3(
                SIMD3(world.columns.0.x, world.columns.0.y, world.columns.0.z),
                SIMD3(world.columns.1.x, world.columns.1.y, world.columns.1.z),
                SIMD3(world.columns.2.x, world.columns.2.y, world.columns.2.z)).inverse.transpose
            for primitive in meshes[index]["primitives"] as? [[String: Any]] ?? [] {
                // Triangles only (mode 4, the default): points and lines
                // have no surface to show.
                guard (primitive["mode"] as? Int ?? 4) == 4,
                      let attributes = primitive["attributes"] as? [String: Int],
                      let positionIndex = attributes["POSITION"],
                      let positions = floats(positionIndex, 3) else { continue }
                let points = positions.map { p -> SIMD3<Float> in
                    let w = world * SIMD4(p.x, p.y, p.z, 1)
                    return SIMD3(w.x, w.y, w.z)
                }
                let normals = attributes["NORMAL"].flatMap { floats($0, 3) }.map { list in
                    list.map { simd_normalize(normalMatrix * $0) }
                }
                let uvs = attributes["TEXCOORD_0"].flatMap { floats2($0) }
                let indices = (primitive["indices"] as? Int).flatMap { self.indices($0) }
                    ?? (0..<UInt32(points.count)).map { $0 }
                // A transform that mirrors turns the triangles inside out.
                let mirrored = simd_determinant(world) < 0
                let wound = mirrored ? stride(from: 0, to: indices.count - indices.count % 3, by: 3).flatMap {
                    [indices[$0], indices[$0 + 2], indices[$0 + 1]]
                } : indices
                primitives.append(Primitive(points: points,
                                            normals: normals?.count == points.count ? normals : nil,
                                            uvs: uvs?.count == points.count ? uvs : nil,
                                            indices: wound.filter { Int($0) < points.count }.count == wound.count ? wound : [],
                                            material: primitive["material"] as? Int ?? -1))
            }
        }

        func bounds() -> (min: SIMD3<Float>, max: SIMD3<Float>)? {
            var low = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
            var high = SIMD3<Float>(repeating: -.greatestFiniteMagnitude)
            for primitive in primitives {
                for p in primitive.points {
                    low = simd_min(low, p)
                    high = simd_max(high, p)
                }
            }
            return low.x <= high.x ? (low, high) : nil
        }

        private func accessor(_ index: Int) -> Accessor? {
            let accessors = array("accessors")
            let views = array("bufferViews")
            guard accessors.indices.contains(index) else { return nil }
            let accessor = accessors[index]
            guard let viewIndex = accessor["bufferView"] as? Int, views.indices.contains(viewIndex),
                  let count = accessor["count"] as? Int,
                  let componentType = accessor["componentType"] as? Int,
                  let type = accessor["type"] as? String else { return nil }
            let view = views[viewIndex]
            let components = ["SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4][type] ?? 0
            let size = [5120: 1, 5121: 1, 5122: 2, 5123: 2, 5125: 4, 5126: 4][componentType] ?? 0
            guard components > 0, size > 0 else { return nil }
            let offset = (view["byteOffset"] as? Int ?? 0) + (accessor["byteOffset"] as? Int ?? 0)
            let stride = view["byteStride"] as? Int ?? components * size
            guard count > 0, offset + (count - 1) * stride + components * size <= bin.count else { return nil }
            return Accessor(data: bin, offset: offset, stride: stride, count: count, components: components,
                            componentType: componentType, normalized: accessor["normalized"] as? Bool ?? false)
        }

        /// Component `c` of element `i`, as a float (normalised integers
        /// scaled to 0…1 or −1…1).
        private static func value(_ a: Accessor, _ raw: UnsafeRawBufferPointer, _ i: Int, _ c: Int) -> Float {
            let at = a.offset + i * a.stride
            switch a.componentType {
            case 5126: return raw.loadUnaligned(fromByteOffset: at + c * 4, as: Float.self)
            case 5121: let v = Float(raw.loadUnaligned(fromByteOffset: at + c, as: UInt8.self)); return a.normalized ? v / 255 : v
            case 5120: let v = Float(raw.loadUnaligned(fromByteOffset: at + c, as: Int8.self)); return a.normalized ? max(v / 127, -1) : v
            case 5123: let v = Float(raw.loadUnaligned(fromByteOffset: at + c * 2, as: UInt16.self)); return a.normalized ? v / 65535 : v
            case 5122: let v = Float(raw.loadUnaligned(fromByteOffset: at + c * 2, as: Int16.self)); return a.normalized ? max(v / 32767, -1) : v
            case 5125: return Float(raw.loadUnaligned(fromByteOffset: at + c * 4, as: UInt32.self))
            default: return 0
            }
        }

        private func floats(_ index: Int, _ components: Int) -> [SIMD3<Float>]? {
            guard let a = accessor(index), a.components >= components else { return nil }
            return a.data.withUnsafeBytes { raw in
                (0..<a.count).map { i in
                    SIMD3(Self.value(a, raw, i, 0), Self.value(a, raw, i, 1), Self.value(a, raw, i, 2))
                }
            }
        }

        /// Texture coordinates, flipped: glTF's origin is the image's top
        /// left, USD's its bottom left.
        private func floats2(_ index: Int) -> [SIMD2<Float>]? {
            guard let a = accessor(index), a.components >= 2 else { return nil }
            return a.data.withUnsafeBytes { raw in
                (0..<a.count).map { i in SIMD2(Self.value(a, raw, i, 0), 1 - Self.value(a, raw, i, 1)) }
            }
        }

        private func indices(_ index: Int) -> [UInt32]? {
            guard let a = accessor(index), a.components == 1 else { return nil }
            return a.data.withUnsafeBytes { raw in
                (0..<a.count).map { i in
                    let at = a.offset + i * a.stride
                    switch a.componentType {
                    case 5121: return UInt32(raw.loadUnaligned(fromByteOffset: at, as: UInt8.self))
                    case 5123: return UInt32(raw.loadUnaligned(fromByteOffset: at, as: UInt16.self))
                    default: return raw.loadUnaligned(fromByteOffset: at, as: UInt32.self)
                    }
                }
            }
        }

        /// An image's bytes and file extension: from the binary chunk, or
        /// a data: URI. A file beside the .glb can't be reached.
        private func image(_ index: Int) -> (data: Data, ext: String)? {
            let images = array("images")
            guard images.indices.contains(index) else { return nil }
            let image = images[index]
            var mime = image["mimeType"] as? String ?? ""
            var bytes: Data?
            if let viewIndex = image["bufferView"] as? Int {
                let views = array("bufferViews")
                guard views.indices.contains(viewIndex) else { return nil }
                let offset = views[viewIndex]["byteOffset"] as? Int ?? 0
                let length = views[viewIndex]["byteLength"] as? Int ?? 0
                guard offset + length <= bin.count else { return nil }
                bytes = bin.subdata(in: (bin.startIndex + offset)..<(bin.startIndex + offset + length))
            } else if let uri = image["uri"] as? String, uri.hasPrefix("data:"), let comma = uri.firstIndex(of: ",") {
                mime = String(uri[uri.index(uri.startIndex, offsetBy: 5)..<comma]).components(separatedBy: ";").first ?? mime
                bytes = Data(base64Encoded: String(uri[uri.index(after: comma)...]))
            }
            guard let bytes else { return nil }
            let ext = mime.contains("jpeg") || mime.contains("jpg") ? "jpg" : "png"
            return (bytes, ext)
        }

        // MARK: Writing USD

        /// The layer, and the textures it names.
        func usda(offset: SIMD3<Float>, scale: Float) -> (Data, [(String, Data)]) {
            let materials = array("materials")
            let textures = array("textures")
            var out = """
            #usda 1.0
            (
                defaultPrim = "Model"
                metersPerUnit = 1
                upAxis = "Y"
            )

            def Xform "Model" (
                kind = "component"
            )
            {

            """
            var files: [(String, Data)] = []
            var textureFiles: [Int: String] = [:]

            // Primitives sharing a material, one mesh.
            let groups = Dictionary(grouping: primitives.indices, by: { primitives[$0].material })
            let used = groups.keys.sorted()
            for (meshNumber, material) in used.enumerated() {
                let members = groups[material] ?? []
                var points: [SIMD3<Float>] = []
                var normals: [SIMD3<Float>] = []
                var uvs: [SIMD2<Float>] = []
                var indices: [UInt32] = []
                let allNormals = members.allSatisfy { primitives[$0].normals != nil }
                let allUVs = members.allSatisfy { primitives[$0].uvs != nil }
                for member in members {
                    let p = primitives[member]
                    let base = UInt32(points.count)
                    points.append(contentsOf: p.points.map { ($0 + offset) * scale })
                    if allNormals, let n = p.normals { normals.append(contentsOf: n) }
                    if allUVs, let uv = p.uvs { uvs.append(contentsOf: uv) }
                    indices.append(contentsOf: p.indices.map { $0 + base })
                }
                let triangles = indices.count / 3
                guard triangles > 0 else { continue }
                let description = materials.indices.contains(material) ? materials[material] : [:]
                let doubleSided = description["doubleSided"] as? Bool ?? false

                out += "    def Mesh \"Mesh\(meshNumber)\" (\n        prepend apiSchemas = [\"MaterialBindingAPI\"]\n    )\n    {\n"
                out += "        uniform bool doubleSided = \(doubleSided ? 1 : 0)\n"
                out += "        int[] faceVertexCounts = ["
                out += String(repeating: "3, ", count: triangles - 1) + "3]\n"
                out += "        int[] faceVertexIndices = ["
                Self.appendInts(indices[0..<(triangles * 3)], to: &out)
                out += "]\n        point3f[] points = ["
                Self.append3(points, to: &out)
                out += "]\n"
                if allNormals, !normals.isEmpty {
                    out += "        normal3f[] normals = ["
                    Self.append3(normals, to: &out)
                    out += "] (\n            interpolation = \"vertex\"\n        )\n"
                }
                if allUVs, !uvs.isEmpty {
                    out += "        texCoord2f[] primvars:st = ["
                    Self.append2(uvs, to: &out)
                    out += "] (\n            interpolation = \"vertex\"\n        )\n"
                }
                out += "        uniform token subdivisionScheme = \"none\"\n"
                out += "        rel material:binding = </Model/Materials/M\(meshNumber)>\n    }\n\n"
            }

            out += "    def Scope \"Materials\"\n    {\n"
            for (meshNumber, material) in used.enumerated() {
                let description = materials.indices.contains(material) ? materials[material] : [:]
                let pbr = description["pbrMetallicRoughness"] as? [String: Any] ?? [:]
                let factor = (pbr["baseColorFactor"] as? [NSNumber])?.map(\.floatValue) ?? [1, 1, 1, 1]
                let colour = factor.count == 4 ? factor : [1, 1, 1, 1]
                // glTF's default is fully metallic, but a model that says
                // nothing — a scan, as most are — is not meant to be metal:
                // read so, Ted Nelson was chrome (2 Dec 2026).
                let metallic = (pbr["metallicFactor"] as? NSNumber)?.floatValue ?? 0
                let roughness = (pbr["roughnessFactor"] as? NSNumber)?.floatValue ?? 1
                let alphaMode = description["alphaMode"] as? String ?? "OPAQUE"
                var file: String?
                if let texture = (pbr["baseColorTexture"] as? [String: Any])?["index"] as? Int,
                   textures.indices.contains(texture), let source = textures[texture]["source"] as? Int {
                    if let known = textureFiles[source] {
                        file = known
                    } else if let image = image(source) {
                        let name = "textures/\(source).\(image.ext)"
                        files.append((name, image.data))
                        textureFiles[source] = name
                        file = name
                    }
                }
                let path = "/Model/Materials/M\(meshNumber)"
                out += "        def Material \"M\(meshNumber)\"\n        {\n"
                out += "            token outputs:surface.connect = <\(path)/Surface.outputs:surface>\n\n"
                out += "            def Shader \"Surface\"\n            {\n"
                out += "                uniform token info:id = \"UsdPreviewSurface\"\n"
                if file != nil {
                    out += "                color3f inputs:diffuseColor.connect = <\(path)/Texture.outputs:rgb>\n"
                    if alphaMode != "OPAQUE" {
                        out += "                float inputs:opacity.connect = <\(path)/Texture.outputs:a>\n"
                    }
                } else {
                    out += "                color3f inputs:diffuseColor = (\(colour[0]), \(colour[1]), \(colour[2]))\n"
                    if alphaMode != "OPAQUE" { out += "                float inputs:opacity = \(colour[3])\n" }
                }
                if alphaMode == "MASK" {
                    let cutoff = (description["alphaCutoff"] as? NSNumber)?.floatValue ?? 0.5
                    out += "                float inputs:opacityThreshold = \(cutoff)\n"
                }
                out += "                float inputs:metallic = \(metallic)\n"
                out += "                float inputs:roughness = \(roughness)\n"
                out += "                token outputs:surface\n            }\n"
                if let file {
                    out += "\n            def Shader \"Texture\"\n            {\n"
                    out += "                uniform token info:id = \"UsdUVTexture\"\n"
                    out += "                asset inputs:file = @\(file)@\n"
                    out += "                float2 inputs:st.connect = <\(path)/Reader.outputs:result>\n"
                    if colour != [1, 1, 1, 1] {
                        out += "                float4 inputs:scale = (\(colour[0]), \(colour[1]), \(colour[2]), \(colour[3]))\n"
                    }
                    out += "                token inputs:wrapS = \"repeat\"\n"
                    out += "                token inputs:wrapT = \"repeat\"\n"
                    out += "                token inputs:sourceColorSpace = \"sRGB\"\n"
                    out += "                float3 outputs:rgb\n"
                    out += "                float outputs:a\n            }\n"
                    out += "\n            def Shader \"Reader\"\n            {\n"
                    out += "                uniform token info:id = \"UsdPrimvarReader_float2\"\n"
                    out += "                string inputs:varname = \"st\"\n"
                    out += "                float2 outputs:result\n            }\n"
                }
                out += "        }\n"
            }
            out += "    }\n}\n"
            return (Data(out.utf8), files)
        }

        private static func number(_ value: Float) -> String {
            value.isFinite ? (value == value.rounded() && abs(value) < 1e7 ? String(Int(value)) : "\(value)") : "0"
        }

        private static func appendInts(_ values: ArraySlice<UInt32>, to out: inout String) {
            var first = true
            for value in values {
                if !first { out += ", " }
                out += String(value)
                first = false
            }
        }

        private static func append3(_ values: [SIMD3<Float>], to out: inout String) {
            var first = true
            for v in values {
                if !first { out += ", " }
                out += "(" + number(v.x) + ", " + number(v.y) + ", " + number(v.z) + ")"
                first = false
            }
        }

        private static func append2(_ values: [SIMD2<Float>], to out: inout String) {
            var first = true
            for v in values {
                if !first { out += ", " }
                out += "(" + number(v.x) + ", " + number(v.y) + ")"
                first = false
            }
        }
    }
}

/// A zip with nothing compressed, each file's data on an alignment
/// boundary — the USDZ form.
nonisolated enum StoredZip {

    static func archive(_ entries: [(String, Data)], alignment: Int) -> Data {
        var out = Data()
        var central = Data()
        for (name, data) in entries {
            let nameBytes = Data(name.utf8)
            let headerOffset = out.count
            let crc = crc32(data)
            let unpadded = headerOffset + 30 + nameBytes.count
            // Padding in the extra field, so the data starts aligned.
            var padding = (alignment - unpadded % alignment) % alignment
            if padding > 0 && padding < 4 { padding += alignment }
            out += u32(0x0403_4B50) + u16(20) + u16(0) + u16(0) + u16(0) + u16(0x21)
            out += u32(crc) + u32(UInt32(data.count)) + u32(UInt32(data.count))
            out += u16(UInt16(nameBytes.count)) + u16(UInt16(padding)) + nameBytes
            if padding > 0 {
                out += u16(0x1986) + u16(UInt16(padding - 4)) + Data(count: padding - 4)
            }
            out += data
            central += u32(0x0201_4B50) + u16(20) + u16(20) + u16(0) + u16(0) + u16(0) + u16(0x21)
            central += u32(crc) + u32(UInt32(data.count)) + u32(UInt32(data.count))
            central += u16(UInt16(nameBytes.count)) + u16(0) + u16(0) + u16(0) + u16(0) + u32(0)
            central += u32(UInt32(headerOffset)) + nameBytes
        }
        let centralOffset = out.count
        out += central
        out += u32(0x0605_4B50) + u16(0) + u16(0) + u16(UInt16(entries.count)) + u16(UInt16(entries.count))
        out += u32(UInt32(central.count)) + u32(UInt32(centralOffset)) + u16(0)
        return out
    }

    private static let table: [UInt32] = (0..<256).map { n -> UInt32 in
        var c = UInt32(n)
        for _ in 0..<8 { c = c & 1 != 0 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
        return c
    }

    static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        data.withUnsafeBytes { raw in
            for byte in raw.bindMemory(to: UInt8.self) {
                crc = table[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8)
            }
        }
        return crc ^ 0xFFFF_FFFF
    }

    private static func u16(_ v: UInt16) -> Data { withUnsafeBytes(of: v.littleEndian) { Data($0) } }
    private static func u32(_ v: UInt32) -> Data { withUnsafeBytes(of: v.littleEndian) { Data($0) } }
}
#endif
