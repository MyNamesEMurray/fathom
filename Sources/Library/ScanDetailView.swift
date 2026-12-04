import SwiftUI

struct ScanDetailView: View {
    @State var scan: ScanSummary
    var onChange: () -> Void
    @State private var job = ProcessingJob()
    @State private var measurement: Float?
    @State private var shared: SharedFiles?
    @State private var exportError: String?

    var body: some View {
        Group {
            if scan.result != nil {
                ModelView(scan: scan, measurement: $measurement)
                    .ignoresSafeArea(edges: .bottom)
                    .overlay(alignment: .bottom) { measureBar }
            } else {
                processing
            }
        }
        .navigationTitle(scan.created.formatted(date: .abbreviated, time: .shortened))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if scan.result != nil {
                Menu("Export", systemImage: "square.and.arrow.up") {
                    ForEach(ExportFormat.allCases) { format in
                        Button(format.rawValue) { export(format) }
                    }
                    Divider()
                    Button("Rebuild model", systemImage: "arrow.clockwise") {
                        try? FileManager.default.removeItem(at: scan.directory.appending(path: "result.json"))
                        scan.result = nil
                        measurement = nil
                        job.run(scan.directory)
                    }
                }
            }
        }
        .sheet(item: $shared) { ShareSheet(items: $0.urls) }
        .alert("Export failed", isPresented: Binding(get: { exportError != nil }, set: { if !$0 { exportError = nil } })) {
        } message: {
            Text(exportError ?? "")
        }
        .onAppear { if scan.result == nil { job.run(scan.directory) } }
        .onChange(of: job.state) { _, state in
            if case .done(let result) = state {
                scan.result = result
                onChange()
            }
        }
    }

    @ViewBuilder
    private var processing: some View {
        VStack(spacing: 16) {
            switch job.state {
            case .idle:
                Button("Build model", systemImage: "cube") { job.run(scan.directory) }
                    .buttonStyle(.borderedProminent)
            case .running(let progress):
                if let fraction = progress.fraction {
                    ProgressView(progress.stage, value: fraction)
                } else {
                    ProgressView(progress.stage)
                }
                Text("Keep Fathom open until the model is ready.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Button("Cancel", role: .cancel) { job.cancel() }
            case .done:
                ProgressView()
            case .failed:
                ContentUnavailableView("Processing failed", systemImage: "exclamationmark.triangle")
                Button("Try again") { job.run(scan.directory) }
            }
        }
        .padding()
    }

    private var measureBar: some View {
        Group {
            if let measurement {
                Text(measurement < 1 ? String(format: "%.1f cm", measurement * 100) : String(format: "%.2f m", measurement))
                    .font(.title3.monospacedDigit().weight(.semibold))
            } else {
                Text("Tap two points to measure")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial, in: Capsule())
        .padding()
    }

    private func export(_ format: ExportFormat) {
        do {
            let urls = try Exporter.files(format, for: scan)
            shared = urls.isEmpty ? nil : SharedFiles(urls: urls)
        } catch {
            exportError = error.localizedDescription
        }
    }
}

private struct SharedFiles: Identifiable {
    let id = UUID()
    let urls: [URL]
}

private struct ShareSheet: UIViewControllerRepresentable {
    let items: [URL]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
