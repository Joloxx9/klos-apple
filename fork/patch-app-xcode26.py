#!/usr/bin/env python3
"""Split two SwiftUI modifier chains that Xcode 26's type checker gives up on
(Xcode 27 builds them as they are). Run from the repository root; each edit is
skipped with a notice when upstream has changed the code."""
import pathlib

def patch(path, old, new, append=""):
    p = pathlib.Path(path)
    s = p.read_text()
    if old not in s:
        print(f"pattern not found in {path}; skipped")
        return
    s = s.replace(old, new, 1) + append
    p.write_text(s)
    print(f"patched {path}")

# ItemDetailView: the control picker's dismiss handler becomes a method.
patch(
    "iosApp/iosApp/Screens/Detail/ItemDetailView.swift",
    """        .sheet(item: $controlRequestBox, onDismiss: {
            router.refitItemDetail()
            if shouldOpenRemoteAfterPickerDismiss {
                shouldOpenRemoteAfterPickerDismiss = false
                if siloControl.errorMessage != nil {
                    siloControl.isShowingRemoteControl = true
                } else {
                    siloControl.showRemoteControl()
                }
            }
        }) { box in""",
    """        .sheet(item: $controlRequestBox, onDismiss: klosControlPickerDismissed) { box in""",
    append="""
#if os(iOS)
extension ItemDetailPhoneContent {
    fileprivate func klosControlPickerDismissed() {
        router.refitItemDetail()
        guard shouldOpenRemoteAfterPickerDismiss else { return }
        shouldOpenRemoteAfterPickerDismiss = false
        if siloControl.errorMessage != nil {
            siloControl.isShowingRemoteControl = true
        } else {
            siloControl.showRemoteControl()
        }
    }
}
#endif
""",
)

# ItemDetailView: each `Binding(get: { x != nil }, set: { ... x = nil })` the
# alerts build inline becomes a property.
def nil_bindings(path):
    import re
    p = pathlib.Path(path)
    s = p.read_text()
    rx = re.compile(r"Binding\(\s*get: \{ (\w+) != nil \},\s*set: \{ if !\$0 \{ \1 = nil \} \}\s*\)")
    names = sorted(set(rx.findall(s)))
    if not names:
        print(f"no inline nil bindings in {path}; skipped")
        return
    s = rx.sub(lambda m: f"klosShown_{m.group(1)}", s)
    props = "".join(
        f"""    fileprivate var klosShown_{n}: Binding<Bool> {{
        Binding<Bool>(get: {{ {n} != nil }}, set: {{ shown in if !shown {{ {n} = nil }} }})
    }}
""" for n in names)
    s += "\n#if !os(tvOS)\nextension ItemDetailPhoneContent {\n" + props + "}\n#endif\n"
    p.write_text(s)
    print(f"patched {path}: {', '.join(names)}")

nil_bindings("iosApp/iosApp/Screens/Detail/ItemDetailView.swift")

# ItemDetailView: the phone detail page's body is one modifier chain too long
# for Xcode 26; split it into stages that are type-checked one at a time.
def split_body(path):
    p = pathlib.Path(path)
    s = p.read_text()
    head = "    var body: some View {\n        Group {"
    cuts = [
        "\n        .onAppear {\n",
        "\n        #if os(iOS)\n        .onReceive(NotificationCenter.default.publisher(for: .metadataItemDidChange))",
        "\n        #if os(iOS)\n        // The card draws its own floating controls",
    ]
    end = "\n        #endif\n    }\n"
    start = s.find(head)
    if start < 0:
        print(f"body not found in {path}; skipped")
        return
    pos = [s.find(c, start) for c in cuts]
    if min(pos) < 0 or pos != sorted(pos):
        print(f"body cut points not found in {path}; skipped")
        return
    stop = s.find(end, pos[-1])
    if stop < 0:
        print(f"body end not found in {path}; skipped")
        return
    stop += len("\n        #endif")
    body = s[start + len("    var body: some View {\n"):stop]
    rel = [x - start - len("    var body: some View {\n") for x in pos]
    chunks = [body[:rel[0]]] + [body[rel[i]:(rel[i + 1] if i + 1 < len(rel) else len(body))] for i in range(len(rel))]
    out = "    var body: some View {\n        klosStage3(klosStage2(klosStage1(klosStage0)))\n    }\n\n"
    out += "    private var klosStage0: some View {\n" + chunks[0] + "\n    }\n"
    for i, c in enumerate(chunks[1:], 1):
        out += f"\n    private func klosStage{i}(_ content: some View) -> some View {{\n        content" + c + "\n    }\n"
    s = s[:start] + out + s[stop + len("\n    }\n"):]
    p.write_text(s)
    print(f"patched {path}: body split in {len(chunks)} stages")

split_body("iosApp/iosApp/Screens/Detail/ItemDetailView.swift")

# TVHomeCustomizeOverlay: each footer pill is built by its own method with
# its values computed up front.
patch(
    "iosApp/iosApp/tvOS/Screens/Home/TVHomeCustomizeOverlay.swift",
    """            ForEach(activeFooterActions, id: \\.self) { action in
                let isSelected = highlighted == .footer(action)
                HStack(spacing: 10) {
                    Image(systemName: footerIcon(for: action))
                        .font(.system(size: 20, weight: .semibold))
                    Text(footerTitle(for: action))
                        .font(.system(size: 22, weight: .semibold))
                }
                .foregroundStyle(isSelected ? Color.black : Color.white.opacity(0.9))
                .padding(.horizontal, 26)
                .padding(.vertical, 15)
                .background(
                    Capsule().fill(
                        isSelected
                            ? Color.white
                            : (action == .done ? Color.white.opacity(0.18) : Color.white.opacity(0.10))
                    )
                )
                .overlay(
                    Capsule().strokeBorder(
                        isSelected ? Color.white : Color.white.opacity(0.16),
                        lineWidth: isSelected ? 2 : 1
                    )
                )
                .scaleEffect(isSelected ? 1.04 : 1.0)
                .animation(reduceMotion ? nil : SiloTheme.springAnimation, value: isSelected)
                .accessibilityElement(children: .combine)
                .accessibilityLabel(footerTitle(for: action))
                .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
                .accessibilityAction {
                    guard !isOverlayOpen, !isFinishingDone, grabbedRowId == nil else { return }
                    highlighted = .footer(action)
                    handleSelect()
                }
            }
""",
    """            ForEach(activeFooterActions, id: \\.self) { action in
                klosFooterPill(action)
            }
""",
)
patch(
    "iosApp/iosApp/tvOS/Screens/Home/TVHomeCustomizeOverlay.swift",
    """    private func footerTitle(for action: FooterAction) -> String {""",
    """    private func klosFooterPill(_ action: FooterAction) -> some View {
        let isSelected: Bool = highlighted == .footer(action)
        let title: String = footerTitle(for: action)
        let foreground: Color = isSelected ? .black : Color.white.opacity(0.9)
        let idleFill: Color = action == .done ? Color.white.opacity(0.18) : Color.white.opacity(0.10)
        let fill: Color = isSelected ? .white : idleFill
        let stroke: Color = isSelected ? .white : Color.white.opacity(0.16)
        let lineWidth: CGFloat = isSelected ? 2 : 1
        let scale: CGFloat = isSelected ? 1.04 : 1.0
        let animation: Animation? = reduceMotion ? nil : SiloTheme.springAnimation
        let traits: AccessibilityTraits = isSelected ? [.isButton, .isSelected] : [.isButton]
        let label = HStack(spacing: 10) {
            Image(systemName: footerIcon(for: action))
                .font(.system(size: 20, weight: .semibold))
            Text(title)
                .font(.system(size: 22, weight: .semibold))
        }
        let pill = label
            .foregroundStyle(foreground)
            .padding(.horizontal, 26)
            .padding(.vertical, 15)
            .background(Capsule().fill(fill))
            .overlay(Capsule().strokeBorder(stroke, lineWidth: lineWidth))
        return pill
            .scaleEffect(scale)
            .animation(animation, value: isSelected)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(title)
            .accessibilityAddTraits(traits)
            .accessibilityAction {
                guard !isOverlayOpen, !isFinishingDone, grabbedRowId == nil else { return }
                highlighted = .footer(action)
                handleSelect()
            }
    }

    private func footerTitle(for action: FooterAction) -> String {""",
)
