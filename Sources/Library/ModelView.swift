import SceneKit
import SwiftUI

struct ModelView: UIViewRepresentable {
    let scan: ScanSummary
    @Binding var measurement: Float?

    func makeCoordinator() -> Coordinator {
        Coordinator(measurement: $measurement)
    }

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView()
        view.scene = (try? scan.scene()) ?? SCNScene()
        view.allowsCameraControl = true
        view.autoenablesDefaultLighting = true
        view.backgroundColor = .systemBackground
        view.scene?.rootNode.addChildNode(context.coordinator.markers)
        view.addGestureRecognizer(UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tap)))
        return view
    }

    func updateUIView(_ view: SCNView, context: Context) {}

    @MainActor
    final class Coordinator: NSObject {
        let markers = SCNNode()
        private var measurement: Binding<Float?>
        private var points: [SCNVector3] = []

        init(measurement: Binding<Float?>) {
            self.measurement = measurement
        }

        @objc func tap(_ gesture: UITapGestureRecognizer) {
            guard let view = gesture.view as? SCNView,
                  let hit = view.hitTest(gesture.location(in: view), options: nil).first(where: { $0.node.parent !== markers })
            else { return }
            if points.count == 2 {
                points = []
                markers.childNodes.forEach { $0.removeFromParentNode() }
                measurement.wrappedValue = nil
            }
            let point = hit.worldCoordinates
            points.append(point)
            let radius = CGFloat(max(view.scene?.rootNode.boundingSphere.radius ?? 1, 0.01)) * 0.01
            let marker = SCNNode(geometry: SCNSphere(radius: radius))
            marker.geometry?.firstMaterial?.diffuse.contents = UIColor.systemYellow
            marker.geometry?.firstMaterial?.readsFromDepthBuffer = false
            marker.position = point
            markers.addChildNode(marker)
            guard points.count == 2 else { return }
            let line = SCNGeometry(sources: [SCNGeometrySource(vertices: points)],
                                   elements: [SCNGeometryElement(indices: [UInt16(0), 1], primitiveType: .line)])
            line.firstMaterial?.diffuse.contents = UIColor.systemYellow
            line.firstMaterial?.readsFromDepthBuffer = false
            markers.addChildNode(SCNNode(geometry: line))
            let a = SIMD3<Float>(points[0]), b = SIMD3<Float>(points[1])
            measurement.wrappedValue = simd_distance(a, b)
        }
    }
}
