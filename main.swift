import Cocoa
import ServiceManagement
import WebKit

enum Failure: Error { case message(String) }
typealias Object = [String: Any]
let resources = Bundle.main.resourceURL!
let bridge = try! String(contentsOf: resources.appendingPathComponent("Notes.js"), encoding: .utf8)
let jobs = DispatchQueue(label: "NotePeek.Notes")

func request(_ req: Object) throws -> Any {
  let json = try JSONSerialization.data(withJSONObject: req)
  let source = bridge + "\nJSON.stringify(dispatch(" + String(decoding: json, as: UTF8.self) + "))"
  let task = Process()
  let input = Pipe()
  let output = Pipe()
  task.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
  task.arguments = ["-l", "JavaScript", "-"]
  task.standardInput = input
  task.standardOutput = output
  task.standardError = output
  try task.run()
  try input.fileHandleForWriting.write(contentsOf: Data(source.utf8))
  try input.fileHandleForWriting.close()
  let data = output.fileHandleForReading.readDataToEndOfFile()
  task.waitUntilExit()
  guard task.terminationStatus == 0 else {
    let msg = String(decoding: data, as: UTF8.self)
    if msg.contains("-1743") {
      throw Failure.message(
        "Allow NotePeek in System Settings → Privacy & Security → Automation, then retry.")
    }
    throw Failure.message(String(msg.suffix(350)))
  }
  return try JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed)
}

final class App: NSObject, NSApplicationDelegate, WKScriptMessageHandlerWithReply,
  WKNavigationDelegate, NSPopoverDelegate, NSWindowDelegate
{
  let pop = NSPopover()
  let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
  var web: WKWebView!
  var panels: [String: NSWindow] = [:]
  var closing = Set<String>()
  var defaults: UserDefaults { .standard }
  func createWeb() -> WKWebView {
    let cfg = WKWebViewConfiguration()
    cfg.websiteDataStore = .nonPersistent()
    cfg.userContentController.addScriptMessageHandler(self, contentWorld: .page, name: "notes")
    let view = WKWebView(frame: NSRect(x: 0, y: 0, width: 366, height: 390), configuration: cfg)
    view.navigationDelegate = self
    return view
  }
  func notify() {
    web.callAsyncJavaScript(
      "window.setFloating(ids)", arguments: ["ids": Array(panels.keys)], in: nil, in: .page
    ) { _ in }
  }
  func focus(_ win: NSWindow) {
    NSApp.activate(ignoringOtherApps: true)
    win.makeKeyAndOrderFront(nil)
    win.makeFirstResponder(win.contentView)
  }
  func float(_ id: String) {
    if let old = panels[id] {
      focus(old)
      return
    }
    let view = createWeb()
    let w = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 358, height: 365),
      styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false
    )
    w.isReleasedWhenClosed = false
    w.contentMinSize = NSSize(width: 325, height: 245)
    w.title = "NotePeek"
    w.contentView = view
    w.center()
    if !w.setFrameUsingName("NotePeek." + id) {
      let d = CGFloat(panels.count % 6) * 26
      w.setFrameOrigin(NSPoint(x: w.frame.minX + d, y: w.frame.minY - d))
    }
    if w.frame.height < 180 { w.setContentSize(NSSize(width: 358, height: 365)) }
    w.setFrameAutosaveName("NotePeek." + id)
    w.level = (defaults.object(forKey: "pin." + id) as? Bool ?? true) ? .floating : .normal
    panels[id] = w
    w.delegate = self
    let url = resources.appendingPathComponent("index.html")
    view.loadFileURL(url, allowingReadAccessTo: url)
    notify()
    pop.performClose(nil)
    focus(w)
  }
  func windowShouldClose(_ sender: NSWindow) -> Bool {
    if let id = panels.first(where: { $0.value === sender })?.key { dock(id) }
    return false
  }
  func dock(_ id: String) {
    guard let w = panels[id], let v = w.contentView as? WKWebView, closing.insert(id).inserted
    else { return }
    v.callAsyncJavaScript(
      "return !window.flush || await window.flush()", arguments: [:], in: nil, in: .page
    ) { result in
      self.closing.remove(id)
      guard case .success(let ok) = result, ok as? Bool == true else {
        self.focus(w)
        return
      }
      w.delegate = nil
      w.close()
      self.panels[id] = nil
      self.notify()
    }
  }
  var terminating = false, flushed = false
  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    if flushed { return .terminateNow }
    if terminating { return .terminateCancel }
    terminating = true
    let views = [web!] + panels.values.compactMap { $0.contentView as? WKWebView }
    Task { @MainActor in
      for view in views {
        let ok: Bool = await withCheckedContinuation { continuation in
          view.callAsyncJavaScript(
            "return !window.flush || await window.flush()", arguments: [:], in: nil, in: .page
          ) { result in
            continuation.resume(returning: (try? result.get() as? Bool) == true)
          }
        }
        if !ok {
          if view === self.web { self.present() } else if let w = view.window { self.focus(w) }
          self.terminating = false
          return
        }
      }
      self.flushed = true
      sender.terminate(nil)
    }
    return .terminateCancel
  }
  func applyIcon() {
    let name = defaults.dictionary(forKey: "prefs")?["symbol"] as? String ?? "note.text"
    item.button?.image = NSImage(systemSymbolName: name, accessibilityDescription: "NotePeek")
  }
  func updates(_ automatic: Bool) {
    guard
      !automatic
        || (defaults.dictionary(forKey: "prefs")?["updates"] as? Bool == true
          && Date().timeIntervalSince1970 - defaults.double(forKey: "lastCheck") > 86400)
    else { return }
    URLSession.shared.dataTask(
      with: URL(string: "https://api.github.com/repos/norsyn/NotePeek/releases/latest")!
    ) { data, response, _ in
      let version =
        (try? JSONSerialization.jsonObject(with: data ?? Data()) as? Object)?["tag_name"] as? String
      let current = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
      let newer =
        version?.trimmingCharacters(in: CharacterSet(charactersIn: "v")).compare(
          current, options: .numeric) == .orderedDescending
      DispatchQueue.main.async {
        self.defaults.set(Date().timeIntervalSince1970, forKey: "lastCheck")
        guard newer || !automatic else { return }
        let alert = NSAlert()
        alert.messageText =
          newer
          ? "NotePeek update available"
          : (version != nil ? "NotePeek is up to date" : "No release information available")
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "View releases")
        if alert.runModal() == .alertSecondButtonReturn {
          NSWorkspace.shared.open(URL(string: "https://github.com/norsyn/NotePeek/releases")!)
        }
      }
    }.resume()
  }
  var ready = false
  func applicationDidFinishLaunching(_ note: Notification) {

    let edit = NSMenu()
    let menu = NSMenu()
    let parent = menu.addItem(withTitle: "Edit", action: nil, keyEquivalent: "")
    parent.submenu = edit
    for (name, key) in [
      ("Undo", "z"), ("Redo", "Z"), ("Cut", "x"), ("Copy", "c"), ("Paste", "v"),
      ("Select All", "a"),
    ] {
      edit.addItem(
        withTitle: name,
        action: NSSelectorFromString(name == "Select All" ? "selectAll:" : name.lowercased() + ":"),
        keyEquivalent: key)
    }
    NSApp.mainMenu = menu
    // Menu-bar apps do not reliably receive WebKit's standard format key equivalents.
    NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
      guard let self,
        let target = ([self.web!] + self.panels.values.compactMap { $0.contentView as? WKWebView })
          .first(where: { $0.window === event.window }),
        event.modifierFlags.intersection([.command, .control, .option, .shift]) == .command,
        let key = event.charactersIgnoringModifiers?.lowercased(),
        let command = ["b": "bold", "i": "italic", "u": "underline"][key]
      else { return event }
      if !event.isARepeat { target.evaluateJavaScript("window.formatSelection?.('\(command)')") }
      return nil
    }
    web = createWeb()
    updates(true)
    let vc = NSViewController()
    vc.view = web
    pop.contentViewController = vc
    pop.behavior = .transient
    pop.delegate = self
    pop.contentSize = web.frame.size
    let b = item.button!
    applyIcon()
    b.toolTip = "NotePeek"
    b.target = self
    b.action = #selector(toggle)
    b.sendAction(on: [.leftMouseUp, .rightMouseUp])
    let file = resources.appendingPathComponent("index.html")
    web.loadFileURL(file, allowingReadAccessTo: file)
  }
  func webView(
    _ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
    decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
  ) {
    decisionHandler(
      navigationAction.request.url?.absoluteString
        == resources.appendingPathComponent("index.html").absoluteString ? .allow : .cancel)
  }
  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
    if webView !== web {
      if let (id, w) = panels.first(where: { $0.value.contentView === webView }) {
        webView.callAsyncJavaScript(
          "await window.startPanel(id,tone,onTop)",
          arguments: [
            "id": id, "tone": defaults.string(forKey: "tone." + id) ?? "butter",
            "onTop": w.level == .floating,
          ], in: nil, in: .page
        ) { _ in }
      }
      return
    }
    ready = true
    if CommandLine.arguments.contains("--show") || pop.isShown { present() }
    if CommandLine.arguments.contains("--check") { verify() }
  }
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    present()
    return true
  }
  func present() {
    guard let b = item.button, web != nil else { return }
    NSApp.activate(ignoringOtherApps: true)
    pop.show(relativeTo: b.bounds, of: b, preferredEdge: .minY)
    web.window?.makeKey()
    web.window?.makeFirstResponder(web)
    if ready {
      notify()
      web.evaluateJavaScript("window.appear()")
    }
  }
  func popoverDidClose(_ notification: Notification) {
    web.evaluateJavaScript("window.flush?.() ; void 0")
  }
  @objc func toggle() {
    if NSApp.currentEvent?.type == .rightMouseUp {
      let menu = NSMenu()
      let quit = menu.addItem(
        withTitle: "Quit NotePeek", action: #selector(stop), keyEquivalent: "q")
      quit.target = self
      item.menu = menu
      item.button?.performClick(nil)
      item.menu = nil
    } else if pop.isShown {
      pop.performClose(nil)
    } else {
      present()
    }
  }
  @objc func stop() { web.evaluateJavaScript("window.quitApp()") }
  func userContentController(
    _ controller: WKUserContentController, didReceive message: WKScriptMessage,
    replyHandler reply: @escaping (Any?, String?) -> Void
  ) {
    guard message.frameInfo.isMainFrame, let req = message.body as? Object,
      let op = req["op"] as? String
    else {
      reply(nil, "Invalid action")
      return
    }
    let panel = panels.first(where: { $0.value.contentView === message.webView })
    let id = req["id"] as? String ?? ""
    switch op {
    case "float":
      if !id.isEmpty { float(id) }
      reply(true, nil)
    case "dock":
      dock(id)
      reply(true, nil)
    case "dockAll":
      for key in Array(panels.keys) { dock(key) }
      reply(true, nil)
    case "checkUpdates":
      updates(false)
      reply(true, nil)
    case "pinWindow":
      if let (key, w) = panel, let pin = req["pin"] as? Bool {
        w.level = pin ? .floating : .normal
        defaults.set(pin, forKey: "pin." + key)
      }
      reply(true, nil)
    case "tone":
      if let (key, _) = panel { defaults.set(req["tone"], forKey: "tone." + key) }
      reply(true, nil)
    case "collapse":
      if let (_, w) = panel {
        if w.contentMinSize.height > 100 {
          defaults.set(NSStringFromRect(w.frame), forKey: "expanded." + id)
          w.contentMinSize = NSSize(width: 325, height: 40)
          var f = w.frame
          let h = w.frameRect(forContentRect: NSRect(x: 0, y: 0, width: 335, height: 47)).height
          f.origin.y = f.maxY - h
          f.size.height = h
          w.setFrame(f, display: true, animate: true)
        } else {
          let old = NSRectFromString(defaults.string(forKey: "expanded." + id) ?? "")
          var f = w.frame
          f.origin.y = f.maxY - old.height
          f.size.height = old.height
          w.contentMinSize = NSSize(width: 325, height: 245)
          w.setFrame(f, display: true, animate: true)
        }
      }
      reply(true, nil)

    case "size":
      if panel == nil, let height = req["height"] as? Int {
        let target = NSSize(width: 366, height: CGFloat(min(508, max(160, height))))
        if pop.contentSize != target { pop.contentSize = target }
      }
      reply(true, nil)
    case "prefs": reply(UserDefaults.standard.dictionary(forKey: "prefs") ?? [:], nil)
    case "store":
      UserDefaults.standard.set(req["prefs"], forKey: "prefs")
      applyIcon()
      for v in [web!] + panels.values.compactMap({ $0.contentView as? WKWebView })
      where v !== message.webView {
        v.evaluateJavaScript("window.reloadPrefs?.();void 0")
      }
      reply(true, nil)
    case "quit":
      reply(true, nil)
      NSApp.terminate(nil)
    case "close":
      if panel != nil {
        reply(true, nil)
        return
      }
      reply(true, nil)
      pop.performClose(nil)
    case "login":
      do {
        if let on = req["enabled"] as? Bool {
          if on {
            try SMAppService.mainApp.register()
          } else {
            try SMAppService.mainApp.unregister()
          }
        }
        reply(SMAppService.mainApp.status == .enabled, nil)
      } catch { reply(nil, error.localizedDescription) }
    default:
      jobs.async {
        do {
          let result = try request(req)
          DispatchQueue.main.async { reply(result, nil) }
        } catch Failure.message(let msg) { DispatchQueue.main.async { reply(nil, msg) } } catch {
          DispatchQueue.main.async { reply(nil, error.localizedDescription) }
        }
      }
    }
  }
  func verify(_ attempts: Int = 40) {
    let js = """
      (()=>{if(typeof window.appear!=='function')return 'Missing editor'
      if(document.querySelector('.find')){
          if(!window.folderCheck){
              window.folderCheck='pending'
              window.webkit.messageHandlers.notes.postMessage({op:'folders'}).then(x=>window.folderCheck='OK',e=>window.folderCheck='folder lookup failed')
          }
          if(window.folderCheck==='OK'){if(document.querySelector('.results').innerText.includes('NotePeek TEMP '))return 'Temporary note visible'; return 'OK height='+innerHeight+' content='+document.querySelector('aside').offsetHeight} return window.folderCheck
      }
      return document.querySelector('.notice')?.textContent.startsWith('Opening')?'pending':'Unable to list notes'
      })()
      """
    web.evaluateJavaScript(js) { value, error in
      let status = value as? String ?? "WebKit error"
      if status == "pending" && attempts > 0 {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.verify(attempts - 1) }
      } else {
        try? status.write(
          to: URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(
            "NotePeek-check.txt"), atomically: true, encoding: .utf8)
      }
    }
  }

}
let application = NSApplication.shared
let delegate = App()
application.delegate = delegate
application.run()
