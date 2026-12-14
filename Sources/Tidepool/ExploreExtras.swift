import SwiftUI
import TidepoolCore

/// One line of the confirmation for several items.
struct BatchItem: Identifiable {
    let node: Node
    /// Measured just now, not taken from the scan.
    let bytes: Int64
    let refusal: String?
    let warning: String?
    var id: String { node.id }
}

struct Batch: Identifiable {
    let id = UUID()
    let items: [BatchItem]
    var allowed: [BatchItem] { items.filter { $0.refusal == nil } }
    var bytes: Int64 { allowed.reduce(0) { $0 + $1.bytes } }
}

struct BatchSheet: View {
    let batch: Batch
    let confirm: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Move \(batch.allowed.count) \(batch.allowed.count == 1 ? "item" : "items") to Trash?").font(.headline)
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(batch.items) { row($0) }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.frame(maxHeight: 280)
            Text("Total: \(formatBytes(batch.bytes))").bold().monospacedDigit()
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(batch.allowed.contains { $0.warning != nil } ? "Move Anyway" : "Move to Trash", role: .destructive) {
                    dismiss()
                    confirm()
                }.disabled(batch.allowed.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 560)
    }

    private func row(_ item: BatchItem) -> some View {
        let found = label(for: item.node.url, isDirectory: item.node.isDirectory, home: userHome)
        return VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text((item.node.path as NSString).abbreviatingWithTildeInPath)
                    .lineLimit(1).truncationMode(.middle).strikethrough(item.refusal != nil)
                Spacer()
                Text(formatBytes(item.bytes)).monospacedDigit()
            }
            if let refusal = item.refusal { Text("Will not be moved: \(refusal)").foregroundStyle(.secondary) }
            else {
                if let found, found.kind != .rebuilds { Text(found.text).foregroundStyle(Theme.sun) }
                if let warning = item.warning { Text("⚠️ \(warning)").foregroundStyle(Theme.sun) }
            }
        }.font(.caption)
    }
}

/// The opened folder's contents as blocks sized by the space they use.
struct MapView: View {
    let folder: Node
    let open: (Node) -> Void
    let trash: (Node) -> Void
    let look: (Node) -> Void
    let hover: (Node, Bool) -> Void

    private static let limit = 60

    var body: some View {
        let children = folder.children.sorted { $0.bytes > $1.bytes }.filter { $0.bytes > 0 }
        let shown = Array(children.prefix(Self.limit))
        let rest = children.dropFirst(Self.limit).reduce(Int64(0)) { $0 + $1.bytes }
        GeometryReader { space in
            let values = shown.map { Double($0.bytes) } + (rest > 0 ? [Double(rest)] : [])
            // The layout wants largest first; the combined block may be bigger than the last few.
            let order = values.indices.sorted { values[$0] > values[$1] }
            let rects = Treemap.layout(order.map { values[$0] }, in: CGRect(origin: .zero, size: space.size))
            ZStack(alignment: .topLeading) {
                ForEach(Array(order.enumerated()), id: \.element) { position, index in
                    let rect = rects[position].insetBy(dx: 1, dy: 1)
                    if rect.width > 0 && rect.height > 0 {
                        block(index < shown.count ? shown[index] : nil, rest: rest, size: rect.size)
                            .offset(x: rect.minX, y: rect.minY)
                    }
                }
            }
        }
    }

    @ViewBuilder private func block(_ node: Node?, rest: Int64, size: CGSize) -> some View {
        let name = node?.name ?? "everything else"
        let bytes = node?.bytes ?? rest
        let found = node.flatMap { $0.isSummary ? nil : label(for: $0.url, isDirectory: $0.isDirectory, home: userHome) }
        let shape = RoundedRectangle(cornerRadius: 4)
        Button { if let node, node.isDirectory { open(node) } } label: {
            shape.fill(node?.isDirectory == true ? Theme.poolHigh : Theme.poolHigh.opacity(0.45))
                .overlay { shape.strokeBorder(Theme.sun.opacity(found != nil && found?.kind != .rebuilds ? 0.8 : 0)) }
                .overlay(alignment: .topLeading) {
                    if size.width > 60 && size.height > 30 {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(name).lineLimit(1).truncationMode(.middle)
                            Text(formatBytes(bytes)).monospacedDigit().foregroundStyle(Theme.mist)
                        }.font(.caption).padding(5)
                    }
                }
                .frame(width: size.width, height: size.height)
        }
        .buttonStyle(.plain)
        .help("\(name) · \(formatBytes(bytes))" + (found.map { " · \($0.text)" } ?? ""))
        .accessibilityLabel("\(name), \(formatBytes(bytes))")
        .onHover { if let node, !node.isSummary { hover(node, $0) } }
        .contextMenu {
            if let node, !node.isSummary {
                Button("Quick Look") { look(node) }
                Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([node.url]) }
                Button("Move to Trash…") { trash(node) }
                    .disabled(Remover(home: userHome).checkUserChoice(node.url) != nil)
            }
        }
    }
}
