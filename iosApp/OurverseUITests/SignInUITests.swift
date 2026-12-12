import XCTest

/// Smoke tests for the signed-out flow. The app runs with `-ui-testing`, which (in Debug only) uses an
/// in-memory session and an unreachable placeholder backend, so these tests need no network or account.
final class SignInUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
    }

    func testSignInScreenShowsFormAndKeepsSubmitDisabledUntilFilled() {
        let email = app.textFields["auth.email"]
        XCTAssertTrue(email.waitForExistence(timeout: 10))
        XCTAssertTrue(app.secureTextFields["auth.password"].exists)
        XCTAssertFalse(app.buttons["auth.submit"].isEnabled, "submit needs both fields")
        XCTAssertTrue(app.staticTexts["Free · No ads · Nothing public"].exists)
    }

    func testInvalidEmailIsRejectedLocally() {
        let email = app.textFields["auth.email"]
        XCTAssertTrue(email.waitForExistence(timeout: 10))
        email.tap()
        email.typeText("not-an-email")
        let password = app.secureTextFields["auth.password"]
        password.tap()
        password.typeText("password123")
        app.buttons["auth.submit"].tap()
        XCTAssertTrue(app.staticTexts["That email doesn't look right."].waitForExistence(timeout: 5))
    }

    func testCreateAccountModeAsksForLongerPassword() {
        XCTAssertTrue(app.textFields["auth.email"].waitForExistence(timeout: 10))
        app.buttons["Create account"].firstMatch.tap()
        XCTAssertTrue(app.secureTextFields["Password (at least 8 characters)"].waitForExistence(timeout: 5))
        let email = app.textFields["auth.email"]
        email.tap()
        email.typeText("someone@example.com")
        let password = app.secureTextFields["auth.password"]
        password.tap()
        password.typeText("short")
        app.buttons["auth.submit"].tap()
        XCTAssertTrue(app.staticTexts["Passwords need at least 8 characters."].waitForExistence(timeout: 5))
    }
}
