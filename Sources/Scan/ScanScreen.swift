import ARKit
import SceneKit
import SwiftUI

struct ScanScreen: View {
    var onSaved: @MainActor @Sendable (URL) -> Void
    @State private var model = ScanModel()
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        if ScanEngine.isSupported {
            scanner
        } else {
            ContentUnavailableView("LiDAR Scanner required", systemImage: "sensor",
                                   description: Text("Fathom needs an iPhone or iPad with a LiDAR Scanner."))
                .overlay(alignment: .topLeading) {
                    Button("Close", systemImage: "xmark") { dismiss() }
                        .labelStyle(.iconOnly)
                        .padding()
                }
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
        .overlay(alignment: .topLeading) {
            if model.phase != .scanning {
                Button("Close", systemImage: "xmark") { dismiss() }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.bordered)
                    .padding()
            }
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
                Text(model.mode == .object
                     ? "Put the object in the middle of the screen, then tap Start. Only the area around it is scanned."
                     : "Tap Start, then walk slowly around the room.")
                    .font(.footnote)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                captureButton("Start", systemImage: "record.circle", action: model.start)
            case .scanning:
                Text("\(model.status.keyframes) frames")
                    .font(.headline.monospacedDigit())
                HStack(spacing: 12) {
                    legend(.red, "Not captured")
                    legend(.yellow, "Needs more angles")
                    legend(.green, "Done")
                }
                .font(.caption)
                captureButton("Stop", systemImage: "stop.circle.fill") { model.stop(onSaved: onSaved) }
            case .saving:
                ProgressView("Saving")
            case .failed:
                Text("The scan could not be saved")
                    .font(.headline)
                captureButton("Try again", systemImage: "arrow.counterclockwise", action: model.preview)
            }
        }
        .padding()
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24))
    }

    private func legend(_ color: Color, _ title: String) -> some View {
        Label {
            Text(title)
        } icon: {
            Circle().fill(color).frame(width: 10, height: 10)
        }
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
