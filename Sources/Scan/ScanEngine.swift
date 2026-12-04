import ARKit
import CoreImage
import SceneKit

enum ScanWarning: String, Sendable {
    case initializing
    case relocalizing
    case trackingLost
    case lowFeatures
    case tooFast
    case tooDark

    var message: String {
        switch self {
        case .initializing: "Move the phone slowly to start tracking"
        case .relocalizing: "Return to where you were"
        case .trackingLost: "Tracking lost"
        case .lowFeatures: "Point at something with more detail"
        case .tooFast: "Slow down"
        case .tooDark: "More light needed"
        }
    }
}

struct ScanStatus: Equatable, Sendable {
    var keyframes = 0
    var warning: ScanWarning?
}

final class ScanEngine: NSObject, ARSessionDelegate, @unchecked Sendable {
    let session = ARSession()
    let meshRoot = SCNNode()

    // Everything below is touched only on `queue`, which is also the session's delegate queue.
    private let queue = DispatchQueue(label: "fathom.scan", qos: .userInitiated)
    private let ciContext = CIContext()
    private let evaluationInterval = 0.1
    private let sampleLimit = 4000
    private var onStatus: (@Sendable (ScanStatus) -> Void)?
    private var policy = CapturePolicy.forMode(.object)
    private var selector = KeyframeSelector(policy: .forMode(.object))
    private var motion = MotionMeter()
    private var coverage = CoverageGrid(voxelSize: 0.02)
    private var meshes: [UUID: MeshData] = [:]
    private var nodes: [UUID: SCNNode] = [:]
    private var sample: (points: [SIMD3<Float>], normals: [SIMD3<Float>]) = ([], [])
    private var scanning = false
    private var captureInFlight = false
    private var lastEvaluation = 0.0
    private var status = ScanStatus()
    private var manifest: ScanManifest?
    private var focus: FocusRegion?
    private var directory: URL?
    private var stopCompletion: (@Sendable (URL?) -> Void)?

    private let material: SCNMaterial = {
        let material = SCNMaterial()
        material.lightingModel = .constant
        material.diffuse.contents = UIColor.white
        return material
    }()

    static var isSupported: Bool {
        ARWorldTrackingConfiguration.supportsSceneReconstruction(.mesh)
            && ARWorldTrackingConfiguration.supportsFrameSemantics(.sceneDepth)
    }

    override init() {
        super.init()
        session.delegate = self
        session.delegateQueue = queue
    }

    func setStatusHandler(_ handler: @escaping @Sendable (ScanStatus) -> Void) {
        queue.async { self.onStatus = handler }
    }

    func runPreview() {
        let config = ARWorldTrackingConfiguration()
        config.worldAlignment = .gravity
        config.sceneReconstruction = ARWorldTrackingConfiguration.supportsSceneReconstruction(.meshWithClassification) ? .meshWithClassification : .mesh
        for semantics: ARConfiguration.FrameSemantics in [.sceneDepth, .smoothedSceneDepth]
        where ARWorldTrackingConfiguration.supportsFrameSemantics(semantics) {
            config.frameSemantics.insert(semantics)
        }
        if let format = ARWorldTrackingConfiguration.recommendedVideoFormatForHighResolutionFrameCapturing {
            config.videoFormat = format
        }
        queue.async {
            self.scanning = false
            self.focus = nil
            self.meshes = [:]
            self.sample = ([], [])
            self.coverage = CoverageGrid(voxelSize: self.policy.voxelSize)
            SCNTransaction.begin()
            self.nodes.values.forEach { $0.removeFromParentNode() }
            SCNTransaction.commit()
            self.nodes = [:]
            self.publish(ScanStatus())
        }
        session.run(config, options: [.resetTracking, .removeExistingAnchors])
    }

    func pause() {
        session.pause()
    }

    func start(mode: ScanMode, id: UUID, directory: URL) {
        Self.lockCamera(true)
        queue.async {
            self.policy = .forMode(mode)
            self.selector = KeyframeSelector(policy: self.policy)
            self.motion = MotionMeter()
            self.coverage = CoverageGrid(voxelSize: self.policy.voxelSize)
            self.focus = mode == .object ? self.focusAhead() : nil
            self.manifest = ScanManifest(id: id, created: Date(), mode: mode, focus: self.focus)
            self.rebuildSample()
            self.directory = directory
            self.lastEvaluation = 0
            self.scanning = true
            self.recolorAll()
            self.publish(ScanStatus())
        }
    }

    func stop(completion: @escaping @Sendable (URL?) -> Void) {
        Self.lockCamera(false)
        queue.async {
            self.scanning = false
            self.stopCompletion = completion
            if !self.captureInFlight { self.finish() }
        }
    }

    // MARK: ARSessionDelegate (called on `queue`)

    func session(_ session: ARSession, didUpdate frame: ARFrame) {
        let camera = frame.camera
        motion.update(pose: camera.transform, time: frame.timestamp)
        var next = status
        next.warning = warning(for: frame)
        defer { publish(next) }
        guard scanning, !captureInFlight, frame.timestamp - lastEvaluation >= evaluationInterval else { return }
        lastEvaluation = frame.timestamp

        let sharpness = Self.sharpness(frame.capturedImage)
        selector.noteSharpness(sharpness)
        let pinhole = PinholeCamera(camera)
        let gain = coverage.gain(camera: pinhole, points: sample.points, normals: sample.normals,
                                 depthRange: policy.depthRange, targetViews: policy.targetViews)
        var trackingNormal = false
        if case .normal = camera.trackingState { trackingNormal = true }
        let verdict = selector.evaluate(time: frame.timestamp, trackingNormal: trackingNormal,
                                        linearSpeed: motion.linearSpeed, angularSpeed: motion.angularSpeed,
                                        sharpness: sharpness, pose: camera.transform, gain: gain)
        if verdict == .accept { capture(frame, sharpness: sharpness) }
    }

    func session(_ session: ARSession, didAdd anchors: [ARAnchor]) {
        updateMeshes(anchors)
    }

    func session(_ session: ARSession, didUpdate anchors: [ARAnchor]) {
        updateMeshes(anchors)
    }

    func session(_ session: ARSession, didRemove anchors: [ARAnchor]) {
        SCNTransaction.begin()
        for anchor in anchors {
            meshes[anchor.identifier] = nil
            nodes.removeValue(forKey: anchor.identifier)?.removeFromParentNode()
        }
        SCNTransaction.commit()
        rebuildSample()
    }

    // MARK: Keyframes

    private func capture(_ frame: ARFrame, sharpness: Double) {
        guard let directory, let manifest else { return }
        captureInFlight = true
        selector.accept(pose: frame.camera.transform, time: frame.timestamp)
        let index = manifest.keyframes.count
        let depth = writeDepth(frame, index: index, directory: directory)
        session.captureHighResolutionFrame { [self] highRes, _ in
            let record = highRes.flatMap { writeKeyframe($0, index: index, sharpness: sharpness, depth: depth, directory: directory) }
            queue.async { self.finishCapture(record) }
        }
    }

    private func finishCapture(_ record: KeyframeRecord?) {
        captureInFlight = false
        if let record {
            manifest?.keyframes.append(record)
            var allPoints: [SIMD3<Float>] = [], allNormals: [SIMD3<Float>] = []
            for mesh in meshes.values {
                for (i, point) in mesh.positions.enumerated() where focus?.contains(point) ?? true {
                    allPoints.append(point)
                    allNormals.append(i < mesh.normals.count ? mesh.normals[i] : .zero)
                }
            }
            coverage.record(camera: record.camera.pinhole, points: allPoints, normals: allNormals, depthRange: policy.depthRange)
            recolorAll()
            var next = status
            next.keyframes = manifest?.keyframes.count ?? 0
            publish(next)
        }
        if stopCompletion != nil { finish() }
    }

    private func finish() {
        let completion = stopCompletion
        stopCompletion = nil
        guard let directory, let manifest else {
            completion?(nil)
            return
        }
        let mesh = MeshData.merged(Array(meshes.values))
        do {
            try mesh.encoded().write(to: directory.appending(path: "mesh.bin"))
            try JSONEncoder().encode(manifest).write(to: directory.appending(path: "scan.json"))
            completion?(directory)
        } catch {
            completion?(nil)
        }
        self.manifest = nil
        self.directory = nil
    }

    private func writeKeyframe(_ frame: ARFrame, index: Int, sharpness: Double, depth: DepthRecord?, directory: URL) -> KeyframeRecord? {
        let name = "frame-\(index).heic"
        let image = CIImage(cvPixelBuffer: frame.capturedImage)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let data = ciContext.heifRepresentation(of: image, format: .RGBA8, colorSpace: space, options: [:]),
              (try? data.write(to: directory.appending(path: name))) != nil
        else { return nil }
        return KeyframeRecord(index: index, time: frame.timestamp, image: name, camera: CameraRecord(PinholeCamera(frame.camera)),
                              depth: depth, sharpness: sharpness)
    }

    private func writeDepth(_ frame: ARFrame, index: Int, directory: URL) -> DepthRecord? {
        guard let depth = frame.smoothedSceneDepth ?? frame.sceneDepth else { return nil }
        let file = "depth-\(index).f32"
        guard Self.writePlane(depth.depthMap, bytesPerPixel: 4, to: directory.appending(path: file)) else { return nil }
        var confidence: String?
        if let map = depth.confidenceMap, Self.writePlane(map, bytesPerPixel: 1, to: directory.appending(path: "confidence-\(index).u8")) {
            confidence = "confidence-\(index).u8"
        }
        let width = CVPixelBufferGetWidth(depth.depthMap), height = CVPixelBufferGetHeight(depth.depthMap)
        let scale = Float(width) / Float(frame.camera.imageResolution.width)
        var intrinsics = frame.camera.intrinsics
        intrinsics[0][0] *= scale
        intrinsics[1][1] *= scale
        intrinsics[2][0] *= scale
        intrinsics[2][1] *= scale
        let camera = PinholeCamera(transform: frame.camera.transform, intrinsics: intrinsics, imageSize: SIMD2(Float(width), Float(height)))
        return DepthRecord(file: file, confidence: confidence, camera: CameraRecord(camera))
    }

    private static func writePlane(_ buffer: CVPixelBuffer, bytesPerPixel: Int, to url: URL) -> Bool {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return false }
        let width = CVPixelBufferGetWidth(buffer), height = CVPixelBufferGetHeight(buffer)
        let rowBytes = CVPixelBufferGetBytesPerRow(buffer)
        var data = Data(capacity: width * height * bytesPerPixel)
        for row in 0..<height {
            data.append(base.advanced(by: row * rowBytes).assumingMemoryBound(to: UInt8.self), count: width * bytesPerPixel)
        }
        return (try? data.write(to: url)) != nil
    }

    private static func sharpness(_ buffer: CVPixelBuffer) -> Double {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddressOfPlane(buffer, 0) else { return 0 }
        let height = CVPixelBufferGetHeightOfPlane(buffer, 0)
        let rowBytes = CVPixelBufferGetBytesPerRowOfPlane(buffer, 0)
        return Sharpness.laplacianVariance(luma: UnsafeRawBufferPointer(start: base, count: rowBytes * height),
                                           width: CVPixelBufferGetWidthOfPlane(buffer, 0), height: height, rowBytes: rowBytes)
    }

    // MARK: Mesh and coverage overlay

    private func updateMeshes(_ anchors: [ARAnchor]) {
        let meshAnchors = anchors.compactMap { $0 as? ARMeshAnchor }
        guard !meshAnchors.isEmpty else { return }
        SCNTransaction.begin()
        for anchor in meshAnchors {
            let mesh = MeshData(anchor)
            meshes[anchor.identifier] = mesh
            node(for: anchor.identifier).geometry = geometry(for: mesh)
        }
        SCNTransaction.commit()
        rebuildSample()
    }

    private func node(for id: UUID) -> SCNNode {
        if let node = nodes[id] { return node }
        let node = SCNNode()
        meshRoot.addChildNode(node)
        nodes[id] = node
        return node
    }

    private func recolorAll() {
        SCNTransaction.begin()
        for (id, mesh) in meshes { nodes[id]?.geometry = geometry(for: mesh) }
        SCNTransaction.commit()
    }

    private func rebuildSample() {
        let total = meshes.values.reduce(0) { $0 + $1.positions.count }
        let stride = max(1, total / sampleLimit)
        var points: [SIMD3<Float>] = [], normals: [SIMD3<Float>] = []
        for mesh in meshes.values {
            for i in Swift.stride(from: 0, to: mesh.positions.count, by: stride) where focus?.contains(mesh.positions[i]) ?? true {
                points.append(mesh.positions[i])
                normals.append(i < mesh.normals.count ? mesh.normals[i] : .zero)
            }
        }
        sample = (points, normals)
    }

    private func geometry(for mesh: MeshData) -> SCNGeometry {
        let vertices = SCNGeometrySource(vertices: mesh.positions.map { SCNVector3($0.x, $0.y, $0.z) })
        let colors = mesh.positions.map { point in
            manifest == nil || !(focus?.contains(point) ?? true)
                ? SIMD4<Float>(1, 1, 1, 0.12)
                : Self.color(views: coverage.views(at: point), target: policy.targetViews)
        }
        let colorSource = SCNGeometrySource(data: colors.withUnsafeBytes { Data($0) }, semantic: .color, vectorCount: colors.count,
                                            usesFloatComponents: true, componentsPerVector: 4, bytesPerComponent: 4,
                                            dataOffset: 0, dataStride: MemoryLayout<SIMD4<Float>>.stride)
        let geometry = SCNGeometry(sources: [vertices, colorSource], elements: [SCNGeometryElement(indices: mesh.indices, primitiveType: .triangles)])
        geometry.materials = [material]
        return geometry
    }

    private func focusAhead() -> FocusRegion? {
        guard let frame = session.currentFrame else { return nil }
        let query = frame.raycastQuery(from: CGPoint(x: 0.5, y: 0.5), allowing: .estimatedPlane, alignment: .any)
        if let hit = session.raycast(query).first {
            let t = hit.worldTransform.columns.3
            return FocusRegion(center: SIMD3(t.x, t.y, t.z))
        }
        let ahead = frame.camera.transform * SIMD4<Float>(0, 0, -0.5, 1)
        return FocusRegion(center: SIMD3(ahead.x, ahead.y, ahead.z))
    }

    private static func color(views: Int, target: Int) -> SIMD4<Float> {
        switch views {
        case 0: SIMD4(1, 0.25, 0.2, 0.45)
        case ..<target: SIMD4(1, 0.8, 0.2, 0.4)
        default: SIMD4(0.2, 1, 0.5, 0.25)
        }
    }

    // MARK: Status

    private func warning(for frame: ARFrame) -> ScanWarning? {
        switch frame.camera.trackingState {
        case .notAvailable:
            return .trackingLost
        case .limited(let reason):
            switch reason {
            case .initializing: return .initializing
            case .relocalizing: return .relocalizing
            case .excessiveMotion: return .tooFast
            case .insufficientFeatures: return .lowFeatures
            default: return .trackingLost
            }
        case .normal:
            break
        }
        if motion.linearSpeed > policy.maxLinearSpeed || motion.angularSpeed > policy.maxAngularSpeed { return .tooFast }
        if let light = frame.lightEstimate?.ambientIntensity, light < 200 { return .tooDark }
        return nil
    }

    private func publish(_ next: ScanStatus) {
        guard next != status else { return }
        status = next
        onStatus?(next)
    }

    private static func lockCamera(_ locked: Bool) {
        guard let device = ARWorldTrackingConfiguration.configurableCaptureDeviceForPrimaryCamera,
              (try? device.lockForConfiguration()) != nil
        else { return }
        defer { device.unlockForConfiguration() }
        let focus: AVCaptureDevice.FocusMode = locked ? .locked : .continuousAutoFocus
        let exposure: AVCaptureDevice.ExposureMode = locked ? .locked : .continuousAutoExposure
        let whiteBalance: AVCaptureDevice.WhiteBalanceMode = locked ? .locked : .continuousAutoWhiteBalance
        if device.isFocusModeSupported(focus) { device.focusMode = focus }
        if device.isExposureModeSupported(exposure) { device.exposureMode = exposure }
        if device.isWhiteBalanceModeSupported(whiteBalance) { device.whiteBalanceMode = whiteBalance }
    }
}

extension PinholeCamera {
    init(_ camera: ARCamera) {
        self.init(transform: camera.transform, intrinsics: camera.intrinsics,
                  imageSize: SIMD2(Float(camera.imageResolution.width), Float(camera.imageResolution.height)))
    }
}

extension MeshData {
    init(_ anchor: ARMeshAnchor) {
        let geometry = anchor.geometry
        let transform = anchor.transform
        let rotation = simd_float3x3(transform)
        func vector(_ source: ARGeometrySource, _ i: Int) -> SIMD3<Float> {
            let p = UnsafeRawPointer(source.buffer.contents()).advanced(by: source.offset + source.stride * i)
            return SIMD3(p.load(as: Float.self), p.load(fromByteOffset: 4, as: Float.self), p.load(fromByteOffset: 8, as: Float.self))
        }
        let positions = (0..<geometry.vertices.count).map { i in
            let world = transform * SIMD4(vector(geometry.vertices, i), 1)
            return SIMD3(world.x, world.y, world.z)
        }
        let normals = (0..<geometry.normals.count).map { simd_normalize(rotation * vector(geometry.normals, $0)) }
        let faces = geometry.faces
        let base = UnsafeRawPointer(faces.buffer.contents())
        let indices = (0..<faces.count * faces.indexCountPerPrimitive).map { i in
            faces.bytesPerIndex == 2 ? UInt32(base.load(fromByteOffset: i * 2, as: UInt16.self)) : base.load(fromByteOffset: i * 4, as: UInt32.self)
        }
        var classes: [UInt8] = []
        if let source = geometry.classification {
            let p = UnsafeRawPointer(source.buffer.contents())
            classes = (0..<source.count).map { p.load(fromByteOffset: source.offset + source.stride * $0, as: UInt8.self) }
        }
        self.init(positions: positions, normals: normals, indices: indices, faceClasses: classes)
    }
}
