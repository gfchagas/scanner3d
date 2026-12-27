import SwiftUI
import Combine
import RealityKit
import ARKit

@main
struct Scanner3DApp: App {
    var body: some SwiftUI.Scene {
        WindowGroup { ContentView() }
    }
}

final class Scanner: ObservableObject {
    let arView = ARView(frame: .zero, cameraMode: .ar, automaticallyConfigureSession: false)
    @Published var fileURL: URL?
    @Published var status = "Toque em Iniciar e mova o iPhone devagar."

    func start() {
        guard ARWorldTrackingConfiguration.supportsSceneReconstruction(.mesh) else {
            status = "Este aparelho não tem LiDAR."
            return
        }
        let config = ARWorldTrackingConfiguration()
        config.sceneReconstruction = .mesh
        arView.debugOptions.insert(.showSceneUnderstanding) // mostra a malha na tela
        arView.session.run(config, options: [.resetTracking, .removeExistingAnchors, .resetSceneReconstruction])
        fileURL = nil
        status = "Escaneando..."
    }

    func export() {
        let anchors = arView.session.currentFrame?.anchors.compactMap { $0 as? ARMeshAnchor } ?? []
        var body = Data()
        var count: UInt32 = 0

        func put<T>(_ value: T) {
            withUnsafeBytes(of: value) { body.append(contentsOf: $0) }
        }

        for anchor in anchors {
            let vertices = anchor.geometry.vertices
            let faces = anchor.geometry.faces

            // Vértice no mundo, convertido de metros (Y para cima) para milímetros (Z para cima)
            func vertex(_ i: Int) -> SIMD3<Float> {
                let p = vertices.buffer.contents()
                    .advanced(by: vertices.offset + vertices.stride * i)
                    .assumingMemoryBound(to: Float.self)
                let w = anchor.transform * SIMD4<Float>(p[0], p[1], p[2], 1)
                return SIMD3<Float>(w.x, -w.z, w.y) * 1000
            }

            for face in 0..<faces.count {
                let t = (0..<3).map { k -> SIMD3<Float> in
                    let index = faces.buffer.contents()
                        .advanced(by: (face * 3 + k) * faces.bytesPerIndex)
                        .assumingMemoryBound(to: UInt32.self).pointee
                    return vertex(Int(index))
                }
                let c = simd_cross(t[1] - t[0], t[2] - t[0])
                let n = simd_length(c) > 0 ? simd_normalize(c) : SIMD3<Float>(0, 0, 0)
                for v in [n, t[0], t[1], t[2]] {
                    put(v.x); put(v.y); put(v.z)
                }
                put(UInt16(0))
                count += 1
            }
        }

        guard count > 0 else {
            status = "Nada escaneado ainda."
            return
        }

        var stl = Data(count: 80) // cabeçalho do STL binário
        withUnsafeBytes(of: count) { stl.append(contentsOf: $0) }
        stl.append(body)

        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("scan-\(Int(Date().timeIntervalSince1970)).stl")
        do {
            try stl.write(to: url)
            fileURL = url
            status = "\(count) triângulos. Pronto para compartilhar."
        } catch {
            status = "Erro ao salvar: \(error.localizedDescription)"
        }
    }
}

struct CameraView: UIViewRepresentable {
    let arView: ARView
    func makeUIView(context: Context) -> ARView { arView }
    func updateUIView(_ uiView: ARView, context: Context) {}
}

struct ContentView: View {
    @StateObject private var scanner = Scanner()

    var body: some View {
        ZStack(alignment: .bottom) {
            CameraView(arView: scanner.arView).ignoresSafeArea()

            VStack(spacing: 12) {
                Text(scanner.status).font(.footnote)
                HStack {
                    Button("Iniciar / Reiniciar") { scanner.start() }
                    Button("Gerar STL") { scanner.export() }
                    if let url = scanner.fileURL {
                        ShareLink("Enviar", item: url)
                    }
                }
                .buttonStyle(.borderedProminent)
            }
            .padding()
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
            .padding()
        }
    }
}
