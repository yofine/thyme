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
                configuration.label.markdownMargin(top: 6)
            }
            .markdownBlockStyle(\.table) { configuration in
                ViewThatFits(in: .horizontal) {
                    configuration.label
                    ScrollView(.horizontal) { configuration.label }
                }
                .markdownTableBorderStyle(.init(color: Theme.border))
                .markdownTableBackgroundStyle(.alternatingRows(Theme.surface, Theme.muted))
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
                    .frame(minWidth: 64, maxWidth: configuration.column == 0 ? 100 : 240, alignment: .leading)
                    .padding(.horizontal, 10).padding(.vertical, 9)
                    .relativeLineSpacing(.em(0.2))
            }
            .markdownBlockStyle(\.codeBlock) { configuration in
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Text(configuration.language ?? "代码")
                        Spacer()
                        Button { copyText(configuration.content) } label: {
                            Image(systemName: "doc.on.doc")
                        }.accessibilityLabel("复制代码")
                    }
                    .font(.system(size: 12)).foregroundStyle(Theme.secondary)
                    .padding(12)
                    Divider()
                    ScrollView(.horizontal) {
                        configuration.label
                    #if os(iOS)
                    .streamInk(ink, block: configuration.content, em: 14)
                    #endif
                            .markdownTextStyle {
                                FontFamilyVariant(.monospaced)
                                FontSize(14)
                                BackgroundColor(nil)
                            }
                            .relativeLineSpacing(.em(0.2)).padding(12)
                    }
                }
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
