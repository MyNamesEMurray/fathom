import CoreImage
import CoreMotion
import Foundation
import RealityKit
import UIKit

struct ProcessingProgress: Equatable, Sendable {
    var stage: String
    var fraction: Double?
}

enum ProcessingMethod: String, Codable, Hashable, Sendable {
    case photogrammetry
    case projectedTextures
}

struct ProcessingResult: Codable, Hashable, Sendable {
    var method: ProcessingMethod
    var model: String
    var scale: Float?
}

final class ScanProcessor: @unchecked Sendable {
    static let shared = ScanProcessor()

    private let lock = NSLock()
    private var session: PhotogrammetrySession?
    private let context = CIContext()
    private let maxTextureSize: CGFloat = 2048

    private init() {
        NotificationCenter.default.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: nil) { [self] _ in
            abortPhotogrammetry()
        }
        NotificationCenter.default.addObserver(forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: nil) { [self] _ in
            if ProcessInfo.processInfo.thermalState == .critical { abortPhotogrammetry() }
        }
    }

    func abortPhotogrammetry() {
        lock.withLock { session }?.cancel()
    }

    func process(_ directory: URL, progress: @escaping @Sendable (ProcessingProgress) -> Void) async throws -> ProcessingResult {
        progress(ProcessingProgress(stage: "Cleaning mesh"))
        let manifest = try JSONDecoder().decode(ScanManifest.self, from: Data(contentsOf: directory.appending(path: "scan.json")))
        var raw = try MeshData(decoding: Data(contentsOf: directory.appending(path: "mesh.bin")))
        if let focus = manifest.focus { raw = focus.crop(raw) }
        let mesh = MeshCleanup.clean(raw)
        try mesh.encoded().write(to: directory.appending(path: "mesh-clean.bin"))
        try Task.checkCancellation()

        var result: ProcessingResult?
        if manifest.mode == .object, manifest.keyframes.count >= 10, PhotogrammetrySession.isSupported {
            if let (model, scale) = try? await photogrammetry(manifest, directory: directory, detail: .reduced, progress: progress) {
                result = ProcessingResult(method: .photogrammetry, model: model, scale: scale)
            }
            try Task.checkCancellation()
        }
        let final = try result ?? projectTextures(mesh, manifest: manifest, directory: directory, progress: progress)
        try JSONEncoder().encode(final).write(to: directory.appending(path: "result.json"))
        return final
    }

    private func photogrammetry(_ manifest: ScanManifest, directory: URL, detail: PhotogrammetrySession.Request.Detail,
                                progress: @escaping @Sendable (ProcessingProgress) -> Void) async throws -> (String, Float?) {
        var configuration = PhotogrammetrySession.Configuration()
        configuration.sampleOrdering = .sequential
        configuration.isObjectMaskingEnabled = true
        let context = self.context
        let samples = manifest.keyframes.lazy.compactMap { Self.sample($0, directory: directory, context: context) }
        let session = try PhotogrammetrySession(input: samples, configuration: configuration)
        lock.withLock { self.session = session }
        defer { lock.withLock { self.session = nil } }

        let name = "model.usdz"
        let url = directory.appending(path: name)
        try? FileManager.default.removeItem(at: url)
        // Object Capture picks its own scale; ARKit camera positions are in metres, so their spacing gives the true scale.
        let reference = Dictionary(uniqueKeysWithValues: manifest.keyframes.map { ($0.index, $0.camera.pinhole.position) })
        try session.process(requests: [.modelFile(url: url, detail: detail), .poses])
        return try await withTaskCancellationHandler {
            var modelDone = false
            var scale: Float?
            var posesDone = false
            for try await output in session.outputs {
                switch output {
                case .requestProgress(_, let fraction):
                    progress(ProcessingProgress(stage: "Building photo model", fraction: fraction))
                case .requestComplete(_, .poses(let poses)):
                    scale = ModelScale.estimate(reference: reference, model: poses.posesBySample.mapValues(\.translation))
                    posesDone = true
                    if modelDone { return (name, scale) }
                case .requestComplete:
                    modelDone = true
                    if posesDone { return (name, scale) }
                case .processingComplete:
                    if modelDone { return (name, scale) }
                case .requestError(let request, let error):
                    guard case .poses = request else { throw error }
                    posesDone = true
                    if modelDone { return (name, scale) }
                case .processingCancelled:
                    throw CancellationError()
                default:
                    break
                }
            }
            throw CancellationError()
        } onCancel: {
            self.abortPhotogrammetry()
        }
    }

    private static func sample(_ keyframe: KeyframeRecord, directory: URL, context: CIContext) -> PhotogrammetrySample? {
        guard let image = CIImage(contentsOf: directory.appending(path: keyframe.image)),
              let buffer = pixelBuffer(width: Int(image.extent.width), height: Int(image.extent.height), format: kCVPixelFormatType_32BGRA)
        else { return nil }
        context.render(image, to: buffer)
        var sample = PhotogrammetrySample(id: keyframe.index, image: buffer)
        let gravity = Gravity.inDeviceFrame(cameraTransform: keyframe.camera.pinhole.transform)
        sample.gravity = CMAcceleration(x: gravity.x, y: gravity.y, z: gravity.z)
        if let depth = keyframe.depth,
           let data = try? Data(contentsOf: directory.appending(path: depth.file)),
           let map = pixelBuffer(width: depth.camera.width, height: depth.camera.height, format: kCVPixelFormatType_DepthFloat32) {
            copy(data, into: map, bytesPerRow: depth.camera.width * MemoryLayout<Float>.size)
            sample.depthDataMap = map
        }
        return sample
    }

    private static func pixelBuffer(width: Int, height: Int, format: OSType) -> CVPixelBuffer? {
        var buffer: CVPixelBuffer?
        let attributes = [kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any]()] as CFDictionary
        CVPixelBufferCreate(nil, width, height, format, attributes, &buffer)
        return buffer
    }

    private static func copy(_ data: Data, into buffer: CVPixelBuffer, bytesPerRow: Int) {
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return }
        let stride = CVPixelBufferGetBytesPerRow(buffer)
        data.withUnsafeBytes { source in
            for row in 0..<CVPixelBufferGetHeight(buffer) where (row + 1) * bytesPerRow <= source.count {
                base.advanced(by: row * stride).copyMemory(from: source.baseAddress!.advanced(by: row * bytesPerRow), byteCount: bytesPerRow)
            }
        }
    }

    private func projectTextures(_ mesh: MeshData, manifest: ScanManifest, directory: URL,
                                 progress: @escaping @Sendable (ProcessingProgress) -> Void) throws -> ProcessingResult {
        progress(ProcessingProgress(stage: "Projecting photos onto the LiDAR mesh"))
        let cameras = manifest.keyframes.map { $0.camera.pinhole }
        let depths = manifest.keyframes.map { DepthSampler(record: $0.depth, directory: directory) }
        let assignment = TextureProjection.assign(mesh, cameras: cameras, depthRange: CapturePolicy.forMode(manifest.mode).depthRange) { index, point in
            depths[index]?.isVisible(point) ?? true
        }
        try Task.checkCancellation()
        let textured = TextureProjection.build(mesh, assignment: assignment, cameras: cameras)
        let folder = directory.appending(path: "textured", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let texture = { (index: Int) in "frame-\(index).jpg" }
        let used = Set(assignment.compactMap { $0 }).sorted()
        for (n, index) in used.enumerated() {
            progress(ProcessingProgress(stage: "Writing textures", fraction: Double(n) / Double(used.count)))
            try writeTexture(from: directory.appending(path: manifest.keyframes[index].image), to: folder.appending(path: texture(index)))
        }
        try OBJWriter.obj(textured, materialLibrary: "model.mtl").write(to: folder.appending(path: "model.obj"), atomically: true, encoding: .utf8)
        try OBJWriter.mtl(textured, texture: texture).write(to: folder.appending(path: "model.mtl"), atomically: true, encoding: .utf8)
        return ProcessingResult(method: .projectedTextures, model: "textured/model.obj", scale: nil)
    }

    private func writeTexture(from source: URL, to destination: URL) throws {
        guard let image = CIImage(contentsOf: source), let space = CGColorSpace(name: CGColorSpace.sRGB) else { throw CocoaError(.fileReadCorruptFile) }
        let scale = min(1, maxTextureSize / max(image.extent.width, image.extent.height))
        let scaled = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        guard let data = context.jpegRepresentation(of: scaled, colorSpace: space,
                                                     options: [CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String): 0.85])
        else { throw CocoaError(.fileWriteUnknown) }
        try data.write(to: destination)
    }
}

extension ProcessingProgress {
    init(stage: String) {
        self.init(stage: stage, fraction: nil)
    }
}
