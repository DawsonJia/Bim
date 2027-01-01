import AppKit
import Testing
@testable import BimEngine
@testable import bim

@Suite struct HintPanelTests {
    private let screen = NSRect(x: 0, y: 0, width: 1000, height: 800)
    private let size = NSSize(width: 300, height: 40)

    @Test func sitsBelowTheCaret() {
        let frame = HintPanel.frame(for: size, below: NSRect(x: 100, y: 500, width: 1, height: 20), in: screen)
        #expect(frame.maxY < 500)
        #expect(frame.minX == 100)
    }

    @Test func movesAboveTheCaretAtTheBottom() {
        let frame = HintPanel.frame(for: size, below: NSRect(x: 100, y: 10, width: 1, height: 20), in: screen)
        #expect(frame.minY > 30)
    }

    @Test(arguments: [NSPoint(x: 990, y: 500), NSPoint(x: -50, y: 0), NSPoint(x: 5000, y: 5000)])
    func staysOnScreen(caret: NSPoint) {
        let frame = HintPanel.frame(for: size, below: NSRect(origin: caret, size: .zero), in: screen)
        #expect(screen.contains(frame))
    }

    @Test func theLongestLookupFitsOnASmallScreen() {
        let table = InputControllerTests.preferences().table
        let view = HintView()
        view.content = .hint(.lookup("yi", table.entries(readAs: "yi")))
        #expect(view.fittingSize.width <= 640)
        #expect(view.fittingSize.height > 100)
        #expect(view.fittingSize.height < 400)
    }

    @Test func lookupShowsTheQueryEvenBeforeItMatches() {
        let view = HintView()
        view.content = .hint(.lookup("zh", []))
        #expect(view.accessibilityLabel()?.contains("zh") == true)
        #expect(view.fittingSize.height > 20)
        view.content = .hint(.lookup(String(repeating: "w", count: 100), []))
        #expect(view.fittingSize.width <= 640)
    }
}
