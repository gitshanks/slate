import XCTest

/// Real touches on the screens that are all gesture: Previews pages one
/// trailer a swipe, Space follows a finger and opens only on a tap at rest,
/// and Discover opens a card. Runs against the app's preview data.
final class GestureTests: XCTestCase {
    private func launch(_ arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-slatePreview", "1", "-slateOnboardingDone", "1"] + arguments
        app.launch()
        return app
    }

    private func screenshot(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let folder = ProcessInfo.processInfo.environment["SLATE_SHOTS"] {
            try? app.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(folder)/\(name).png"))
        }
    }

    /// The trailer wholly on screen, if exactly one is.
    private func visibleTrailer(_ app: XCUIApplication) -> CGRect? {
        let screen = app.windows.firstMatch.frame
        let trailers = app.descendants(matching: .any).matching(identifier: "previews.trailer").allElementsBoundByIndex
        var frames: [CGRect] = []
        for trailer in trailers {
            let frame: CGRect = trailer.frame
            let inside = frame.minY >= screen.minY - 1 && frame.maxY <= screen.maxY + 1
            if inside && frame.height > 0 { frames.append(frame) }
        }
        // One trailer can show up as more than one element.
        let distinct = frames.reduce(into: [CGRect]()) { kept, frame in
            if !kept.contains(where: { abs($0.minY - frame.minY) < 2 }) { kept.append(frame) }
        }
        return distinct.count == 1 ? distinct[0] : nil
    }

    func testPreviewsPageOneTrailerASwipe() throws {
        let app = launch(["-slateTab", "previews"])
        XCTAssertTrue(app.descendants(matching: .any)["previews.trailer"].waitForExistence(timeout: 20))
        sleep(2)
        let first = try XCTUnwrap(visibleTrailer(app), "one trailer on screen at the start")
        print("SLATE previews swipe 0 trailer y=\(first.minY) h=\(first.height)")
        screenshot(app, "previews-0")
        let feed = app.descendants(matching: .any)["previews.feed"]
        for swipe in 1...6 {
            // Alternate a quick flick and a slow drag, as fingers do.
            if swipe.isMultiple(of: 2) {
                let from = feed.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
                let to = feed.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25))
                from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0)
            } else {
                feed.swipeUp(velocity: .fast)
            }
            sleep(2)
            let frame = try XCTUnwrap(visibleTrailer(app), "one trailer on screen after swipe \(swipe)")
            print("SLATE previews swipe \(swipe) trailer y=\(frame.minY) h=\(frame.height)")
            screenshot(app, "previews-\(swipe)")
            XCTAssertEqual(frame.minY, first.minY, accuracy: 1, "the trailer sits in the same place after swipe \(swipe)")
        }
    }

    func testSpacePansWithoutOpeningAndOpensOnATapAtRest() throws {
        let app = launch(["-slateShelf", "all", "-slateCount", "120", "-slateView", "space"])
        let space = app.descendants(matching: .any)["Space view"]
        XCTAssertTrue(space.waitForExistence(timeout: 20))
        sleep(3)
        let close = app.buttons["Close title details"]
        let middle = space.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))

        // A drag that starts on a poster pans, and opens nothing.
        middle.press(forDuration: 0.05, thenDragTo: space.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.3)))
        sleep(1)
        XCTAssertFalse(close.exists, "a pan opened a title")
        screenshot(app, "space-after-pan")

        // A flick, then a tap while the wall still glides: the tap catches it.
        middle.press(forDuration: 0.02, thenDragTo: space.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.9)), withVelocity: .fast, thenHoldForDuration: 0)
        middle.tap()
        sleep(1)
        XCTAssertFalse(close.exists, "a tap on a moving wall opened a title")

        // At rest, a tap on the poster in the middle opens its card.
        sleep(1)
        middle.tap()
        XCTAssertTrue(close.waitForExistence(timeout: 3), "a tap at rest did not open the title")
        sleep(1)
        screenshot(app, "space-card")
    }

    func testDiscoverOpensACard() throws {
        let app = launch(["-slateTab", "discover"])
        let poster = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Open '")).firstMatch
        XCTAssertTrue(poster.waitForExistence(timeout: 20))
        sleep(1)
        poster.tap()
        XCTAssertTrue(app.buttons["Close title details"].waitForExistence(timeout: 3), "Discover did not open a card")
        sleep(1)
        screenshot(app, "discover-card")
        XCTAssertFalse(app.navigationBars.buttons["Back"].exists, "Discover pushed a page")
    }
}
