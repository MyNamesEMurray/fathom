import SwiftUI

struct LibraryView: View {
    @State private var scans: [ScanSummary] = []
    @State private var path: [ScanSummary] = []
    @State private var scanning = false

    var body: some View {
        NavigationStack(path: $path) {
            List {
                ForEach(scans) { scan in
                    NavigationLink(value: scan) {
                        HStack(spacing: 12) {
                            ScanThumbnail(url: scan.thumbnail)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(scan.created.formatted(date: .abbreviated, time: .shortened))
                                    .font(.headline)
                                Text("\(scan.mode == .object ? "Object" : "Room") · \(scan.keyframes) frames")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                if scan.result == nil {
                                    Text("Not processed")
                                        .font(.caption)
                                        .foregroundStyle(.orange)
                                }
                            }
                        }
                    }
                }
                .onDelete { offsets in
                    offsets.map { scans[$0] }.forEach(ScanStore.delete)
                    scans.remove(atOffsets: offsets)
                }
            }
            .overlay {
                if scans.isEmpty {
                    ContentUnavailableView("No scans yet", systemImage: "cube.transparent",
                                           description: Text("Tap Scan to capture an object or a room."))
                }
            }
            .navigationTitle("Fathom")
            .navigationDestination(for: ScanSummary.self) { scan in
                ScanDetailView(scan: scan) { reload() }
            }
            .toolbar {
                Button("Scan", systemImage: "camera.viewfinder") { scanning = true }
            }
            .fullScreenCover(isPresented: $scanning) {
                ScanScreen { directory in
                    scanning = false
                    reload()
                    if let scan = ScanStore.load(directory) { path = [scan] }
                }
            }
            .onAppear(perform: reload)
        }
    }

    private func reload() {
        scans = ScanStore.list()
    }
}

private struct ScanThumbnail: View {
    let url: URL?
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: "cube.transparent").foregroundStyle(.secondary)
            }
        }
        .frame(width: 60, height: 80)
        .background(.quaternary)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .task(id: url) {
            guard let url, let thumbnail = await UIImage(contentsOfFile: url.path)?.byPreparingThumbnail(ofSize: CGSize(width: 240, height: 180)),
                  let cgImage = thumbnail.cgImage
            else { return }
            image = UIImage(cgImage: cgImage, scale: 1, orientation: .right)
        }
    }
}
