import SwiftUI
import MarkdownUI

/// Keep the original Markdown for copying and history; render its block structure here.
struct AssistantMarkdown: View {
    var text: String
    #if os(iOS)
    var ink: AnswerInk? = nil
    #endif

    var body: some View {
        Markdown(text)
            .markdownTextStyle {
                FontSize(16)
                ForegroundColor(Theme.ink)
                BackgroundColor(nil)
            }
            .markdownTextStyle(\.link) { ForegroundColor(Theme.accent) }
            .markdownTextStyle(\.code) {
                FontFamilyVariant(.monospaced)
                FontSize(.em(0.88))
                BackgroundColor(Theme.chrome)
            }
            .markdownBlockStyle(\.heading1) { heading($0, size: 24) }
            .markdownBlockStyle(\.heading2) { heading($0, size: 20) }
            .markdownBlockStyle(\.heading3) { heading($0, size: 17) }
            .markdownBlockStyle(\.paragraph) { configuration in
                configuration.label
                    #if os(iOS)
                    .streamInk(ink, block: configuration.content.renderPlainText())
                    #endif
                    .fixedSize(horizontal: false, vertical: true)
                    .relativeLineSpacing(.em(0.3))
                    .markdownMargin(top: 0, bottom: 14)
            }
            .markdownBlockStyle(\.listItem) { configuration in
                configuration.label
                    .labelStyle(ReplyListStyle())
                    .markdownMargin(top: 5)
            }
            .markdownBlockStyle(\.bulletedListMarker) { marker in
                Text(verbatim: marker.listLevel == 1 ? "•" : "◦")
                    .foregroundStyle(Theme.accent)
                    .frame(minWidth: 10)
            }
            .markdownBlockStyle(\.numberedListMarker) { marker in
                Text(verbatim: "\(marker.itemNumber).")
                    .monospacedDigit().fixedSize()
            }
            .markdownBlockStyle(\.table) { configuration in
                ViewThatFits(in: .horizontal) {
                    configuration.label.fixedSize(horizontal: false, vertical: true)
                    ScrollView(.horizontal) {
                        configuration.label.fixedSize(horizontal: true, vertical: true)
                    }
                    .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
                    .scrollIndicatorsFlash(onAppear: true)
                    .accessibilityIdentifier("wideMarkdownTable")
                }
                .markdownTableBorderStyle(.init(color: Theme.border))
                .markdownTableBackgroundStyle(.alternatingRows(Theme.surface, Theme.muted))
                .markdownTextStyle { FontSize(14) }
                .markdownMargin(top: 4, bottom: 16)
            }
            .markdownBlockStyle(\.tableCell) { configuration in
                configuration.label
                    #if os(iOS)
                    .streamInk(ink, block: configuration.content.renderPlainText())
                    #endif
                    .markdownTextStyle {
                        if configuration.row == 0 { FontWeight(.semibold) }
                        BackgroundColor(nil)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(minWidth: 42, idealWidth: 58, maxWidth: 168, alignment: .leading)
                    .gridCellAnchor(.topLeading)
                    .padding(.horizontal, 6).padding(.vertical, 7)
                    .relativeLineSpacing(.em(0.2))
            }
            .markdownBlockStyle(\.codeBlock) { configuration in
                ReplyCodeBlock(code: configuration.content, language: configuration.language)
                    .background(Theme.muted, in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.border))
                    .markdownMargin(top: 4, bottom: 16)
            }
            // Set the base theme outside the individual environment overrides.
            .markdownTheme(.gitHub)
            #if os(macOS)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            #endif
    }

    private func heading(_ configuration: BlockConfiguration, size: CGFloat) -> some View {
        configuration.label
            #if os(iOS)
            .streamInk(ink, block: configuration.content.renderPlainText(), em: size)
            #endif
            .markdownTextStyle { FontSize(size); FontWeight(.semibold) }
            .relativeLineSpacing(.em(0.2))
            .markdownMargin(top: 20, bottom: 10)
    }
}

private struct ReplyListStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            configuration.icon.fixedSize()
            configuration.title.fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct ReplyCodeBlock: View {
    let code: String
    let language: String?
    @State private var wrap = true

    private var source: some View {
        Text(verbatim: code)
            .font(.system(size: 14, design: .monospaced))
            .foregroundStyle(Theme.ink)
            .lineSpacing(3)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: !wrap, vertical: true)
            .padding(12)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                Text(verbatim: language ?? "代码").lineLimit(1)
                Spacer(minLength: 4)
                Button { wrap.toggle() } label: {
                    Image(systemName: wrap ? "arrow.turn.down.left" : "arrow.left.and.right").frame(width: 36, height: 36)
                }
                .foregroundStyle(wrap ? Theme.accent : Theme.secondary)
                .accessibilityLabel(wrap ? "关闭自动换行" : "开启自动换行")
                Button { copyText(code) } label: {
                    Image(systemName: "doc.on.doc").frame(width: 36, height: 36)
                }.accessibilityLabel("复制代码")
            }
            .font(.system(size: 13)).foregroundStyle(Theme.secondary)
            .padding(.leading, 12).padding(.trailing, 4)
            Divider()
            if wrap {
                source
            } else {
                ScrollView(.horizontal) { source }
                    .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            }
        }
    }
}
