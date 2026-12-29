import XCTest

final class OpenBaoUITests: XCTestCase {
    private let stubURL = "http://127.0.0.1:8765"
    private let stubToken = "stub-deyao-token"

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        addUIInterruptionMonitor(withDescription: "System Alerts") { alert in
            for label in ["Not Now", "Don’t Save", "Don't Save", "Cancel", "Allow"] {
                let btn = alert.buttons[label]
                if btn.exists {
                    btn.tap()
                    return true
                }
            }
            return false
        }
    }

    private func snap(_ name: String) {
        let shot = XCUIScreen.main.screenshot()
        let att = XCTAttachment(screenshot: shot)
        att.name = name
        att.lifetime = .keepAlways
        add(att)
    }

    func testSettingsWhileHealthIsSlowAndPushRegistrationRetries() {
        let app = XCUIApplication()
        app.launchArguments = [
            "-reset", "-skip-biometrics", "-stub-url", stubURL + "/flaky",
            "-test-token", stubToken, "-simulate-push", "yes"
        ]
        app.launch()
        let settings = app.tabBars.buttons["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        settings.tap()
        let renew = app.buttons["settings-renew-button"]
        XCTAssertTrue(renew.waitForExistence(timeout: 3))
        XCTAssertTrue(renew.isHittable)
        app.tabBars.buttons["Approvals"].tap()
        settings.tap()
        XCTAssertTrue(renew.waitForExistence(timeout: 3))
        let status = app.staticTexts["settings-push-status"]
        let registered = expectation(for: NSPredicate(format: "label CONTAINS %@", "pushes active"), evaluatedWith: status)
        wait(for: [registered], timeout: 12)
    }

    func testFullHybridFlow() {
        let app = XCUIApplication()
        app.launchArguments = ["-reset", "-skip-biometrics", "-stub-url", stubURL]
        app.launch()

        // 1. Sign-in screen
        let oidcBtn = app.buttons["signin-oidc-button"]
        XCTAssertTrue(oidcBtn.waitForExistence(timeout: 8))
        snap("01-signin")

        // Expand token sign-in and authenticate against stub
        app.buttons["signin-token-toggle"].tap()
        let tokenField = app.secureTextFields["signin-token-field"]
        XCTAssertTrue(tokenField.waitForExistence(timeout: 4))
        tokenField.tap()
        tokenField.typeText(stubToken)
        app.buttons["signin-token-submit"].tap()

        // 2. Approvals Inbox (Pending tab)
        let card1 = app.otherElements["approval-card-acc-aws-prod-01"]
        XCTAssertTrue(card1.waitForExistence(timeout: 10), "Expected AWS pending approval card")
        snap("02-approvals-pending")

        // Approve the AWS request
        let approveBtn = app.buttons["approve-button-acc-aws-prod-01"]
        XCTAssertTrue(approveBtn.waitForExistence(timeout: 5))
        approveBtn.tap()
        sleep(1)

        // Deny the Emergency GitHub request with an inline reason
        let denyBtn = app.buttons["deny-button-acc-gh-emerg-02"]
        XCTAssertTrue(denyBtn.waitForExistence(timeout: 5))
        denyBtn.tap()
        let reasonField = app.textFields["deny-reason-field-acc-gh-emerg-02"]
        XCTAssertTrue(reasonField.waitForExistence(timeout: 4))
        reasonField.tap()
        reasonField.typeText("Use standard PR branch instead\n")
        snap("03-approvals-deny-inline")
        app.buttons["confirm-deny-acc-gh-emerg-02"].tap()
        sleep(1)

        // Switch to All Active tab
        let filterSeg = app.segmentedControls["approvals-filter-control"]
        XCTAssertTrue(filterSeg.waitForExistence(timeout: 5))
        filterSeg.buttons.element(boundBy: 1).tap()
        sleep(1)
        snap("04-approvals-all-active")

        // 3. Secrets tab: browse folders, reveal, TOTP, search
        app.tabBars.buttons["Secrets"].tap()
        let openFolder = app.cells["secret-row-open/"]
        XCTAssertTrue(openFolder.waitForExistence(timeout: 15))
        snap("05-secrets-root")

        openFolder.tap()
        let aiSecret = app.cells["secret-row-open/ai-apis"]
        XCTAssertTrue(aiSecret.waitForExistence(timeout: 15))
        aiSecret.tap()

        // Secret detail with TOTP + masked value + reveal + copy
        let revealAllBtn = app.buttons["secret-reveal-all-button"]
        XCTAssertTrue(revealAllBtn.waitForExistence(timeout: 15))
        snap("06-secret-detail-masked")

        revealAllBtn.tap()
        XCTAssertTrue(app.staticTexts["totp-code-TOTP_SECRET"].waitForExistence(timeout: 10))
        snap("07-secret-detail-revealed-totp")

        app.buttons["secret-copy-GEMINI_API_KEY"].tap()
        sleep(1)

        // Back to root and test recursive metadata search
        app.navigationBars.buttons.element(boundBy: 0).tap()
        sleep(1)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        sleep(1)
        let searchField = app.searchFields.firstMatch
        XCTAssertTrue(searchField.waitForExistence(timeout: 10))
        searchField.tap()
        searchField.typeText("apple\n")
        let ascResult = app.cells["secret-row-sensitive/infra/apple-asc"]
        XCTAssertTrue(ascResult.waitForExistence(timeout: 15))
        snap("08-secrets-global-search")

        // 4. Web UI tab: verify shared localStorage token
        app.tabBars.buttons["Web UI"].tap()
        let sharedText = app.webViews.staticTexts.containing(NSPredicate(format: "label CONTAINS[c] %@", "Shared session active")).firstMatch
        XCTAssertTrue(sharedText.waitForExistence(timeout: 25), "Expected WebView to receive shared localStorage token")
        snap("09-web-ui-shared-session")

        // 5. Settings tab: verify cluster status, renew token, sign out
        app.tabBars.buttons["Settings"].tap()
        let renewBtn = app.buttons["settings-renew-button"]
        XCTAssertTrue(renewBtn.waitForExistence(timeout: 15))
        renewBtn.tap()
        sleep(1)
        snap("10-settings")

        // Sign out returns cleanly to Sign-In screen
        let signOutBtn = app.buttons["settings-signout-button"]
        if !signOutBtn.isHittable {
            app.swipeUp()
        }
        if !signOutBtn.isHittable {
            app.swipeUp()
        }
        signOutBtn.tap()
        XCTAssertTrue(app.buttons["signin-oidc-button"].waitForExistence(timeout: 8))
    }
}
