//
//  ClipboardHistoryView.swift
//  WindowSwitcher
//
//  Clipboard mode's results card: matching entries, newest first, and a preview of the selected one.
//

import ClipboardHistory
import SwiftUI

struct ClipboardHistoryView: View {
    @ObservedObject var clipboard: ClipboardViewModel
    let query: String
    let listWidth: CGFloat
    /// `nil` when previews are turned off in Settings.
    let previewWidth: CGFloat?
    var cornerRadius: CGFloat
    var padding: CGFloat

    private var items: [ClipItem] { clipboard.filteredItems(matching: query) }
    private var selected: ClipItem? { items[safe: clipboard.selectedIndex] }

    var body: some View {
        VStack(spacing: 0) {
            if clipboard.isPaused {
                Label("Recording paused · resume with ⌘K", systemImage: "pause.circle")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                Divider()
            }
            content
        }
    }

    @ViewBuilder
    private var content: some View {
        if clipboard.items.isEmpty {
            Text("Copy something and it shows up here")
                .foregroundColor(.secondary)
                .italic()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            HStack(spacing: 0) {
                list
                    .frame(width: previewWidth == nil ? nil : listWidth)
                    .frame(maxWidth: previewWidth == nil ? .infinity : nil)
                if let previewWidth {
                    Divider()
                    preview
                        .frame(width: previewWidth)
                }
            }
        }
    }

    private var list: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        row(item, isSelected: index == clipboard.selectedIndex)
                            .onTapGesture { clipboard.selectedIndex = index }
                    }
                    if items.isEmpty {
                        Text("No matches")
                            .foregroundColor(.secondary)
                            .italic()
                            .padding()
                    }
                }
            }
            .scrollIndicators(.never)
            .contentMargins(padding, for: .scrollContent)
            .onChange(of: clipboard.selectedIndex) { _, index in
                if let item = items[safe: index] { proxy.scrollTo(item.id) }
            }
        }
    }

    private func row(_ item: ClipItem, isSelected: Bool) -> some View {
        HStack(spacing: 10) {
            icon(for: item)
                .frame(width: 32, height: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title.isEmpty ? "(whitespace)" : item.title)
                    .font(.headline)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text(subtitle(for: item))
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
            Spacer()
        }
        .padding(.horizontal, 10)
        .frame(height: WindowRowView.height)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(isSelected ? Color.primary.opacity(0.12) : .clear)
        )
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private func icon(for item: ClipItem) -> some View {
        switch item.kind {
        case .text:
            Image(systemName: "text.alignleft")
                .font(.system(size: 18))
                .foregroundStyle(.secondary)
        case .image:
            ClipThumbnail(clipboard: clipboard, item: item)
        case .files:
            if let first = item.fileURLs?.first {
                Image(nsImage: NSWorkspace.shared.icon(forFile: first.path))
                    .resizable()
                    .scaledToFit()
            }
        }
    }

    private func subtitle(for item: ClipItem) -> String {
        let age = item.date.formatted(.relative(presentation: .named))
        return [item.sourceApp, age].compactMap { $0 }.joined(separator: " · ")
    }

    private static let previewTextLimit = 200_000

    private static func previewText(_ text: String) -> String {
        text.count > previewTextLimit ? text.prefix(previewTextLimit) + "\n…" : text
    }

    @ViewBuilder
    private var preview: some View {
        if let item = selected {
            switch item.kind {
            case .text:
                TextPreview(text: Self.previewText(item.text ?? ""), topScrollerInset: cornerRadius)
            case .image:
                ClipImagePreview(clipboard: clipboard, item: item, width: previewWidth ?? 0)
            case .files:
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(item.fileURLs ?? [], id: \.self) { url in
                            HStack(spacing: 8) {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                                    .resizable()
                                    .frame(width: 20, height: 20)
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(url.lastPathComponent).lineLimit(1)
                                    Text(url.deletingLastPathComponent().path)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .padding()
                }
                .modifier(PreviewScrollBarInsets(cornerRadius: cornerRadius))
            }
        } else {
            Text("No preview")
                .foregroundColor(.secondary)
                .italic()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// Keeps the preview's scroll bar clear of the card's rounded top-right corner and off its edge.
private struct PreviewScrollBarInsets: ViewModifier {
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        content
            .contentMargins(.top, cornerRadius, for: .scrollIndicators)
            .contentMargins([.bottom, .trailing], 6, for: .scrollIndicators)
    }
}

/// A list row's image thumbnail, decoded in the background on first show.
private struct ClipThumbnail: View {
    let clipboard: ClipboardViewModel
    let item: ClipItem
    @State private var loaded: NSImage?

    var body: some View {
        Group {
            if let image = loaded ?? clipboard.cachedThumbnail(for: item) {
                // size first, then crop: a frame alone doesn't clip, so a filled image spills over the row
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 32, height: 32)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.15))
                    )
            } else {
                Image(systemName: "photo").font(.system(size: 18)).foregroundStyle(.secondary)
            }
        }
        .task(id: item.id) {
            loaded = await clipboard.loadThumbnail(for: item)
        }
    }
}

/// The preview of an image entry, decoded in the background at the preview's size; moving on to
/// another entry before it is ready switches to that entry's image instead.
private struct ClipImagePreview: View {
    let clipboard: ClipboardViewModel
    let item: ClipItem
    let width: CGFloat
    @State private var loaded: (id: ClipItem.ID, image: NSImage)?

    var body: some View {
        ZStack {
            if let image = loaded?.id == item.id ? loaded?.image : clipboard.cachedPreview(for: item) {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFit()
                    .padding()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: item.id) {
            let scale = NSScreen.main?.backingScaleFactor ?? 2
            if let image = await clipboard.loadPreview(for: item, maxPixelSize: max(width, 400) * scale) {
                loaded = (item.id, image)
            }
        }
    }
}

/// A text entry's preview. AppKit's text view lays out only what is on screen, so long texts (a terminal's
/// scrollback) show at once; SwiftUI's `Text` lays out all of it first, stalling the list on every selection.
private struct TextPreview: NSViewRepresentable {
    let text: String
    /// Keeps the scroll bar clear of the card's rounded top-right corner.
    let topScrollerInset: CGFloat

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSTextView.scrollableTextView()
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.scrollerInsets = NSEdgeInsets(top: topScrollerInset, left: 0, bottom: 6, right: 6)
        if let textView = scrollView.documentView as? NSTextView {
            textView.isEditable = false
            textView.isSelectable = true
            textView.drawsBackground = false
            textView.font = .monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
            textView.textColor = .labelColor
            textView.textContainerInset = NSSize(width: 11, height: 16)  // with the container's 5 pt padding: 16
        }
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? NSTextView, textView.string != text else { return }
        textView.string = text
        textView.scrollToBeginningOfDocument(nil)
    }
}
