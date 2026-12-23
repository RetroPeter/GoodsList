import CoreImage.CIFilterBuiltins
import SwiftUI
import UIKit

/// Share, the same as on the web and on Android: lists as chips (all
/// preselected, the active one first), then one card with the QR code and
/// the link, plus the code when exactly one list is chosen. Phones stack the
/// card, iPads put the QR code beside the fields.
struct ShareView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var selected: [String] = []
    @State private var bundles: [String: BundleLinks] = [:]
    /// The selection whose bundle link could not be created, and why; offers a retry.
    @State private var failed: (codes: [String], message: String)?
    @State private var attempt = 0

    private static let maxLists = 20

    /// Lists on the open list's server, the active one first: a link names one server.
    private var candidates: [Membership] {
        let shared = model.listsOnActiveServer
        return shared.filter { $0.code == model.activeCode } + shared.filter { $0.code != model.activeCode }
    }

    /// Selected codes in candidate order.
    private var codes: [String] { candidates.map(\.code).filter(selected.contains) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    FormHeader("Listen zum Teilen")
                    FlowLayout(spacing: 8) {
                        ForEach(candidates) { entry in chip(entry) }
                    }
                    if codes.isEmpty {
                        hint("Mindestens eine Liste auswählen")
                    } else if codes.count >= Self.maxLists, candidates.count > codes.count {
                        hint("Höchstens 20 Listen pro Link")
                    }
                    if let link {
                        card(link)
                        hint(codes.count == 1
                            ? LocalizedStringKey("Alle mit diesem Link oder Code können die Liste lesen und ändern.")
                            : LocalizedStringKey("Alle mit diesem Link können die Listen lesen und ändern. Ein Link für mehrere Listen gilt nur begrenzt (standardmäßig 7 Tage)."))
                        if let text = shareText {
                            ShareLink(item: text) {
                                Label("Teilen …", systemImage: "square.and.arrow.up")
                                    .font(.sans(.headline, .semibold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 14)
                                    .foregroundStyle(Palette.onButton)
                                    .background(Palette.button, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }
                        }
                    } else if let failure = failed, failure.codes == codes {
                        Text(verbatim: failure.message)
                            .font(.sans(.footnote))
                            .foregroundStyle(.red)
                        Button("Erneut versuchen") {
                            failed = nil
                            attempt += 1
                        }
                        .font(.sans(.subheadline, .semibold))
                        .foregroundStyle(Palette.accentText)
                    } else if !codes.isEmpty {
                        ProgressView().frame(maxWidth: .infinity)
                    }
                }
                .padding(20)
                .frame(maxWidth: 820)
                .frame(maxWidth: .infinity)
            }
            .foregroundStyle(Palette.ink)
            .background(Palette.card.ignoresSafeArea())
            .navigationTitle("Teilen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Fertig") { dismiss() }
                }
            }
            .onAppear {
                if selected.isEmpty { selected = Array(candidates.prefix(Self.maxLists).map(\.code)) }
            }
            // Several lists share one bundle link from the server; one list needs none.
            .task(id: [codes.joined(separator: ","), String(attempt)]) {
                let key = codes
                guard key.count > 1, bundles[key.joined(separator: ",")] == nil else { return }
                do {
                    bundles[key.joined(separator: ",")] = try await model.createBundle(codes: key)
                } catch {
                    if !Task.isCancelled { failed = (key, friendlyMessage(error)) }
                }
            }
        }
        .dialogHost()
        .presentationDetents([.large])
    }

    /// The web link for the selection: built locally for one list, from the server for several.
    private var link: String? {
        switch codes.count {
        case 0: nil
        case 1: candidates.first { $0.code == codes[0] }.flatMap { model.shareLink(for: $0) }
        default: bundles[codes.joined(separator: ",")]?.web
        }
    }

    private var shareText: String? {
        if codes.count == 1, let entry = candidates.first(where: { $0.code == codes[0] }) {
            return model.shareText(for: entry)
        }
        return bundles[codes.joined(separator: ",")].map(model.bundleShareText)
    }

    private func chip(_ entry: Membership) -> some View {
        let on = selected.contains(entry.code)
        let full = codes.count >= Self.maxLists
        return Button {
            if on { selected.removeAll { $0 == entry.code } } else { selected.append(entry.code) }
        } label: {
            HStack(spacing: 6) {
                if on { Image(systemName: "checkmark").font(.caption.weight(.bold)) }
                Text(entry.name)
            }
            .font(.sans(.subheadline, .semibold))
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .foregroundStyle(on ? Palette.onButton : Palette.muted)
            .background(on ? Palette.button : Palette.soft, in: Capsule())
            .overlay(Capsule().stroke(on ? Palette.button : Palette.line))
        }
        .buttonStyle(.plain)
        .disabled(!on && full)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    @ViewBuilder private func card(_ link: String) -> some View {
        let fields = VStack(alignment: .leading, spacing: 14) {
            CopyField(title: "Link", value: link, monospaced: false)
            if codes.count == 1 {
                CopyField(title: "Code der Liste", value: Links.formatCode(codes[0]), monospaced: true)
            }
        }
        Group {
            if sizeClass == .regular {
                HStack(spacing: 24) {
                    QRCodeImage(text: link)
                    fields
                }
            } else {
                VStack(spacing: 14) {
                    QRCodeImage(text: link)
                    fields
                }
            }
        }
        .padding(sizeClass == .regular ? 20 : 16)
        .frame(maxWidth: .infinity)
        .background(Palette.soft, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func hint(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(.sans(.footnote))
            .foregroundStyle(Palette.muted)
    }
}

/// A value to copy: coral caption, the value in a field, its own copy button.
private struct CopyField: View {
    let title: LocalizedStringKey
    let value: String
    let monospaced: Bool
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            FormHeader(title)
            HStack(spacing: 8) {
                // The link is long and cut; the code wraps at its dashes so it stays readable.
                Text(verbatim: value)
                    .font(monospaced ? .system(.subheadline, design: .monospaced) : .sans(.subheadline))
                    .lineLimit(monospaced ? 2 : 1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Palette.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Palette.line))
                Button {
                    UIPasteboard.general.string = value
                    copied = true
                } label: {
                    Text(copied ? LocalizedStringKey("Kopiert") : LocalizedStringKey("Kopieren"))
                        .font(.sans(.subheadline, .semibold))
                        .foregroundStyle(Palette.onButton)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(Palette.button, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .onChange(of: value) { _, _ in copied = false }
    }
}

/// Dark on white in both modes: scanners expect it.
private struct QRCodeImage: View {
    let text: String

    var body: some View {
        Group {
            if let image = Self.render(text) {
                Image(uiImage: image)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
            } else {
                Color.clear
            }
        }
        .frame(width: 180, height: 180)
        .padding(12)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Palette.line))
        .accessibilityLabel("QR-Code des Einladungslinks")
    }

    private static func render(_ text: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage,
              let image = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: image)
    }
}

/// Chips in rows that wrap, left aligned.
private struct FlowLayout: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let height = rows.last.map { $0.y + $0.height } ?? 0
        let width = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: bounds.minY + row.y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
        }
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
        var y: CGFloat = 0
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var row = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let needed = row.indices.isEmpty ? size.width : row.width + spacing + size.width
            if needed > width, !row.indices.isEmpty {
                rows.append(row)
                row = Row(y: row.y + row.height + spacing)
            }
            row.width = row.indices.isEmpty ? size.width : row.width + spacing + size.width
            row.height = max(row.height, size.height)
            row.indices.append(index)
        }
        if !row.indices.isEmpty { rows.append(row) }
        return rows
    }
}
