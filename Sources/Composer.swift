import SwiftUI

/// What Return does in the message field. Command-Return belongs to the main button and always passes.
enum ReturnKey: Equatable {
    case pass, nothing, newLine, complete, send

    /// `composing` is an open input-method composition, where Return only confirms what was typed.
    static func action(_ modifiers: SwiftUI.EventModifiers,on: Bool,composing: Bool,suggesting: Bool,locked: Bool,repeated: Bool = false) -> ReturnKey {
        guard on,!composing else {return .pass}
        switch modifiers.intersection([.command,.shift,.control,.option]) {
        case .shift: return .newLine
        case []: return repeated ? .nothing:suggesting ? .complete:locked ? .nothing:.send
        default: return .pass
        }
    }
    static func hint(_ on: Bool) -> String { on ? "↵":"⌘↵" }
}

/// Finds the text view that edits the message. A window shares one between all its fields,
/// so everything set on it here is taken back when the message loses the cursor.
final class EditorProbe {
    weak var view: NSView?
    private weak var checked: NSTextView?
    private var before = [Bool]()

    /// Whatever has the cursor in the message's window.
    var focused: NSTextView? { view?.window?.firstResponder as? NSTextView }
    /// The same, only when it really lies over the message.
    var editor: NSTextView? { view.flatMap { view in focused.flatMap { Self.covers($0,view) ? $0:nil } } }

    static func covers(_ text: NSTextView,_ view: NSView) -> Bool {
        guard text.window != nil,text.window === view.window else {return false}
        let frame = text.superview ?? text
        let shared = frame.convert(frame.bounds,to:nil).intersection(view.convert(view.bounds,to:nil))
        return shared.width > 1 && shared.height > 1
    }
    /// Marks misspelled words and changes none of them.
    func check(_ on: Bool) {
        let editor = on ? editor:nil
        if let checked,checked !== editor {
            checked.isContinuousSpellCheckingEnabled = false
            if before.count == 4 {Self.replaces(checked,before)}
            self.checked = nil
        }
        guard let editor else {return}
        if checked == nil {
            before = [editor.isAutomaticSpellingCorrectionEnabled,editor.isAutomaticTextReplacementEnabled,editor.isAutomaticQuoteSubstitutionEnabled,editor.isAutomaticDashSubstitutionEnabled]
            checked = editor
        }
        Self.replaces(editor,[false,false,false,false])
        if !editor.isContinuousSpellCheckingEnabled {editor.isContinuousSpellCheckingEnabled = true}
    }
    private static func replaces(_ text: NSTextView,_ on: [Bool]) {
        text.isAutomaticSpellingCorrectionEnabled = on[0];text.isAutomaticTextReplacementEnabled = on[1]
        text.isAutomaticQuoteSubstitutionEnabled = on[2];text.isAutomaticDashSubstitutionEnabled = on[3]
    }
}

private struct EditorFinder: NSViewRepresentable {
    let probe: EditorProbe
    func makeNSView(context: Context) -> NSView {
        let view = NSView();probe.view = view
        return view
    }
    func updateNSView(_ view: NSView,context: Context) {probe.view = view}
}

/// The keys and the spelling marks of the message field.
struct ComposerField: ViewModifier {
    let store: Store
    let focused: Bool
    let locked: Bool
    let send: ()->Void
    @LocalState private var probe = EditorProbe()
    func body(content: Content) -> some View {
        content
            .onKeyPress(keys:[.return,KeyEquivalent("\u{3}")],phases:[.down,.repeat]) {enter($0)}
            .onKeyPress(keys:Presets.keys,phases:.down) { press in
                guard press.modifiers.intersection([.command,.shift,.control,.option]) == .control,let number = Int(String(press.key.character)) else {return .ignored}
                return store.usePreset(number) ? .handled:.ignored
            }
            .background(EditorFinder(probe:probe).allowsHitTesting(false).accessibilityHidden(true))
            .onChange(of:focused,initial:true) { _,focused in mark(focused && store.checkSpelling) }
            .onChange(of:store.checkSpelling) { _,on in mark(on && focused) }
            .onChange(of:store.draft) {if store.checkSpelling {mark(focused)}}
            .onDisappear {probe.check(false)}
    }
    /// The cursor arrives in the field just after SwiftUI reports it.
    private func mark(_ on: Bool) {DispatchQueue.main.async {probe.check(on)}}
    private func enter(_ press: KeyPress) -> KeyPress.Result {
        // A list that is about to close must not take the key.
        let suggesting = !store.suggested.isEmpty && Mention.at(store.draft) != nil
        switch ReturnKey.action(press.modifiers,on:store.returnSends,composing:probe.focused?.hasMarkedText() == true,suggesting:suggesting,locked:locked,repeated:press.phase == .repeat) {
        case .pass: return .ignored
        case .nothing: break
        case .newLine:
            if let editor = probe.focused {editor.insertNewlineIgnoringFieldEditor(nil)} else {store.draft += "\n"}
        case .complete: if let first = store.suggested.first {store.complete(first)}
        case .send: send()
        }
        return .handled
    }
}
