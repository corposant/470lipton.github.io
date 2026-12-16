import SwiftUI
import UIKit

extension TagPalette {
    /// The tag's colour, ready to use (the same one its Map zone gets).
    static func tint(for tag: String) -> Color {
        let pair = color(for: tag)
        return Color(light: pair.light, dark: pair.dark)
    }
}

/// The tag menu: New Nog's Tags chip, the Map's info card, a nog's page and the List's
/// select bar all use it. A drawer (see `DrawerButton`) that holds a little tray of tags,
/// each one a soft pebble in its own colour: the nog's own first, then the most used.
/// Tap a tag and it takes: a tick draws itself in, the pebble fills, and the drawer closes
/// a moment later. "New" turns into a field in place (the only time the keyboard comes
/// up); "More" shows every tag once there are more than seven.
struct TagMenu<MenuLabel: View>: View {
    /// The tags on the nog now (with several nogs, the tags on all of them).
    let applied: [String]
    /// Tags on only some of several nogs: a dash, and a tap puts them on all.
    var partial: [String] = []
    /// Tags that can't be taken off here.
    var fixed: Set<String> = []
    let add: (String) -> Void
    let remove: (String) -> Void
    /// The button's look. The drawer is drawn from it, so the two always match.
    var look: NewtonLook = .tinted(Theme.blue)
    var style: DrawerButtonStyle = .newton
    var font: Font? = nil
    @ViewBuilder let label: () -> MenuLabel

    var body: some View {
        DrawerButton(title: "Tags", look: look, style: style, font: font, content: { context in
            AnyView(TagMenuRows(applied: applied, partial: partial, fixed: fixed,
                                add: add, remove: remove, context: context))
        }, label: label)
    }
}

/// The drawer's tray: tag pebbles that wrap like words, then New and More.
private struct TagMenuRows: View {
    let applied: [String]
    let partial: [String]
    let fixed: Set<String>
    let add: (String) -> Void
    let remove: (String) -> Void
    let context: DrawerContext
    @Environment(ItemStore.self) private var store
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .subheadline) private var fieldWidth: CGFloat = 110
    /// 36pt to look at; with the 8pt between pebbles, each takes taps over 44pt.
    @ScaledMetric(relativeTo: .subheadline) private var chipHeight: CGFloat = 36
    @State private var showingAll = false
    @State private var naming = false
    @State private var newName = ""
    @State private var flowHeight: CGFloat = 0
    /// What a tap just changed (tag → on), so its pebble shows it before the drawer closes.
    @State private var changed: [String: Bool] = [:]
    @FocusState private var fieldFocused: Bool
    /// VoiceOver starts on the first tag once the drawer is out.
    @AccessibilityFocusState private var voFocus: String?

    static var shown: Int { 7 }

    private let inset: CGFloat = 8
    private let gap: CGFloat = 8

    /// The tray keeps narrow at ordinary text sizes. At the accessibility sizes it may be
    /// as wide as the screen, and a long tag wraps onto more lines rather than being cut.
    private var trayWidth: CGFloat {
        typeSize.isAccessibilitySize ? context.maxWidth : min(context.maxWidth, max(context.anchorWidth, 248))
    }

    var body: some View {
        let all = allTags
        let tags = showingAll ? all : Array(all.prefix(Self.shown))
        let flowWidth = trayWidth - 2 * inset
        // The tags scroll when they can't all fit (every tag, or very large text).
        let room = max(context.maxHeight - chipHeight - 3 * inset, chipHeight * 2)
        VStack(alignment: .leading, spacing: 0) {
            if tags.isEmpty {
                Text("No tags yet. Make your first one.")
                    .font(.footnote)
                    .foregroundStyle(Theme.muted)
                    .frame(maxWidth: flowWidth, alignment: .leading)
                    .padding(.horizontal, inset + 2)
                    .padding(.top, inset + 2)
            } else {
                ScrollView {
                    ChipFlow(maxWidth: flowWidth, spacing: gap) {
                        ForEach(tags, id: \.self) { tag in
                            tagChip(tag)
                                .accessibilityFocused($voFocus, equals: tag)
                        }
                    }
                    .padding(inset)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { flowHeight = $0 }
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(height: min(flowHeight, room))
            }
            ChipFlow(maxWidth: flowWidth, spacing: gap) {
                if naming {
                    nameField
                } else {
                    Button { naming = true } label: { Text("New") }
                        .buttonStyle(TagChipStyle(color: Theme.violet, mark: .symbol("plus"),
                                                  isDashed: true, minHeight: chipHeight))
                        .accessibilityLabel("New tag")
                        .accessibilityHint("Opens a field to name it")
                }
                if all.count > Self.shown && !showingAll {
                    Button { showingAll = true } label: { Text("\(all.count - Self.shown) more") }
                        .buttonStyle(TagChipStyle(color: Theme.muted, mark: .symbol("ellipsis"),
                                                  minHeight: chipHeight))
                        .accessibilityLabel("More tags, \(all.count - Self.shown) more")
                        .accessibilityHint("Shows every tag")
                }
            }
            .padding(.horizontal, inset)
            .padding(.top, tags.isEmpty ? inset : 0)
            .padding(.bottom, inset)
        }
        // As narrow as the tags allow, never narrower than the button itself.
        .frame(minWidth: context.anchorWidth, alignment: .leading)
        .drawerFocus(context) { voFocus = allTags.first }
    }

    /// The nog's tags first, then every other tag, most used and most recent first.
    private var allTags: [String] {
        let mine = applied + partial
        let others = TagSuggester.suggest("", from: TagSuggester.stats(store.items.values),
                                          excluding: Set(mine), limit: .max)
        return mine + others
    }

    private func isOn(_ tag: String) -> Bool {
        applied.contains { $0.caseInsensitiveCompare(tag) == .orderedSame }
    }

    private func isPartial(_ tag: String) -> Bool {
        partial.contains { $0.caseInsensitiveCompare(tag) == .orderedSame }
    }

    private func tagChip(_ tag: String) -> some View {
        let justChanged = changed[tag.lowercased()]
        let on = justChanged ?? isOn(tag)
        let onSome = !on && justChanged == nil && isPartial(tag)
        let isFixed = fixed.contains(tag)
        return Button { toggle(tag, on: on) } label: { Text(tag) }
            .buttonStyle(TagChipStyle(color: TagPalette.tint(for: tag), mark: on ? .tick : onSome ? .dash : .dot,
                                      isOn: on, minHeight: chipHeight))
            // A tag typed in the text stays ticked at full strength; it just can't be taken off here.
            .disabled(isFixed)
            .accessibilityLabel(isFixed ? "\(tag), typed in the text" : onSome ? "\(tag), on some" : tag)
            .accessibilityAddTraits(on ? .isSelected : [])
            .accessibilityHint(on ? "Takes the tag off" : onSome ? "Puts the tag on all of them" : "Puts the tag on")
    }

    /// Puts the tag on (or takes it off). The pebble shows the change, then the drawer
    /// closes: long enough to see it land, short enough not to wait for. With VoiceOver,
    /// Reduce Motion or Low stimulation there's nothing to watch, so it closes at once.
    private func toggle(_ tag: String, on: Bool) {
        // One change per opening: a second tap while it closes does nothing.
        guard changed.isEmpty else { return }
        on ? remove(tag) : add(tag)
        guard !Calm.reducesMotion, !UIAccessibility.isVoiceOverRunning else {
            context.close()
            return
        }
        withAnimation(.snappy(duration: 0.22)) { changed[tag.lowercased()] = !on }
        Task {
            try? await Task.sleep(for: .milliseconds(280))
            context.close()
        }
    }

    private var nameField: some View {
        let shape = RoundedRectangle(cornerRadius: TagChipStyle.cornerRadius, style: .continuous)
        return HStack(spacing: 6) {
            Text("#")
                .foregroundStyle(Theme.violet)
                .frame(width: 14)
                .accessibilityHidden(true)
            TextField("new tag", text: $newName)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($fieldFocused)
                .submitLabel(.done)
                .onSubmit {
                    let tag = Item.cleanTag(newName)
                    if !tag.isEmpty { add(tag) }
                    context.close()
                }
                .frame(width: fieldWidth)
                .onAppear { fieldFocused = true }
                .accessibilityLabel("New tag name")
                .accessibilityHint("Type a name, then press Done.")
        }
        .font(.subheadline)
        .padding(.leading, 10)
        .padding(.trailing, 12)
        .frame(minHeight: chipHeight)
        .background(Theme.baseTop, in: shape)
        .overlay(shape.strokeBorder(Theme.violet, lineWidth: 2))
    }
}

// MARK: Pebbles

/// What sits at the front of a pebble.
private enum ChipMark: Equatable {
    /// The tag's colour, as a dot: the tag is off.
    case dot
    /// A hand-drawn tick: the tag is on.
    case tick
    /// A short dash: on some of several nogs.
    case dash
    /// An SF Symbol (New's plus, More's dots).
    case symbol(String)
}

/// A tag as a soft pebble: paper-coloured, outlined in the tag's colour, its name in
/// ordinary ink so it's easy to read whatever the colour. On, it fills with a wash of its
/// colour, the outline firms up and a tick draws itself in, so on and off never differ by
/// colour alone. Pressed, it gives a little, like a key.
private struct TagChipStyle: ButtonStyle {
    static let cornerRadius: CGFloat = 16

    let color: Color
    var mark: ChipMark = .dot
    var isOn = false
    /// A dashed outline: something that isn't there yet (New).
    var isDashed = false
    var minHeight: CGFloat = 36
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorSchemeContrast) private var contrast

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        let shape = RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
        return HStack(spacing: 6) {
            markView
                .frame(width: 14, height: 14)
                .accessibilityHidden(true)
            configuration.label
                .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                .truncationMode(.middle)
                .multilineTextAlignment(.leading)
        }
        .font(.subheadline)
        .foregroundStyle(Color.primary)
        .padding(.leading, 10)
        .padding(.trailing, 12)
        .padding(.vertical, 6)
        .frame(minHeight: minHeight)
        .background {
            ZStack {
                shape.fill(Theme.baseTop)
                shape.fill(color.opacity(isOn ? 0.20 : pressed ? 0.12 : 0))
            }
        }
        .overlay {
            // Full strength on or off (3:1 or better against the pebble and the drawer);
            // on is told apart by the heavier line, the wash and the tick.
            shape.strokeBorder(color, style: StrokeStyle(lineWidth: isOn || contrast == .increased ? 2 : 1,
                                                         dash: isDashed ? [4, 3] : []))
        }
        .scaleEffect(pressed ? 0.95 : 1)
        .nogAnimation(.spring(response: 0.24, dampingFraction: 0.62), value: pressed)
        // A few points beyond its edge, so the target is 44pt tall.
        .contentShape(.interaction, shape.inset(by: -4))
        .contentShape(.hoverEffect, shape)
    }

    @ViewBuilder
    private var markView: some View {
        switch mark {
        case .symbol(let name):
            Image(systemName: name)
                .font(.caption.weight(.bold))
                .foregroundStyle(color)
        case .dash:
            Capsule().fill(color).frame(width: 10, height: 2.2)
        case .dot, .tick:
            ZStack {
                Circle()
                    .fill(color)
                    .frame(width: 8, height: 8)
                    .scaleEffect(mark == .dot ? 1 : 0.2)
                    .opacity(mark == .dot ? 1 : 0)
                // Drawn in from its short stroke to its long one, as a pen would.
                HandTick()
                    .trim(from: 0, to: mark == .tick ? 1 : 0)
                    .stroke(color, style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
            }
        }
    }
}

/// A tick as a pen makes it: a short stroke down, a longer one up, neither quite straight.
struct HandTick: Shape {
    func path(in r: CGRect) -> Path {
        let w = r.width, h = r.height, x = r.minX, y = r.minY
        var p = Path()
        p.move(to: CGPoint(x: x + 0.08 * w, y: y + 0.54 * h))
        p.addQuadCurve(to: CGPoint(x: x + 0.38 * w, y: y + 0.86 * h),
                       control: CGPoint(x: x + 0.27 * w, y: y + 0.62 * h))
        p.addQuadCurve(to: CGPoint(x: x + 0.94 * w, y: y + 0.12 * h),
                       control: CGPoint(x: x + 0.50 * w, y: y + 0.44 * h))
        return p
    }
}

/// Lays pebbles out like words: left to right, wrapping onto new lines, no wider than
/// `maxWidth`. It takes only the width its lines need, so a drawer of two short tags stays
/// small. A pebble wider than a whole line is given the line, and its text wraps or is cut.
struct ChipFlow: Layout {
    var maxWidth: CGFloat
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let lines = arrange(in: min(proposal.width ?? .infinity, maxWidth), subviews: subviews)
        let width = lines.map(\.width).max() ?? 0
        let height = lines.map(\.height).reduce(0, +) + spacing * CGFloat(max(0, lines.count - 1))
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for line in arrange(in: min(bounds.width, maxWidth), subviews: subviews) {
            var x = bounds.minX
            for (index, size) in zip(line.indices, line.sizes) {
                subviews[index].place(at: CGPoint(x: x, y: y + (line.height - size.height) / 2),
                                      proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += line.height + spacing
        }
    }

    private struct Line {
        var indices: [Int] = []
        var sizes: [CGSize] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arrange(in limit: CGFloat, subviews: Subviews) -> [Line] {
        let limit = max(limit, 1)
        var lines: [Line] = [Line()]
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(ProposedViewSize(width: limit, height: nil))
            // Half a point of give, so a line measured at exactly this width fits again when placed.
            if !lines[lines.count - 1].indices.isEmpty,
               lines[lines.count - 1].width + spacing + size.width > limit + 0.5 {
                lines.append(Line())
            }
            var line = lines[lines.count - 1]
            line.width += (line.indices.isEmpty ? 0 : spacing) + size.width
            line.height = max(line.height, size.height)
            line.indices.append(index)
            line.sizes.append(size)
            lines[lines.count - 1] = line
        }
        return lines
    }
}
