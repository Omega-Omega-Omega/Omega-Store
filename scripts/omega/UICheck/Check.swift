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
        // iPadOS presents floating tab buttons, with no TabBar accessibility element.
        XCTAssertTrue(choose.waitForNonExistence(timeout: 8))
        if app.tabBars.firstMatch.exists {
            XCTAssertTrue(app.tabBars["omega.qa.certificateDeferred"].waitForExistence(timeout: 8))
        } else {
            XCTAssertTrue(app.buttons["omega.feature"].waitForExistence(timeout: 8))
            XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label == 'Today'")).firstMatch.isSelected)
        }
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

#if targetEnvironment(simulator)
    @MainActor func testGuestDestination() {
        continueAfterFailure = false
        let app = XCUIApplication(bundleIdentifier: "com.omega.store.XYZ0123456")
        app.launch()
        defer { app.terminate() }
        let url = URL(string: "omegastore://install?url=https%3A%2F%2Fexample.org%2Fdemo.ipa")!
        app.open(url)
        let guest = app.cells["omega.destination.guest"]
        XCTAssertTrue(guest.waitForExistence(timeout: 12))
        XCTAssertTrue(app.cells["omega.destination.native"].exists)
        let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        picture.name = "Destinations"
        picture.lifetime = .keepAlways
        add(picture)
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(guest.waitForNonExistence(timeout: 8))
        XCTAssertFalse(app.secureTextFields.firstMatch.exists)
    }

    #if OMEGA_UPDATE_REVIEW
    @MainActor func testLocalUpdateReview() {
        continueAfterFailure = false
        let app = XCUIApplication(bundleIdentifier: "com.omega.store.XYZ0123456")
        app.launchArguments.append("--omega-qa-review-update")
        app.launch()
        defer { app.terminate() }
        let renew = app.buttons["omega.renewal"]
        XCTAssertTrue(renew.waitForExistence(timeout: 20))
        if !renew.isHittable { app.swipeUp() }
        renew.tap()
        XCTAssertTrue(app.navigationBars["Review Update"].waitForExistence(timeout: 55))
        XCTAssertTrue(app.staticTexts["Local build from Files"].exists)
        let capture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        capture.name = "UpdateReview"
        capture.lifetime = .keepAlways
        add(capture)
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Review Update"].waitForNonExistence(timeout: 8))
        XCTAssertFalse(app.secureTextFields.firstMatch.exists)
    }
    #endif

    @MainActor func testRenewalSheet() {
        let app = XCUIApplication(bundleIdentifier: "com.omega.store.XYZ0123456")
        continueAfterFailure = false
        app.launch()
        defer { app.terminate() }
        let renewal = app.buttons["omega.renewal"]
        XCTAssertTrue(renewal.waitForExistence(timeout: 15))
        if !renewal.isHittable { app.swipeUp() }
        renewal.tap()
        XCTAssertTrue(app.switches["Renew Automatically"].waitForExistence(timeout: 5))
        let done = app.buttons["Done"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        done.tap()
        XCTAssertTrue(done.waitForNonExistence(timeout: 5))
    }

    // Optional public download. This stops at the host setup screen and
    // discards the copy, without invoking the signing or installation path.
    #if OMEGA_PUBLIC_IPA_TEST
    @MainActor func testPublicGuestPreflight() throws {
        let app = XCUIApplication(bundleIdentifier: "com.omega.store.XYZ0123456")
        continueAfterFailure = false
        app.launch()
        defer { app.terminate() }
        app.open(URL(string: "omegastore://install?url=https%3A%2F%2Fgithub.com%2Futmapp%2FUTM%2Freleases%2Fdownload%2Fv5.0.9-2%2FUTM-Remote.ipa")!)
        let guest = app.cells["omega.destination.guest"]
        XCTAssertTrue(guest.waitForExistence(timeout: 12))
        guest.tap()
        let saved = app.cells["omega.live.continue"]
        XCTAssertTrue(saved.waitForExistence(timeout: 120))
        XCTAssertTrue(app.staticTexts["Get LiveContainer"].exists)
        let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        picture.name = "Guest"
        picture.lifetime = .keepAlways
        add(picture)
        app.cells["omega.live.discard"].tap()
        XCTAssertTrue(saved.waitForNonExistence(timeout: 8))
        XCTAssertFalse(app.secureTextFields.firstMatch.exists)
    }
    #endif
#endif

    @MainActor func testStore() {
        let app = XCUIApplication(bundleIdentifier: "com.omega.store.XYZ0123456")
        continueAfterFailure = false
        app.launchArguments.append("--omega-qa-signin-failure")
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
            if !button.isHittable && button.frame.minY > app.frame.midY { app.swipeUp() }
            button.tap()
        }
        let tabs = app.tabBars.firstMatch
        XCTAssertTrue(app.buttons["omega.feature"].waitForExistence(timeout: 20))
        func tab(_ title: String) -> XCUIElement {
            if tabs.exists { return tabs.buttons[title] }
            return app.buttons.matching(NSPredicate(format: "label == %@", title)).firstMatch
        }
        shot("Today")
        tap(app.buttons["omega.feature"])
        XCTAssertTrue(app.staticTexts["What’s New"].waitForExistence(timeout: 4))
        shot("Product")
        tap(app.buttons["omega.get"])
        XCTAssertTrue(app.navigationBars["Set up Omega Store"].waitForExistence(timeout: 5))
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
        if !app.buttons["omega.signin"].isHittable { app.swipeDown() }
        tap(app.buttons["omega.signin"])
        XCTAssertTrue(app.secureTextFields.firstMatch.waitForExistence(timeout: 6))
        let issue = app.staticTexts["omega.signInError"]
        XCTAssertTrue(issue.waitForExistence(timeout: 5))
        XCTAssertTrue(issue.label.contains("still pending"))
        XCTAssertFalse(issue.label.contains("mock-response"))
        shot("SignIn")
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
        tap(tab("Today"))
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
            tap(tab(title))
            shot(title)
            XCTAssertTrue(tab(title).isSelected)
            if title == "Sources" {
                let entry = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "Omega Apps")).firstMatch
                XCTAssertTrue(entry.waitForExistence(timeout: 5))
            }
            if title == "My Apps" {
                tap(app.buttons["omega.connection"])
                XCTAssertTrue(app.navigationBars["Set up Omega Store"].waitForExistence(timeout: 5))
                tap(app.buttons["Done"])
                XCTAssertTrue(app.navigationBars["Set up Omega Store"].waitForNonExistence(timeout: 5))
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
                // Regular-width iPadOS can collapse UISearchController into a toolbar item.
                XCTAssertTrue(app.searchFields.firstMatch.exists || app.buttons["Search"].firstMatch.exists)
                XCTAssertTrue(app.buttons["omega.browse.locsim"].exists)
                XCTAssertTrue(app.buttons["omega.browse.store"].exists)
            }
        }
    }
}
