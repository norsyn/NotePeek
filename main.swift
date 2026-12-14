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
  WKNavigationDelegate, NSPopoverDelegate
{
  let pop = NSPopover()
  let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
  var web: WKWebView!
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
      guard let self, self.pop.isShown, event.window == self.web.window,
        event.modifierFlags.intersection([.command,.control,.option,.shift]) == .command,
        let key = event.charactersIgnoringModifiers?.lowercased(),
        let command = ["b":"bold","i":"italic","u":"underline"][key] else { return event }
      if !event.isARepeat {self.web.evaluateJavaScript("window.formatSelection?.('\(command)')")}
      return nil
    }
    let cfg = WKWebViewConfiguration()
    cfg.websiteDataStore = .nonPersistent()
    cfg.userContentController.addScriptMessageHandler(self, contentWorld: .page, name: "notes")
    web = WKWebView(frame: NSRect(x: 0, y: 0, width: 366, height: 390), configuration: cfg)
    web.navigationDelegate = self
    let vc = NSViewController()
    vc.view = web
    pop.contentViewController = vc
    pop.behavior = .transient
    pop.delegate = self
    pop.contentSize = web.frame.size
    let b = item.button!
    b.image = NSImage(systemSymbolName: "note.text", accessibilityDescription: "NotePeek")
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
    if ready { web.evaluateJavaScript("window.appear()") }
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
    switch op {
    case "size":
      if let height = req["height"] as? Int {
        let target = NSSize(width: 366, height: CGFloat(min(508, max(160, height))))
        if pop.contentSize != target { pop.contentSize = target }
      }
      reply(true, nil)
    case "prefs": reply(UserDefaults.standard.dictionary(forKey: "prefs") ?? [:], nil)
    case "store":
      UserDefaults.standard.set(req["prefs"], forKey: "prefs")
      reply(true, nil)
    case "quit":
      reply(true, nil)
      NSApp.terminate(nil)
    case "close":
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
