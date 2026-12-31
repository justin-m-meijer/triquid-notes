import SwiftUI

extension View {
    /// The page's navigation title. Beside the note tree (iPad, Mac) it is drawn like the tree's own
    /// large title, at the same height and size, so the two headings line up; the system large
    /// title sat a few points lower. On iPhone the system large title stays, unless `drawnOnPhone`.
    /// `gapBelow` is the space before the page's content; lists starting with a section margin of
    /// their own (Recents' segments) pass less.
    /// `drawnOnPhone` draws it on iPhone too, for pages whose content does not scroll under the
    /// title as one piece (Search's field above its lists): the system large title followed the
    /// list below the field and stayed drawn over the field once results replaced the empty state.
    /// `background` is the page's own background, for pages with custom colors (Search).
    func widePageTitle(_ title: String, gapBelow: CGFloat = 11, drawnOnPhone: Bool = false, background: Color = .trinoteGround) -> some View {
        modifier(WidePageTitle(title: title, gapBelow: gapBelow, drawnOnPhone: drawnOnPhone, background: background))
    }
}

private struct WidePageTitle: ViewModifier {
    @Environment(\.appFont) private var appFont
    let title: String
    let gapBelow: CGFloat
    let drawnOnPhone: Bool
    let background: Color
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    func body(content: Content) -> some View {
        if horizontalSizeClass == .regular {
            // No navigation title and a compact bar, exactly like Home: on a Mac the split view gives
            // both columns the taller bar of either, so any difference moved the tree too.
            content
                .toolbarTitleDisplayMode(.inline)
                .safeAreaInset(edge: .top, spacing: 0) {
                    heading(leading: WidePageTitle.leading)
                }
        } else if drawnOnPhone {
            // Keeps the title for the back button's menu, but the bar stays compact and empty.
            content
                .navigationTitle(title)
                .toolbarTitleDisplayMode(.inline)
                .toolbar(removing: .title)
                .safeAreaInset(edge: .top, spacing: 0) {
                    heading(leading: WidePageTitle.phoneLeading)
                }
        } else {
            content.navigationTitle(title)
        }
    }

    private func heading(leading: CGFloat) -> some View {
        Text(title)
            .headingFont(34)
            .foregroundStyle(Color.trinoteTextPrimary)
            .lineLimit(1)
            .accessibilityAddTraits(.isHeader)
            // Same box as the tree's title row (46 pt, text centered) and the compact
            // section gap below it, so the first card starts where the tree's does.
            .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
            .padding(.leading, leading)
            .padding(.bottom, gapBelow)
            .background(background)
    }

    /// The tree's list margin plus its 4 pt row inset.
    static let leading: CGFloat = 24
    /// The system large title's margin on iPhone, where the search field starts too.
    static let phoneLeading: CGFloat = 16
}
