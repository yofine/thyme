import XCTest

final class Flows: XCTestCase {
  let app = XCUIApplication()
  func launch(_ mode: String = "blank", reset: Bool = true, season: Int = 0) {
    continueAfterFailure = false
    app.launchArguments = [
      "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN", "-thymeUI", mode, "-season",
      String(season),
    ]
    if reset { app.launchArguments.append("-resetThymeUI") }
    app.launch()
    XCTAssertTrue(app.buttons["设置"].firstMatch.wait(for: \.isHittable, toEqual: true, timeout: 6))
  }
  func snap(_ name: String) {
    Thread.sleep(forTimeInterval: 0.45)
    let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    a.name = name
    a.lifetime = .keepAlways
    add(a)
  }
  func tap(_ id: String) {
    let b = app.buttons[id].firstMatch
    XCTAssertTrue(b.exists || b.waitForExistence(timeout: 3), id)
    b.tap()
  }
  func testWindowChanges() throws {
    try XCTSkipUnless(appDeviceIsLarge, "Requires the dedicated layout host")
    for mode in ["garden", "desk"] {
      app.launchArguments = [
        "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN", "-thymeUI", mode, "-resetThymeUI",
        "-layoutProbe",
      ]
      app.launch()
      if mode == "desk" {
        tap("tab2")
        tap("Wide")
        windowSnap("deskWide")
        tap("Outer")
        windowSnap("deskOuter")
        continue
      }
      windowSnap("chatOuter")
      tap("Wide")
      windowSnap("chatWide")
      tap("tab1")
      windowSnap("plantWide")
      tap("每周三下午留给自己写作。")
      windowSnap("reviewWide")
      tap("Outer")
      windowSnap("reviewOuter")
      XCTAssertTrue(app.buttons["浇灌 thyme"].isHittable)
      tap("Upright")
      windowSnap("reviewPortrait")
      tap("Split")
      windowSnap("reviewSplit")
      tap("浇灌 thyme")
      tap("Wide")
      windowSnap("afterWide")
      XCTAssertTrue(
        app.buttons.containing(NSPredicate(format: "label CONTAINS '每周三下午留给自己写作。'")).firstMatch
          .exists)
      tap("tab0")
      tap("设置")
      windowSnap("settingsWide")
      tap("模型与云电脑")
      windowSnap("configWide")
      tap("Outer")
      windowSnap("configOuter")
      XCTAssertEqual(app.secureTextFields.count, 2)
    }
  }
  private var appDeviceIsLarge: Bool { UIDevice.current.userInterfaceIdiom == .pad }
  func testPhoneResize() throws {
    try XCTSkipIf(appDeviceIsLarge)
    let device = XCUIDevice.shared
    defer { device.orientation = .portrait }
    launch("garden")
    device.orientation = .landscapeLeft
    XCTAssertGreaterThan(app.frame.width, app.frame.height)
    snap("chatLandscape")
    XCTAssertTrue(app.buttons["添加附件"].isHittable)
    tap("tab1")
    tap("每周三下午留给自己写作。")
    snap("reviewLandscape")
    XCTAssertTrue(app.buttons["浇灌 thyme"].isHittable)
    device.orientation = .portrait
    snap("reviewReturned")
    XCTAssertTrue(app.buttons["浇灌 thyme"].wait(for: \.isHittable, toEqual: true, timeout: 3))
    launch("desk")
    tap("tab2")
    device.orientation = .landscapeRight
    snap("deskLandscape")
    XCTAssertTrue(app.buttons["左键"].isHittable)
    let desktop = app.scrollViews["desktopViewport"].firstMatch
    let initialWidth = desktop.frame.width
    tap("全屏")
    snap("fullLandscape")
    XCTAssertGreaterThan(desktop.frame.width, initialWidth)
    tap("全屏")
    device.orientation = .portrait
    XCTAssertTrue(app.buttons["触控板"].wait(for: \.isHittable, toEqual: true, timeout: 3))
  }
  func windowSnap(_ name: String) {
    Thread.sleep(forTimeInterval: 0.5)
    let frame = app.otherElements["viewport"].firstMatch
    XCTAssertTrue(frame.exists)
    let shot = XCTAttachment(screenshot: frame.screenshot())
    shot.name = name
    shot.lifetime = .keepAlways
    add(shot)
  }
  func testReply() {
    launch("chat")
    app.staticTexts["好，那周三就是写作日了。"].press(forDuration: 0.8)
    tap("回复")
    XCTAssertTrue(app.buttons["取消回复"].exists)
    tap("取消回复")
    tap("对话历史")
    Thread.sleep(forTimeInterval: 0.45)
    tap("新对话")
    Thread.sleep(forTimeInterval: 0.45)
    tap("对话历史")
    app.buttons.containing(NSPredicate(format: "label CONTAINS '周三写作'")).firstMatch.tap()
    XCTAssertTrue(app.staticTexts["好，那周三就是写作日了。"].exists)
  }
  func testReadingEarlierMessages() {
    continueAfterFailure = false
    app.launchArguments = [
      "-AppleLanguages", "(zh-Hans)", "-thymeUI", "blank", "-resetThymeUI", "-replayStream",
      "-longReply",
    ]
    app.launch()
    XCTAssertTrue(app.buttons["停止所有任务"].waitForExistence(timeout: 5))
    Thread.sleep(forTimeInterval: 3.8)
    snap("following")
    app.swipeDown()
    let latest = app.buttons["最新消息"]
    XCTAssertTrue(latest.waitForExistence(timeout: 3))
    XCTAssertTrue(app.buttons["发送"].waitForExistence(timeout: 7))
    snap("paused")
    XCTAssertTrue(latest.isHittable)
    latest.tap()
    snap("jumped")
    XCTAssertFalse(latest.exists)
  }
  func testThinkingSurvivesTabs() {
    continueAfterFailure = false
    app.launchArguments = [
      "-AppleLanguages", "(zh-Hans)", "-thymeUI", "blank", "-resetThymeUI",
      "-replayStream", "-holdReply",
    ]
    app.launch()
    let thinking = app.descendants(matching: .any)["思考中"].firstMatch
    XCTAssertTrue(thinking.waitForExistence(timeout: 6))
    for tab in ["tab2", "tab1"] {
      tap(tab)
      tap("tab0")
      XCTAssertTrue(thinking.exists)
    }
    XCTAssertTrue(thinking.waitForNonExistence(timeout: 10))
  }
  func testMarkdownLayout() {
    launch("markup")
    let title = app.staticTexts["每日光照时长"].firstMatch
    XCTAssertTrue(title.waitForExistence(timeout: 3))
    let note = app.staticTexts["备注"].firstMatch
    XCTAssertTrue(note.isHittable)
    XCTAssertGreaterThan(note.frame.minX, title.frame.maxX)
    let spring = app.staticTexts["春季：注意通风"].firstMatch
    let summer = app.staticTexts["夏季：避免暴晒"].firstMatch
    XCTAssertTrue(spring.exists && summer.exists)
    XCTAssertEqual(spring.frame.minX, summer.frame.minX, accuracy: 1)
    XCTAssertLessThan(spring.frame.maxY, summer.frame.minY)
    let wide = app.scrollViews["wideMarkdownTable"].firstMatch
    XCTAssertTrue(wide.isHittable)
    wide.swipeLeft()
    XCTAssertTrue(app.staticTexts["周日"].firstMatch.isHittable)
    let code = app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'func water'")).firstMatch
    let wrapped = code.frame.height
    tap("关闭自动换行")
    XCTAssertLessThan(code.frame.height, wrapped)
    tap("开启自动换行")
    XCTAssertEqual(code.frame.height, wrapped, accuracy: 1)
    XCTAssertTrue(app.buttons["复制代码"].isHittable)
  }
  func testReplyStream() {
    continueAfterFailure = false
    app.launchArguments = [
      "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN", "-thymeUI", "blank", "-resetThymeUI",
      "-replayStream",
    ]
    app.launch()
    let thinking = app.descendants(matching: .any)["思考中"].firstMatch
    XCTAssertTrue(thinking.waitForExistence(timeout: 6))
    snap("thinking")
    XCTAssertTrue(app.buttons["停止所有任务"].exists)
    XCTAssertTrue(thinking.waitForNonExistence(timeout: 4))
    snap("prose")
    Thread.sleep(forTimeInterval: 1.1)
    snap("markdown")
    XCTAssertTrue(app.buttons["发送"].waitForExistence(timeout: 8))
    Thread.sleep(forTimeInterval: 0.42)
    snap("settled")
    let last = app.staticTexts.containing(NSPredicate(format: "label CONTAINS '天气回暖'")).firstMatch
    XCTAssertTrue(last.waitForExistence(timeout: 3))
    XCTAssertTrue(app.buttons["复制代码"].exists)
    last.press(forDuration: 0.65)
    XCTAssertTrue(app.buttons["复制"].waitForExistence(timeout: 2))
  }
  func testVoiceEntryPoints() {
    launch("chat")
    let draft = app.textFields.firstMatch
    draft.tap()
    draft.typeText("保留原稿")
    tap("语音输入")
    XCTAssertTrue(app.alerts["语音功能需要百炼 Token Plan"].waitForExistence(timeout: 3))
    tap("取消")
    XCTAssertEqual(draft.value as? String, "保留原稿")
    app.staticTexts["好，那周三就是写作日了。"].press(forDuration: 0.8)
    tap("朗读")
    tap("去设置")
    XCTAssertTrue(app.secureTextFields["填写百炼密钥"].waitForExistence(timeout: 3))
  }
  func testComposerFocus() {
    launch("chat")
    let field = app.textFields.firstMatch
    let restingY = field.frame.midY
    field.tap()
    field.typeText("草稿")
    snap("focused")
    XCTAssertLessThanOrEqual(field.frame.midY, restingY + 1)
    XCTAssertTrue(app.buttons["添加附件"].isHittable)
  }
  func testDesktopLayout() {
    launch("desk")
    tap("tab2")
    XCTAssertTrue(app.buttons["结束"].exists)
    tap("tab0")
    tap("tab2")
    XCTAssertTrue(app.buttons["结束"].exists)
    XCTAssertFalse(app.staticTexts.containing(NSPredicate(format: "label CONTAINS '秒后'")).firstMatch.exists)
    snap("desktop")
    tap("缩放")
    tap("全屏")
    snap("fullscreen")
    tap("全屏")
    tap("缩放")
    tap("键盘")
    snap("keyboard")
    tap("触控板")
    tap("结束")
    XCTAssertTrue(app.staticTexts["已断开"].waitForExistence(timeout: 3))
    XCTAssertFalse(app.staticTexts.containing(NSPredicate(format: "label CONTAINS '空闲'")).firstMatch.exists)
  }
  func testBranch() {
    launch("branch")
    tap("tab1")
    tap("每周三下午留给自己写作。")
    tap("浇灌 thyme")
    Thread.sleep(forTimeInterval: 1.2)
    snap("branch")
    tap("查看生长记录")
    snap("timeline")
    tap("tab0")
    XCTAssertTrue(app.buttons["对话历史"].exists)
  }
  func testGarden() {
    for (i, key) in ["spring", "summer", "autumn", "winter"].enumerated() {
      launch("garden", season: i)
      tap("tab1")
      snap(key)
    }
    launch("garden")
    tap("tab1")
    tap("每周三下午留给自己写作。")
    snap("confirm")
    tap("浇灌 thyme")
    snap("absorb")
    Thread.sleep(forTimeInterval: 0.8)
    snap("watered")
    app.swipeUp()
    snap("list")
    tap("文件")
    snap("files")
    app.buttons.containing(NSPredicate(format: "label CONTAINS '周三写作提纲.md'")).firstMatch.tap()
    snap("preview")
    tap("完成")
    tap("图片")
    snap("photos")
    tap("生长记录")
    snap("growth")
  }
  func testMature() {
    launch("mature")
    tap("设置")
    tap("外观")
    tap("appIcons")
    snap("unlocked")
    XCTAssertTrue(app.staticTexts["全部图标已解锁"].exists)
    tap("萌芽")
    snap("chosen")
  }
  func testTabs() {
    launch()
    snap("home")
    tap("tab1")
    snap("garden")
    tap("tab2")
    snap("cloud")
    tap("云电脑设置")
    snap("cloudSettings")
    tap("返回")
    tap("tab0")
    tap("对话历史")
    snap("history")
  }
  func testPreferences() {
    launch()
    tap("设置")
    snap("settings")
    tap("模型与云电脑")
    snap("configuration")
    XCTAssertFalse(app.buttons["modelPicker"].exists)
    XCTAssertTrue(app.staticTexts["阿里云百炼"].exists)
    tap("返回")
    tap("外观")
    snap("look")
    tap("appIcons")
    snap("icons")
    XCTAssertTrue(app.staticTexts["当前阶段"].exists)
  }
  func testServices() {
    launch()
    tap("设置")
    tap("连接器")
    snap("services")
    tap("长桥")
    snap("bridge")
    tap("取消")
    tap("GitHub")
    snap("github")
    tap("取消")
    tap("小宇宙")
    snap("podcast")
    let field = app.textFields.firstMatch
    field.tap()
    field.typeText("https://www.xiaoyuzhoufm.com/episode/example")
    tap("添加到对话")
    snap("link")
    XCTAssertTrue(app.buttons["tab0"].waitForExistence(timeout: 3))
    XCTAssertTrue(
      (app.textFields.firstMatch.value as? String)?.contains("xiaoyuzhoufm.com") == true)
  }
  func testWater() {
    launch("chat")
    snap("chat")
    let msg = app.staticTexts["以后每周三下午都留给我写作吧"].firstMatch
    XCTAssertTrue(msg.waitForExistence(timeout: 3))
    msg.press(forDuration: 1.2)
    snap("hold")
    tap("生成记忆气泡")
    tap("以后每周三下午都留给我写作吧")
    snap("review")
    XCTAssertTrue(app.buttons["浇灌 thyme"].isHittable)
    tap("浇灌 thyme")
    Thread.sleep(forTimeInterval: 1.1)
    snap("water")
    launch("chat", reset: false)
    tap("tab1")
    snap("saved")
    let memory = app.buttons.containing(NSPredicate(format: "label CONTAINS '每周三'")).firstMatch
    XCTAssertTrue(memory.waitForExistence(timeout: 3))
    memory.tap()
    snap("detail")
    tap("编辑")
    snap("editMemory")
    tap("完成")
    tap("忘记这条记忆")
    tap("忘记")
    XCTAssertTrue(app.staticTexts["长按对话中的消息，生成记忆气泡"].waitForExistence(timeout: 3))
  }
  func testBailianPreset() {
    launch()
    tap("设置")
    tap("模型与云电脑")
    XCTAssertFalse(app.staticTexts["服务地址"].exists)
    XCTAssertFalse(app.staticTexts["接口协议"].exists)
    XCTAssertEqual(app.textFields.count, 0)
    XCTAssertEqual(app.secureTextFields.count, 2)
    let model = app.buttons["bailianModel"].firstMatch
    XCTAssertTrue(model.label.contains("qwen3.8-flash"))
    let key = app.secureTextFields.element(boundBy: 0)
    key.tap()
    key.typeText("sk-sp-fixture")
    XCTAssertTrue(app.staticTexts["Token Plan"].exists)
    tap("保存")
    tap("模型与云电脑")
    XCTAssertFalse(app.buttons["保存"].isEnabled)
    model.tap()
    snap("models")
    tap("qwen3.8-max")
    tap("保存")
    tap("模型与云电脑")
    XCTAssertTrue(model.label.contains("qwen3.8-max"))
    snap("bailian")
    tap("返回")
    tap("返回")
    tap("tab2")
    XCTAssertTrue(app.buttons["配置云电脑"].exists)
  }
  func testOnlyCloud() {
    launch()
    tap("设置")
    tap("模型与云电脑")
    let cloud = app.secureTextFields.element(boundBy: 1)
    cloud.tap()
    cloud.typeText("localtest")
    tap("保存")
    tap("返回")
    tap("tab2")
    XCTAssertTrue(app.staticTexts["未启动"].exists)
    tap("配置模型")
    XCTAssertFalse(app.buttons["保存"].isEnabled)
    let model = app.secureTextFields.element(boundBy: 0)
    model.tap()
    model.typeText("sk-fixture")
    XCTAssertTrue(app.staticTexts["按量付费"].exists)
    tap("保存")
    XCTAssertTrue(app.buttons["启动云电脑"].exists)
    XCTAssertTrue(app.staticTexts["未启动"].exists)
  }
  func testOfflineSetup() {
    launch()
    tap("设置")
    tap("模型与云电脑")
    let fields = app.secureTextFields
    XCTAssertEqual(fields.count, 2)
    XCTAssertFalse(app.buttons["保存"].isEnabled)
    for i in 0..<2 {
      let field = fields.element(boundBy: i)
      field.tap()
      field.typeText(i == 0 ? "sk-sp-fixture" : "localtest")
    }
    tap("保存")
    snap("configured")
    tap("模型与云电脑")
    snap("editing")
    XCTAssertFalse(app.staticTexts["桌面模板"].exists)
    XCTAssertFalse(app.staticTexts["地域"].exists)
    XCTAssertEqual(app.secureTextFields.count, 2)
    tap("返回")
    tap("返回")
    tap("tab2")
    XCTAssertTrue(app.staticTexts["未启动"].exists)
    XCTAssertTrue(app.buttons["启动云电脑"].exists)
  }
  func testAttachments() {
    launch("chat")
    tap("添加附件")
    snap("attachments")
    tap("周三写作提纲.md")
    snap("picked")
    tap("commitAttachments")
    snap("draft")
    let b = app.buttons["移除附件 周三写作提纲.md"]
    XCTAssertTrue(b.waitForExistence(timeout: 3))
    b.tap()
    XCTAssertFalse(b.exists)
    tap("添加附件")
    tap("云端文件")
    snap("cloudFiles")
    XCTAssertTrue(app.staticTexts["云端文件服务尚未接入"].exists)
  }
}
