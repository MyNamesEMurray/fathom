import ARKit
import SceneKit
import SwiftUI

struct ScanScreen: View {
    @State private var model = ScanModel()

    var body: some View {
        if ScanEngine.isSupported {
            scanner
        } else {
            ContentUnavailableView("LiDAR Scanner required", systemImage: "sensor",
                                   description: Text("Fathom needs an iPhone or iPad with a LiDAR Scanner."))
        }
    }

    private var scanner: some View {
        ZStack {
            ScanView(engine: model.engine)
                .ignoresSafeArea()
            VStack {
                if let warning = model.status.warning, model.phase == .scanning || model.phase == .ready {
                    Text(warning.message)
                        .font(.headline)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(.orange, in: Capsule())
                        .foregroundStyle(.black)
                        .transition(.opacity)
                }
                Spacer()
                controls
            }
            .padding()
            .animation(.default, value: model.status.warning)
        }
        .onAppear { model.preview() }
        .onDisappear { model.engine.pause() }
        .sensoryFeedback(.impact(weight: .light), trigger: model.status.keyframes) { _, new in new > 0 }
        .sensoryFeedback(.warning, trigger: model.status.warning) { _, new in new != nil && model.phase == .scanning }
    }

    @ViewBuilder
    private var controls: some View {
        VStack(spacing: 16) {
            switch model.phase {
            case .ready:
                Picker("Mode", selection: $model.mode) {
                    Text("Object").tag(ScanMode.object)
                    Text("Room").tag(ScanMode.room)
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 240)
                captureButton("Start", systemImage: "record.circle", action: model.start)
            case .scanning:
                Text("\(model.status.keyframes) frames")
                    .font(.headline.monospacedDigit())
                captureButton("Stop", systemImage: "stop.circle.fill", action: model.stop)
            case .saving:
                ProgressView("Saving")
            case .saved(let keyframes):
                Text("Saved \(keyframes) frames")
                    .font(.headline)
                captureButton("Build model", systemImage: "cube", action: model.process)
                Button("New scan", systemImage: "arrow.counterclockwise", action: model.preview)
            case .processing(let progress):
                if let fraction = progress.fraction {
                    ProgressView(progress.stage, value: fraction)
                } else {
                    ProgressView(progress.stage)
                }
                Text("Keep Fathom open until the model is ready.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Button("Cancel", role: .cancel, action: model.cancelProcessing)
            case .processed(let result):
                Text(result.method == .photogrammetry ? "Photo model ready" : "LiDAR model ready")
                    .font(.headline)
                captureButton("New scan", systemImage: "arrow.counterclockwise", action: model.preview)
            case .failed:
                Text("The scan could not be saved")
                    .font(.headline)
                captureButton("Try again", systemImage: "arrow.counterclockwise", action: model.preview)
            }
        }
        .padding()
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24))
    }

    private func captureButton(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.title2.weight(.semibold))
                .frame(minWidth: 160)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
    }
}

private struct ScanView: UIViewRepresentable {
    let engine: ScanEngine

    func makeUIView(context: Context) -> ARSCNView {
        let view = ARSCNView()
        view.session = engine.session
        view.automaticallyUpdatesLighting = false
        view.scene.rootNode.addChildNode(engine.meshRoot)
        return view
    }

    func updateUIView(_ view: ARSCNView, context: Context) {}
}
