import XCTest
@testable import MuxwayProtocol

final class KeyboardTests: XCTestCase {
    /// What a run of taps gave: what was sent, or that the tap was refused.
    private enum Got: Equatable {
        case sent(Keyboard.Send)
        case refused
    }

    private func text(_ s: String) -> Got { .sent(.text(text: s)) }
    private func key(_ s: String) -> Got { .sent(.key(name: s)) }

    private func cap(_ label: String) -> Keyboard.Act {
        Keyboard.caps.first { $0.label == label }!.act
    }

    private func pad(_ label: String) -> Keyboard.Act {
        Keyboard.caps.first { if case .kp = $0.act { return $0.label == label } else { return false } }!.act
    }

    private func run(_ acts: [Keyboard.Act], grammar: Bool = true, start: Keyboard.State = Keyboard.State()) -> [Got] {
        var s = start
        var out: [Got] = []
        for a in acts {
            let r = Keyboard.press(a, s: s, grammar: grammar)
            if let send = r.send { out.append(.sent(send)) }
            if r.refuse != nil { out.append(.refused) }
            s = r.state
        }
        return out
    }

    func testTypesCharactersShiftedByShiftAndLettersByCaps() {
        XCTAssertEqual([text("a"), text("A"), text("1"), text("!")], run([cap("A"), cap("⇧ Shift"), cap("A"), cap("1"), cap("⇧ Shift"), cap("1")]))
        XCTAssertEqual([text("A"), text("1")], run([cap("Caps"), cap("A"), cap("1")]))
    }

    func testSendsChordsInTheGrammarsOrderAndLetsGoAfterOneKey() {
        XCTAssertEqual(
            [key("C-M-Delete"), key("Delete"), key("S-Up"), key("C-a")],
            run([cap("Alt"), cap("Ctrl"), cap("Del"), cap("Del"), cap("⇧ Shift"), cap("↑"), cap("Ctrl"), cap("A")])
        )
        let locked = Keyboard.State(mods: Dictionary(uniqueKeysWithValues: Keyboard.Mod.allCases.map { ($0, $0 == .c ? Keyboard.Latch.lock : .off) }))
        XCTAssertEqual([key("C-a"), key("C-e")], run([cap("A"), cap("E")], start: locked))
    }

    func testFunctionKeysKeypadAndCommandKeys() {
        XCTAssertEqual([key("S-F1"), key("S-F12"), key("BTab")], run([cap("F13"), cap("F24"), cap("⇧ Shift"), cap("Tab ⇥")]))
        XCTAssertEqual([key("KP7"), key("Home"), key("KPEnter")], run([pad("7"), cap("Num"), pad("7"), pad("Ent")]))
        XCTAssertEqual([key("C-c"), key("BTab")], run([cap("Attn"), cap("Back")]))
    }

    func testRefusesCtrlWithSemicolonAndNewNamesOnAnOlderHost() {
        XCTAssertEqual([.refused], run([cap("Ctrl"), cap(";")]))
        XCTAssertEqual([key("C-c"), .refused, .refused], run([cap("Ctrl"), cap("C"), cap("Alt"), cap("X"), cap("F13")], grammar: false))
    }

    func testEveryKeySentIsInTheGrammar() {
        for c in Keyboard.caps {
            for mods in [[], ["Ctrl"], ["Alt"], ["⇧ Shift"], ["Ctrl", "Alt"]] {
                for got in run(mods.map { cap($0) } + [c.act]) {
                    if case .sent(.key(let name)) = got { XCTAssertTrue(Input.isKey(name), "\(c.label) with \(mods): \(name)") }
                }
            }
        }
    }

    func testNoTwoCapsShareAPlace() {
        struct Place: Hashable {
            let x: Double
            let y: Double
        }
        var taken = Set<Place>()
        for c in Keyboard.caps {
            XCTAssertTrue(c.x + c.w <= Keyboard.width && c.y + c.h <= Keyboard.height)
            var x = c.x
            while x < c.x + c.w {
                var y = c.y
                while y < c.y + c.h {
                    XCTAssertTrue(taken.insert(Place(x: x, y: y)).inserted, "\(c.label) at \(x),\(y)")
                    y += 0.5
                }
                x += 0.25
            }
        }
        XCTAssertTrue(Keyboard.caps.count > 110)
    }
}
