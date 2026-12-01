import XCTest

// Acceptance flows: each test operates the app the way a person does and asserts what they would
// see. The AC_ id in a test name ties it to a condition written before the code changed
// (.ui-gate/intent.json: 做＿＿ / 應該出現＿＿ / 出現＿＿就是壞了). .ui-gate.json › ios.features maps
// app files to these classes, so a change to a file runs its flows.
// Data: the Debug fixture (`-ui_gate_fixture sample`): Claude Code, Codex and Cursor have sample
// rows; Google Antigravity is not set up.

final class NavigationFlows: UIGateTestCase {
    /// AC-I1 做：打開 App → 應該出現：額度頁的服務列 → 白畫面、只有轉圈或閃退就是壞了
    func test_AC_I1_launchShowsQuotaRows() {
        launch()
        XCTAssertTrue(app.buttons["Claude Code，詳細內容"].waitForExistence(timeout: 12), "額度 rows did not appear within 12 s")
        XCTAssertTrue(app.navigationBars["額度"].exists, "first page is not 額度")
        app.buttons["更新"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Claude Code，詳細內容"].waitForExistence(timeout: 10), "額度 rows disappeared after 更新")
    }

    /// AC-I4 做：依序點四個分頁 → 應該出現：每頁自己的標題 → 點了畫面不變就是壞了
    func test_AC_I4_everyTabOpensItsPage() {
        launch()
        for (tab, title) in [("分析", "用量分析"), ("模型與費用", "模型與費用"), ("設定", "設定"), ("額度", "額度")] {
            openTab(tab)
            XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 10), "tab \(tab) did not open \(title)")
        }
    }
}

final class QuotaFlows: UIGateTestCase {
    /// AC-I2 做：點 Claude Code 圖示，再按返回 → 應該出現：Claude Code 詳細頁，返回後回到額度列表 → 沒反應或回不去就是壞了
    func test_AC_I2_detailAndBack() {
        launch()
        app.buttons["Claude Code，詳細內容"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Claude Code"].waitForExistence(timeout: 10), "detail page did not open")
        check("detail")
        goBack()
        XCTAssertTrue(app.navigationBars["額度"].waitForExistence(timeout: 10), "back did not return to 額度")
        XCTAssertTrue(app.buttons["Codex，詳細內容"].waitForExistence(timeout: 5), "額度 list is not shown after back")
    }

    /// AC-I5 做：點 重置（禮物）按鈕，看完按 完成 → 應該出現：「免費重置與重置時間」，按完成後關閉 → 沒打開或關不掉就是壞了
    func test_AC_I5_resetsSheetOpensAndCloses() {
        launch()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "免費重置")).firstMatch.tap()
        let title = app.navigationBars["免費重置與重置時間"]
        XCTAssertTrue(title.waitForExistence(timeout: 10), "resets sheet did not open")
        app.buttons["完成"].firstMatch.tap()
        XCTAssertTrue(title.waitForNonExistence(timeout: 10), "完成 did not close the resets sheet")
    }

    /// AC-I6 做：點 告警 → 應該出現：按鈕變「顯示全部服務」，只剩剩餘 ≤ 20 % 的服務；再點恢復全部 → 沒變化就是壞了
    func test_AC_I6_alertsFilterAndBack() {
        launch()
        app.buttons["只看告警"].firstMatch.tap()
        XCTAssertTrue(app.buttons["顯示全部服務"].waitForExistence(timeout: 5), "告警 did not switch to 顯示全部服務")
        XCTAssertTrue(app.buttons["Codex，詳細內容"].waitForNonExistence(timeout: 5), "Codex (65 % left) is still listed under 只看告警")
        XCTAssertTrue(app.buttons["Cursor，詳細內容"].exists, "Cursor (0 % left) is missing under 只看告警")
        app.buttons["顯示全部服務"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Codex，詳細內容"].waitForExistence(timeout: 5), "顯示全部服務 did not bring Codex back")
    }
}

final class SettingsFlows: UIGateTestCase {
    /// AC-I3 做：設定 › 更新 › 點「觸覺回饋」開關，關掉 App 再打開 → 應該出現：開關改變，重開後保持 → 開關不動或重開後恢復就是壞了
    func test_AC_I3_hapticsSwitchFlipsAndPersists() {
        launch()
        let toggle = openRefreshSettings()
        let before = toggle.value as? String
        flip(toggle)
        let after = toggle.value as? String
        XCTAssertNotEqual(after, before, "觸覺回饋 did not change when tapped")
        relaunch()
        let again = openRefreshSettings()
        XCTAssertEqual(again.value as? String, after, "觸覺回饋 went back to \(before ?? "?") after reopening the app")
        flip(again) // leave the setting as it was
    }

    /// AC-I8 做：設定頁點 更新／通知／勿擾／版本，再按 設定 返回 → 應該出現：各自的頁面，返回設定 → 沒反應或回不去就是壞了
    func test_AC_I8_settingsPagesOpenAndReturn() {
        launch()
        openTab("設定")
        for page in ["更新", "通知", "勿擾", "版本"] {
            XCTAssertTrue(app.navigationBars["設定"].waitForExistence(timeout: 10), "not on 設定 before \(page)")
            app.buttons[page].firstMatch.tap()
            XCTAssertTrue(app.navigationBars[page].waitForExistence(timeout: 10), "設定 › \(page) did not open")
            app.navigationBars.buttons["設定"].firstMatch.tap()
        }
        XCTAssertTrue(app.navigationBars["設定"].waitForExistence(timeout: 10), "did not return to 設定")
    }

    private func openRefreshSettings() -> XCUIElement {
        openTab("設定")
        XCTAssertTrue(app.navigationBars["設定"].waitForExistence(timeout: 10), "設定 did not open")
        app.buttons["更新"].firstMatch.tap()
        let toggle = app.switches["觸覺回饋"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 10), "設定 › 更新 did not open")
        return toggle
    }

    /// Tap the switch itself (right end of the row), not the row's label.
    private func flip(_ toggle: XCUIElement) {
        let before = toggle.value as? String
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        let changed = NSPredicate { _, _ in (toggle.value as? String) != before }
        _ = XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: changed, object: nil)], timeout: 5)
    }
}

final class SignInFlows: UIGateTestCase {
    /// AC-I7 做：點未設定的 Google Antigravity 圖示，再按 取消 → 應該出現：「Antigravity 轉送」設定頁，取消後關閉 → 沒反應或關不掉就是壞了
    func test_AC_I7_signInSheetOpensAndCloses() {
        launch()
        app.buttons["Google Antigravity，登入"].firstMatch.tap()
        let title = app.navigationBars["Antigravity 轉送"]
        XCTAssertTrue(title.waitForExistence(timeout: 10), "Antigravity sign-in sheet did not open")
        check("signin-sheet", modal: true)
        app.buttons["取消"].firstMatch.tap()
        XCTAssertTrue(title.waitForNonExistence(timeout: 10), "取消 did not close the sheet")
    }
}
