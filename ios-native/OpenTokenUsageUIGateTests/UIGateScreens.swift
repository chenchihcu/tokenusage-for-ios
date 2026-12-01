import XCTest

/// Every screen the UI gate judges: layout (G3) in each combo the gate asks for, screenshots (G4)
/// in its visual combos. Screen names must match "screens" in .ui-gate.json › ios.
/// Runs with sample data on (launch arguments come from .ui-gate.json), so no sign-in is needed.
final class UIGateScreens: UIGateTestCase {
    func test_UIGate_screens() throws {
        try forEachCombo { _ in
            openTab("額度")
            check("quotas")

            let detail = app.buttons["Claude Code，詳細內容"].firstMatch
            XCTAssertTrue(detail.waitForExistence(timeout: 10), "額度: the Claude Code row has no detail link")
            detail.tap()
            XCTAssertTrue(app.navigationBars["Claude Code"].waitForExistence(timeout: 10), "detail page did not open")
            check("detail")
            goBack()

            let resets = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "免費重置")).firstMatch
            XCTAssertTrue(resets.waitForExistence(timeout: 10), "額度: no 免費重置 button")
            resets.tap()
            XCTAssertTrue(app.navigationBars["免費重置與重置時間"].waitForExistence(timeout: 10), "resets sheet did not open")
            check("resets-sheet", modal: true)
            app.buttons["完成"].firstMatch.tap()
            XCTAssertTrue(app.navigationBars["免費重置與重置時間"].waitForNonExistence(timeout: 10), "resets sheet did not close")

            app.buttons["Google Antigravity，登入"].firstMatch.tap()
            XCTAssertTrue(app.navigationBars["Antigravity 轉送"].waitForExistence(timeout: 10), "sign-in sheet did not open")
            check("signin-sheet", modal: true)
            app.buttons["取消"].firstMatch.tap()
            XCTAssertTrue(app.navigationBars["Antigravity 轉送"].waitForNonExistence(timeout: 10), "sign-in sheet did not close")

            openTab("分析")
            XCTAssertTrue(app.navigationBars["用量分析"].waitForExistence(timeout: 10), "分析 did not open")
            check("analytics")

            openTab("模型與費用")
            XCTAssertTrue(app.navigationBars["模型與費用"].waitForExistence(timeout: 10), "模型與費用 did not open")
            check("catalog")

            openTab("設定")
            XCTAssertTrue(app.navigationBars["設定"].waitForExistence(timeout: 10), "設定 did not open")
            check("settings")

            app.buttons["更新"].firstMatch.tap()
            XCTAssertTrue(app.switches["觸覺回饋"].waitForExistence(timeout: 10), "設定 › 更新 did not open")
            check("settings-refresh")
            app.navigationBars.buttons["設定"].firstMatch.tap()
            XCTAssertTrue(app.navigationBars["設定"].waitForExistence(timeout: 10), "設定 › 更新 did not close")
        }
    }
}

extension UIGateTestCase {
    /// Select a tab by its title. On iPhone Duo the tabs are a vertical strip inside a toolbar,
    /// not a tab bar, so look in both. Callers assert the page that opens.
    func openTab(_ title: String, file: StaticString = #filePath, line: UInt = #line) {
        let inTabBar = app.tabBars.buttons[title].firstMatch
        let tab = inTabBar.exists ? inTabBar : app.toolbars.buttons[title].firstMatch
        XCTAssertTrue(tab.waitForExistence(timeout: 10), "no tab \(title)", file: file, line: line)
        tab.tap()
    }

    /// The system back button: in the navigation bar, or (iPhone Duo) in the vertical toolbar strip.
    func goBack(file: StaticString = #filePath, line: UInt = #line) {
        let strip = app.buttons["BackButton"].firstMatch
        let back = strip.exists ? strip : app.navigationBars.buttons.element(boundBy: 0)
        XCTAssertTrue(back.waitForExistence(timeout: 5), "no back button", file: file, line: line)
        back.tap()
    }
}
