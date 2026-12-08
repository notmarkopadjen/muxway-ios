import MuxwayClient
import SwiftUI
import UIKit

/// The keyboard, from anywhere: put away by resigning whatever has it (the input line, or the
/// pane while it is typed into directly).
enum SoftKeyboard {
    @MainActor static func dismiss() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}

/// Direct typing: an input with nothing to see that takes the keyboard while `on` is set and hands
/// each press on, as text or as one of the grammar's named keys. The keyboard is the plain ASCII
/// one with correction, capitalisation, prediction and smart punctuation off: a press is a press,
/// never a word the keyboard thought better of. A hardware keyboard's arrows, Escape, the page
/// keys and the grammar's Control letters arrive as keys. The model checks each again
/// (`AppModel.direct`): nothing but text and the grammar's keys ever leaves.
struct DirectTyping: UIViewRepresentable {
    @Binding var on: Bool
    let dark: Bool
    let send: (Typed) -> Void

    func makeUIView(context: Context) -> Field {
        let v = Field()
        // Nothing to find with VoiceOver: the input line is the way in there.
        v.isAccessibilityElement = false
        return v
    }

    func updateUIView(_ v: Field, context: Context) {
        v.send = send
        v.ended = { if on { on = false } }
        v.keyboardAppearance = dark ? .dark : .light
        if on && !v.isFirstResponder {
            DispatchQueue.main.async { _ = v.becomeFirstResponder() }
        } else if !on && v.isFirstResponder {
            DispatchQueue.main.async { _ = v.resignFirstResponder() }
        }
    }

    final class Field: UIView, UIKeyInput {
        var send: (Typed) -> Void = { _ in }
        var ended: () -> Void = {}

        // UITextInputTraits: the keyboard as a terminal wants it.
        var keyboardType: UIKeyboardType = .asciiCapable
        var keyboardAppearance: UIKeyboardAppearance = .dark
        var returnKeyType: UIReturnKeyType = .default
        var autocorrectionType: UITextAutocorrectionType = .no
        var autocapitalizationType: UITextAutocapitalizationType = .none
        var spellCheckingType: UITextSpellCheckingType = .no
        var smartQuotesType: UITextSmartQuotesType = .no
        var smartDashesType: UITextSmartDashesType = .no
        var smartInsertDeleteType: UITextSmartInsertDeleteType = .no
        var inlinePredictionType: UITextInlinePredictionType = .no

        override var canBecomeFirstResponder: Bool { true }

        override func resignFirstResponder() -> Bool {
            let done = super.resignFirstResponder()
            if done { ended() }
            return done
        }

        /// Always: Backspace is a key for the pane, whatever this view holds (nothing).
        var hasText: Bool { true }
        func insertText(_ text: String) { send(.text(text)) }
        func deleteBackward() { send(.key("BSpace")) }

        /// A hardware keyboard's keys that are no text.
        private static let named: [UIKeyboardHIDUsage: String] = [
            .keyboardUpArrow: "Up", .keyboardDownArrow: "Down", .keyboardLeftArrow: "Left", .keyboardRightArrow: "Right",
            .keyboardEscape: "Escape", .keyboardPageUp: "PageUp", .keyboardPageDown: "PageDown",
            .keyboardHome: "Home", .keyboardEnd: "End", .keyboardDeleteForward: "Delete",
        ]

        override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
            var rest = Set<UIPress>()
            for press in presses {
                guard let key = press.key else { rest.insert(press); continue }
                if key.modifierFlags.contains(.shift), key.keyCode == .keyboardTab {
                    send(.key("BTab"))
                } else if let name = Field.named[key.keyCode], key.modifierFlags.intersection([.command, .control, .alternate]).isEmpty {
                    send(.key(name))
                } else if key.modifierFlags.contains(.control), !key.modifierFlags.contains(.command),
                          let ch = key.charactersIgnoringModifiers.lowercased().first, ch.isLetter, ch.isASCII {
                    // `C-c` and its kind; the model drops one outside the host's grammar.
                    send(.key("C-\(ch)"))
                } else {
                    rest.insert(press)
                }
            }
            if !rest.isEmpty { super.pressesBegan(rest, with: event) }
        }
    }
}

/// Puts the keyboard away on a swipe down anywhere in the window. Added once to the window that
/// holds it; it never takes the touch from what is under it (a list still scrolls, a pane's rows
/// still scroll back).
@MainActor
final class SwipeDownToDismiss: NSObject, UIGestureRecognizerDelegate {
    static let shared = SwipeDownToDismiss()
    private weak var window: UIWindow?

    func attach(to w: UIWindow) {
        guard window !== w else { return }
        window = w
        let swipe = UISwipeGestureRecognizer(target: self, action: #selector(swiped))
        swipe.direction = .down
        swipe.cancelsTouchesInView = false
        swipe.delaysTouchesBegan = false
        swipe.delaysTouchesEnded = false
        swipe.delegate = self
        swipe.name = "muxway.swipeDownToDismiss"
        w.addGestureRecognizer(swipe)
    }

    @objc private func swiped() { SoftKeyboard.dismiss() }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
}
