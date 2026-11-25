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

        // At rest, a tap on the poster nearest the middle opens its card.
        sleep(2)
        let center = CGPoint(x: space.frame.midX, y: space.frame.midY)
        let posters = space.buttons.allElementsBoundByIndex.filter { space.frame.contains($0.frame) }
        let nearest = try XCTUnwrap(posters.min { hypot($0.frame.midX - center.x, $0.frame.midY - center.y) < hypot($1.frame.midX - center.x, $1.frame.midY - center.y) })
        nearest.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)).tap()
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

    // MARK: Adding, as on the web

    /// The button on the trailer now on screen whose label starts so.
    private func onScreenButton(_ app: XCUIApplication, _ prefix: String) -> XCUIElement? {
        let screen = app.windows.firstMatch.frame
        let matches = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).allElementsBoundByIndex
        return matches.first { screen.contains(CGPoint(x: $0.frame.midX, y: $0.frame.midY)) }
    }

    /// A menu's item, not a tab or chip of the same name behind it.
    private func menuItem(_ app: XCUIApplication, _ label: String) -> XCUIElement {
        app.collectionViews.buttons[label].firstMatch
    }

    func testPreviewsUpNextSavesThenShowsTheShelf() throws {
        let app = launch(["-slateTab", "previews"])
        XCTAssertTrue(app.descendants(matching: .any)["previews.trailer"].waitForExistence(timeout: 20))
        sleep(2)
        let save = try XCTUnwrap(onScreenButton(app, "Save "), "Up Next on screen")
        save.tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Adding'")).firstMatch.waitForExistence(timeout: 1), "no Adding… state")
        screenshot(app, "previews-adding")
        let toast = app.descendants(matching: .any).matching(identifier: "slate.toast").firstMatch
        XCTAssertTrue(toast.waitForExistence(timeout: 4), "no toast")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label ENDSWITH 'is in your library'")).firstMatch.exists, "the toast does not say so")
        let shelf = app.buttons["previews.shelf"].firstMatch
        XCTAssertTrue(shelf.waitForExistence(timeout: 2), "the shelf pill did not replace Up Next")
        XCTAssertTrue(shelf.label.contains("is in Up Next"), shelf.label)
        screenshot(app, "previews-saved")
        shelf.tap()
        let watching = menuItem(app, "Watching")
        XCTAssertTrue(watching.waitForExistence(timeout: 2), "the shelves did not open")
        XCTAssertTrue(menuItem(app, "Dropped").exists, "Dropped is missing from the shelves")
        screenshot(app, "previews-shelves")
        watching.tap()
        let moved = app.buttons.matching(NSPredicate(format: "label CONTAINS 'is in Watching'")).firstMatch
        XCTAssertTrue(moved.waitForExistence(timeout: 2), "the shelf did not change")
    }

    func testPreviewsInfoOpensTheCard() throws {
        let app = launch(["-slateTab", "previews"])
        XCTAssertTrue(app.descendants(matching: .any)["previews.trailer"].waitForExistence(timeout: 20))
        sleep(2)
        let info = try XCTUnwrap(onScreenButton(app, "View details for "), "(i) on screen")
        info.tap()
        let close = app.buttons["card.close"]
        XCTAssertTrue(close.waitForExistence(timeout: 3), "(i) did not open the card")
        XCTAssertFalse(app.navigationBars.firstMatch.exists, "(i) opened a page")
        sleep(1)
        screenshot(app, "previews-card")
        close.tap()
        sleep(1)
        XCTAssertFalse(close.exists, "the card did not close")
    }

    func testDiscoverCardAddsToAShelf() throws {
        let app = launch(["-slateTab", "discover"])
        // A poster not yet saved: the second rail's first.
        let posters = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Open '"))
        XCTAssertTrue(posters.firstMatch.waitForExistence(timeout: 20))
        sleep(1)
        posters.firstMatch.tap()
        let add = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Add ' AND label ENDSWITH ' to library'")).firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 3), "no Add to library")
        add.tap()
        let watching = menuItem(app, "Watching")
        XCTAssertTrue(watching.waitForExistence(timeout: 2), "the shelves did not open")
        watching.tap()
        let toast = app.descendants(matching: .any).matching(identifier: "slate.toast").firstMatch
        XCTAssertTrue(toast.waitForExistence(timeout: 4), "no toast")
        sleep(1)
        screenshot(app, "discover-added")
        XCTAssertTrue(app.staticTexts["In Watching"].exists, "the toast does not name the shelf")
        XCTAssertTrue(app.buttons["Remove from library"].waitForExistence(timeout: 2), "the card did not switch to the saved controls")
        // The shelf pill on the card opens every shelf.
        app.buttons["card.shelf"].firstMatch.tap()
        XCTAssertTrue(menuItem(app, "Dropped").waitForExistence(timeout: 2), "the card's shelves did not open")
    }
}
