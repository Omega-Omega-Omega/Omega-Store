import XCTest

final class OmegaCheck: XCTestCase {
#if targetEnvironment(simulator)
    @MainActor func testCertificateLimitRecovery() {
        let app = XCUIApplication(bundleIdentifier: "com.omega.store.XYZ0123456")
        continueAfterFailure = false
        app.launchArguments.append("--omega-qa-certificate-limit")
        app.launch()
        defer { app.terminate() }

        let choose = app.buttons["omega.chooseIdentity"]
        XCTAssertTrue(choose.waitForExistence(timeout: 20))
        XCTAssertTrue(choose.label.contains("Choose .p12 File"))
        XCTAssertTrue(choose.isEnabled)
        let unsafeAction = NSPredicate(format: "label CONTAINS[c] 'retry' OR label CONTAINS[c] 'try again' OR label CONTAINS[c] 'revok' OR label CONTAINS[c] 'create certificate'")
        XCTAssertFalse(app.buttons.matching(unsafeAction).firstMatch.exists)
        let later = app.buttons["omega.deferIdentity"]
        XCTAssertTrue(later.waitForExistence(timeout: 5))
        XCTAssertEqual(later.label, "Not Now")
        later.tap()
        XCTAssertTrue(app.tabBars["omega.qa.certificateDeferred"].waitForExistence(timeout: 8))
        XCTAssertFalse(choose.exists)
        XCTAssertFalse(app.alerts.firstMatch.exists)
    }
#endif

    @MainActor func testColdIPA() {
        let app = XCUIApplication(bundleIdentifier: "com.omega.store.XYZ0123456")
        continueAfterFailure = false
        if app.state != .notRunning { app.terminate() }
        app.open(URL(string:"omegastore://install?url=http%3A%2F%2F127.0.0.1%3A44929%2Fnone.ipa")!)
        let alert = app.alerts["Install App"]
        XCTAssertTrue(alert.waitForExistence(timeout: 18))
        XCTAssertTrue(alert.buttons["Install"].exists)
        alert.buttons["Cancel"].tap()
        XCTAssertFalse(alert.exists)
    }

    @MainActor func testStore() {
        let app = XCUIApplication(bundleIdentifier: "com.omega.store.XYZ0123456")
        continueAfterFailure = false
        app.launch()
        func shot(_ name: String) {
            Thread.sleep(forTimeInterval: 0.7)
            let capture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            capture.name = name
            capture.lifetime = .keepAlways
            add(capture)
        }
        func tap(_ button: XCUIElement) {
            XCTAssertTrue(button.waitForExistence(timeout: 12))
            button.tap()
        }
        let tabs = app.tabBars.firstMatch
        XCTAssertTrue(tabs.waitForExistence(timeout: 20))
        shot("Today")
        tap(app.buttons["omega.feature"])
        XCTAssertTrue(app.staticTexts["What’s New"].waitForExistence(timeout: 4))
        shot("Product")
        tap(app.buttons["omega.get"])
        XCTAssertTrue(app.staticTexts["Set up Omega Store"].waitForExistence(timeout: 5))
        shot("Setup")
        // SwiftUI creates the lower Setup rows only after they scroll into view.
        let loader = app.buttons["Use Loader Verification…"]
        for _ in 0..<3 {
            if loader.exists && loader.isHittable { break }
            app.swipeUp(velocity: .slow)
        }
        tap(loader)
        let consent = app.alerts["Use Loader verification?"]
        XCTAssertTrue(consent.waitForExistence(timeout: 4))
        XCTAssertTrue(consent.buttons["Use Service"].exists)
        shot("LoaderConsent")
        tap(consent.buttons["Cancel"])
        XCTAssertTrue(consent.waitForNonExistence(timeout: 4))
        XCTAssertTrue(loader.exists)
        tap(app.buttons["omega.signin"])
        XCTAssertTrue(app.secureTextFields.firstMatch.waitForExistence(timeout: 6))
        tap(app.buttons["Close"])
        XCTAssertTrue(app.buttons["omega.signin"].waitForExistence(timeout: 5))
        tap(app.buttons["Done"])
        tap(app.navigationBars.buttons.element(boundBy: 0))
        tap(app.buttons["omega.importIPA"])
        XCTAssertTrue(app.buttons["Choose from Files"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["Install from URL"].exists)
        shot("Import")
        tap(app.buttons["Install from URL"])
        XCTAssertTrue(app.alerts.textFields.firstMatch.waitForExistence(timeout: 5))
        tap(app.alerts.buttons["Cancel"])
        tap(tabs.buttons["Today"])
        tap(app.buttons["omega.liveContainer"])
        XCTAssertTrue(app.staticTexts["Get LiveContainer"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Install on This Device"].exists)
        shot("LiveContainer")
        tap(app.buttons["Done"])
        tap(app.buttons["omega.addSource"])
        Thread.sleep(forTimeInterval: 1)
        shot("AddSource")
        XCTAssertTrue(app.textFields.firstMatch.exists || app.searchFields.firstMatch.exists || app.buttons["Add"].exists)
        if app.buttons["Cancel"].exists { app.buttons["Cancel"].firstMatch.tap() }
        else if app.buttons["Done"].exists { app.buttons["Done"].firstMatch.tap() }
        else if app.buttons["Close"].exists { app.buttons["Close"].firstMatch.tap() }
        else { app.terminate(); app.launch() }
        for title in ["Sources", "Browse", "My Apps", "Settings", "Today"] {
            tap(tabs.buttons[title])
            shot(title)
            XCTAssertTrue(tabs.buttons[title].isSelected)
            if title == "Sources" {
                let entry = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "Omega Apps")).firstMatch
                XCTAssertTrue(entry.waitForExistence(timeout: 5))
            }
            if title == "Settings" {
                tap(app.buttons["Renewal & Updates"])
                XCTAssertTrue(app.switches["Renew Automatically"].waitForExistence(timeout: 5))
                shot("Renewal")
                tap(app.navigationBars.buttons.element(boundBy: 0))
                tap(app.buttons["App Signing & Entitlements"])
                XCTAssertTrue(app.buttons["Set Up Signing"].waitForExistence(timeout: 5))
                shot("Signing")
                tap(app.navigationBars.buttons.element(boundBy: 0))
            }
            if title == "Browse" {
                XCTAssertTrue(app.searchFields.firstMatch.exists)
                XCTAssertTrue(app.buttons["omega.browse.locsim"].exists)
                XCTAssertTrue(app.buttons["omega.browse.store"].exists)
            }
        }
    }
}
