import AppKit
import WebKit
import UniformTypeIdentifiers

private let markdownExtensions: Set<String> = ["md", "markdown", "mdown", "mkd", "mkdn", "txt"]

/// WKWebView that accepts markdown files dropped from Finder.
final class DropWebView: WKWebView {
    var onDragOverChange: ((Bool) -> Void)?
    var onFileDrop: ((URL) -> Void)?

    override init(frame: CGRect, configuration: WKWebViewConfiguration) {
        super.init(frame: frame, configuration: configuration)
        registerForDraggedTypes([.fileURL])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func droppedURL(_ sender: NSDraggingInfo) -> URL? {
        let pb = sender.draggingPasteboard
        guard let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty else {
            return nil
        }
        if let md = urls.first(where: { markdownExtensions.contains($0.pathExtension.lowercased()) }) {
            return md
        }
        return urls.first
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        if droppedURL(sender) != nil {
            onDragOverChange?(true)
            return .copy
        }
        return super.draggingEntered(sender)
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        if droppedURL(sender) != nil { return .copy }
        return super.draggingUpdated(sender)
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        onDragOverChange?(false)
        super.draggingExited(sender)
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        if droppedURL(sender) != nil { return true }
        return super.prepareForDragOperation(sender)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        onDragOverChange?(false)
        if let url = droppedURL(sender) {
            onFileDrop?(url)
            return true
        }
        return super.performDragOperation(sender)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, WKNavigationDelegate, WKScriptMessageHandler, NSWindowDelegate, NSMenuDelegate {

    var window: NSWindow!
    var webView: DropWebView!

    var currentURL: URL?
    var isDirty = false
    var isWebReady = false
    var pendingOpenURL: URL?
    var pendingAfterSave: (() -> Void)?
    var pendingIsTerminate = false

    let recentsKey = "recentPaths"
    let recentsLimit = 12

    // MARK: - Recents (own list, independent of NSDocumentController)

    func noteRecent(_ url: URL) {
        var list = UserDefaults.standard.stringArray(forKey: recentsKey) ?? []
        let path = url.path
        list.removeAll { $0 == path }
        list.insert(path, at: 0)
        if list.count > recentsLimit { list = Array(list.prefix(recentsLimit)) }
        UserDefaults.standard.set(list, forKey: recentsKey)
    }

    func recentPaths() -> [String] {
        let all = UserDefaults.standard.stringArray(forKey: recentsKey) ?? []
        let existing = all.filter { FileManager.default.fileExists(atPath: $0) }
        if existing != all { UserDefaults.standard.set(existing, forKey: recentsKey) }
        return existing
    }

    // MARK: - Lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildMenu()
        buildWindow()
        loadWebUI()

        if let arg = ProcessInfo.processInfo.arguments.dropFirst().first(where: { !$0.hasPrefix("-") }) {
            let url = URL(fileURLWithPath: arg)
            if FileManager.default.fileExists(atPath: url.path) {
                pendingOpenURL = url
            }
        }

        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { window.makeKeyAndOrderFront(nil) }
        return true
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard let url = urls.first else { return }
        if isWebReady {
            if url.standardizedFileURL == currentURL?.standardizedFileURL && !isDirty { return }
            proceedOrAsk { [weak self] in self?.openFile(url) }
        } else {
            pendingOpenURL = url
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard isDirty else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "Kaydedilmemiş değişiklikler var"
        alert.informativeText = "“\(window.title)” kapatılmadan önce değişiklikleri kaydetmek ister misin?"
        alert.addButton(withTitle: "Kaydet")
        alert.addButton(withTitle: "Kaydetme")
        alert.addButton(withTitle: "İptal")
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            pendingIsTerminate = true
            pendingAfterSave = { NSApp.reply(toApplicationShouldTerminate: true) }
            evalJS("window.peach && window.peach.requestSave(false)")
            return .terminateLater
        case .alertSecondButtonReturn:
            return .terminateNow
        default:
            return .terminateCancel
        }
    }

    // MARK: - Window & web view

    func buildWindow() {
        let rect = NSRect(x: 0, y: 0, width: 1180, height: 800)
        window = NSWindow(contentRect: rect, styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "Peach"
        window.minSize = NSSize(width: 760, height: 480)
        window.center()
        window.setFrameAutosaveName("PeachMainWindow")
        window.titlebarSeparatorStyle = .none
        window.tabbingMode = .disallowed
        window.delegate = self

        let config = WKWebViewConfiguration()
        let ucc = WKUserContentController()
        ucc.add(self, name: "native")
        config.userContentController = ucc
        config.preferences.setValue(true, forKey: "allowFileAccessFromFileURLs")
        config.preferences.setValue(true, forKey: "developerExtrasEnabled")
        config.websiteDataStore = .default()

        let wv = DropWebView(frame: rect, configuration: config)
        wv.autoresizingMask = [.width, .height]
        wv.navigationDelegate = self
        wv.allowsBackForwardNavigationGestures = false
        wv.allowsMagnification = false
        wv.onDragOverChange = { [weak self] show in
            self?.evalJS("window.peach && window.peach.setDragOverlay(\(show ? "true" : "false"))")
        }
        wv.onFileDrop = { [weak self] url in
            guard let self else { return }
            self.proceedOrAsk { [weak self] in self?.openFile(url) }
        }
        webView = wv
        window.contentView = wv
        window.makeKeyAndOrderFront(nil)
    }

    func loadWebUI() {
        guard let url = Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "web") else {
            presentError(title: "Uygulama eksik", text: "index.html bulunamadı. Uygulamayı yeniden derleyin.")
            return
        }
        webView.loadFileURL(url, allowingReadAccessTo: URL(fileURLWithPath: "/"))
    }

    // MARK: - JS bridge

    func evalJS(_ code: String) {
        DispatchQueue.main.async { [weak self] in
            self?.webView?.evaluateJavaScript(code, completionHandler: nil)
        }
    }

    func jsCall(_ fn: String, _ payload: [String: Any]) {
        guard JSONSerialization.isValidJSONObject(payload),
              let data = try? JSONSerialization.data(withJSONObject: payload),
              let json = String(data: data, encoding: .utf8) else { return }
        evalJS("window.peach && window.peach.\(fn)(\(json))")
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "native",
              let body = message.body as? [String: Any],
              let type = body["type"] as? String else { return }

        switch type {
        case "ready":
            isWebReady = true
            if let url = pendingOpenURL {
                pendingOpenURL = nil
                openFile(url)
            }
        case "change":
            setDirty(body["dirty"] as? Bool ?? false)
        case "save":
            performSave(content: body["content"] as? String ?? "", saveAs: body["saveAs"] as? Bool ?? false)
        case "export":
            performExport(html: body["html"] as? String ?? "", suggestedName: body["name"] as? String ?? "belge.html")
        case "openExternal":
            if let s = body["href"] as? String, let url = URL(string: s) { NSWorkspace.shared.open(url) }
        case "openRelative":
            openRelative(href: body["href"] as? String ?? "", dir: body["dir"] as? String)
        case "openWiki":
            openWiki(target: body["target"] as? String ?? "", dir: body["dir"] as? String)
        default:
            break
        }
    }

    // MARK: - Navigation policy

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url else { decisionHandler(.allow); return }
        if navigationAction.navigationType == .linkActivated {
            if url.isFileURL {
                if markdownExtensions.contains(url.pathExtension.lowercased()) {
                    proceedOrAsk { [weak self] in self?.openFile(url) }
                }
                decisionHandler(.cancel)
                return
            }
            if let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" || scheme == "mailto" {
                NSWorkspace.shared.open(url)
                decisionHandler(.cancel)
                return
            }
        }
        decisionHandler(.allow)
    }

    // MARK: - Document state

    func setDirty(_ dirty: Bool) {
        isDirty = dirty
        window.isDocumentEdited = dirty
    }

    func adopt(url: URL) {
        currentURL = url
        window.representedURL = url
        window.title = url.lastPathComponent
        window.isDocumentEdited = false
    }

    func defaultName() -> String {
        if let url = currentURL { return url.lastPathComponent }
        return "Yeni Belge.md"
    }

    static func readText(_ url: URL) throws -> String {
        if let s = try? String(contentsOf: url, encoding: .utf8) { return s }
        var enc = String.Encoding.utf8
        return try String(contentsOf: url, usedEncoding: &enc)
    }

    func proceedOrAsk(_ proceed: @escaping () -> Void) {
        guard isDirty else { proceed(); return }
        let alert = NSAlert()
        alert.messageText = "Kaydedilmemiş değişiklikler var"
        alert.informativeText = "“\(window.title)” için değişiklikler kaydedilmedi. Devam etmeden önce kaydetmek ister misin?"
        alert.addButton(withTitle: "Kaydet")
        alert.addButton(withTitle: "Kaydetme")
        alert.addButton(withTitle: "İptal")
        alert.beginSheetModal(for: window) { [weak self] resp in
            guard let self else { return }
            switch resp {
            case .alertFirstButtonReturn:
                self.pendingAfterSave = proceed
                self.evalJS("window.peach && window.peach.requestSave(false)")
            case .alertSecondButtonReturn:
                self.setDirty(false)
                proceed()
            default:
                break
            }
        }
    }

    // MARK: - Open / save / export

    func openFile(_ url: URL) {
        let std = url.standardizedFileURL
        do {
            let content = try Self.readText(std)
            adopt(url: std)
            setDirty(false)
            noteRecent(std)
            jsCall("loadDocument", [
                "path": std.path,
                "name": std.lastPathComponent,
                "dir": std.deletingLastPathComponent().path,
                "content": content,
            ])
        } catch {
            presentError(title: "Dosya açılamadı", text: "\(std.lastPathComponent): \(error.localizedDescription)")
        }
    }

    func showOpenPanel() {
        let panel = NSOpenPanel()
        panel.title = "Markdown dosyası aç"
        panel.prompt = "Aç"
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        var types: [UTType] = [.plainText, .text]
        if let md = UTType(filenameExtension: "md") { types.insert(md, at: 0) }
        if let mk = UTType(filenameExtension: "markdown") { types.insert(mk, at: 0) }
        panel.allowedContentTypes = types
        panel.allowsOtherFileTypes = true
        panel.directoryURL = currentURL?.deletingLastPathComponent()
        panel.beginSheetModal(for: window) { [weak self] resp in
            guard let self, resp == .OK, let url = panel.url else { return }
            self.openFile(url)
        }
    }

    func performSave(content: String, saveAs: Bool) {
        if !saveAs, let url = currentURL {
            writeAndFinish(content: content, to: url)
            return
        }
        let panel = NSSavePanel()
        panel.title = "Kaydet"
        panel.prompt = "Kaydet"
        panel.canCreateDirectories = true
        var types: [UTType] = [.plainText]
        if let md = UTType(filenameExtension: "md") { types.insert(md, at: 0) }
        panel.allowedContentTypes = types
        panel.allowsOtherFileTypes = true
        panel.nameFieldStringValue = defaultName()
        panel.directoryURL = currentURL?.deletingLastPathComponent()
        panel.beginSheetModal(for: window) { [weak self] resp in
            guard let self else { return }
            if resp == .OK, let url = panel.url {
                self.writeAndFinish(content: content, to: url)
            } else {
                self.cancelPendingAfterSave()
            }
        }
    }

    /// Called when a save that was gating another action is cancelled or fails.
    func cancelPendingAfterSave() {
        pendingAfterSave = nil
        if pendingIsTerminate {
            pendingIsTerminate = false
            NSApp.reply(toApplicationShouldTerminate: false)
        }
    }

    func writeAndFinish(content: String, to url: URL) {
        let target = url.standardizedFileURL
        do {
            try content.write(to: target, atomically: true, encoding: .utf8)
        } catch {
            presentError(title: "Kaydedilemedi", text: error.localizedDescription)
            cancelPendingAfterSave()
            return
        }
        adopt(url: target)
        noteRecent(target)
        jsCall("saved", [
            "path": target.path,
            "name": target.lastPathComponent,
            "dir": target.deletingLastPathComponent().path,
        ])

        if let pending = pendingAfterSave {
            pendingAfterSave = nil
            pendingIsTerminate = false
            setDirty(false)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { pending() }
        }
    }

    func performExport(html: String, suggestedName: String) {
        let panel = NSSavePanel()
        panel.title = "HTML Olarak Dışa Aktar"
        panel.prompt = "Dışa Aktar"
        panel.canCreateDirectories = true
        panel.allowedContentTypes = [.html]
        panel.nameFieldStringValue = suggestedName
        if let dir = currentURL?.deletingLastPathComponent() {
            panel.directoryURL = dir
        } else {
            panel.directoryURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        }
        panel.beginSheetModal(for: window) { [weak self] resp in
            guard let self, resp == .OK, let url = panel.url else { return }
            do {
                try html.write(to: url, atomically: true, encoding: .utf8)
                self.showToast("HTML kaydedildi: \(url.lastPathComponent)")
            } catch {
                self.presentError(title: "Dışa aktarılamadı", text: error.localizedDescription)
            }
        }
    }

    func showToast(_ message: String) {
        jsCall("toast", ["message": message])
    }

    // MARK: - Links

    func openRelative(href: String, dir: String?) {
        guard let dir else { presentError(title: "Bağlantı açılamadı", text: "Dosyanın klasörü bilinmiyor."); return }
        var rel = href
        if let hash = rel.firstIndex(of: "#") { rel = String(rel[..<hash]) }
        if let q = rel.firstIndex(of: "?") { rel = String(rel[..<q]) }
        rel = rel.removingPercentEncoding ?? rel
        let base = URL(fileURLWithPath: dir, isDirectory: true)
        let target = URL(fileURLWithPath: rel, relativeTo: base).standardizedFileURL
        if FileManager.default.fileExists(atPath: target.path) {
            let url = target
            proceedOrAsk { [weak self] in self?.openFile(url) }
        } else {
            presentError(title: "Bağlantı bulunamadı", text: target.path)
        }
    }

    func openWiki(target: String, dir: String?) {
        guard let dir else { presentError(title: "Bağlantı açılamadı", text: "Dosyanın klasörü bilinmiyor."); return }
        var name = target
        if let hash = name.firstIndex(of: "#") { name = String(name[..<hash]) }
        if let pipe = name.firstIndex(of: "|") { name = String(name[..<pipe]) }
        name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { return }
        let base = URL(fileURLWithPath: dir, isDirectory: true)
        let candidates = name.contains(".")
            ? [name]
            : [name + ".md", name + ".markdown", name + ".txt", name]
        for c in candidates {
            let u = URL(fileURLWithPath: c, relativeTo: base).standardizedFileURL
            if FileManager.default.fileExists(atPath: u.path) {
                proceedOrAsk { [weak self] in self?.openFile(u) }
                return
            }
        }
        // Fall back to a shallow search inside the same folder.
        if let found = findFile(named: name, under: base, depth: 3) {
            proceedOrAsk { [weak self] in self?.openFile(found) }
            return
        }
        presentError(title: "Not bulunamadı", text: "“\(name)” bu klasörde yok: \(dir)")
    }

    func findFile(named name: String, under base: URL, depth: Int) -> URL? {
        guard depth > 0, let enumerator = FileManager.default.enumerator(at: base, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return nil }
        let wanted = name.lowercased() + ".md"
        for case let url as URL in enumerator {
            if enumerator.level > depth { enumerator.skipDescendants(); continue }
            if url.lastPathComponent.lowercased() == wanted { return url.standardizedFileURL }
        }
        return nil
    }

    // MARK: - Alerts

    func presentError(title: String, text: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = text
        alert.addButton(withTitle: "Tamam")
        if window.isVisible {
            alert.beginSheetModal(for: window, completionHandler: nil)
        } else {
            alert.runModal()
        }
    }

    // MARK: - Menu actions

    @objc func newDocumentAction() {
        proceedOrAsk { [weak self] in
            guard let self else { return }
            self.currentURL = nil
            self.window.representedURL = nil
            self.window.title = "Yeni Belge"
            self.setDirty(false)
            self.evalJS("window.peach && window.peach.newDocument()")
        }
    }

    @objc func openDocumentAction() {
        proceedOrAsk { [weak self] in self?.showOpenPanel() }
    }

    @objc func saveAction() { evalJS("window.peach && window.peach.requestSave(false)") }
    @objc func saveAsAction() { evalJS("window.peach && window.peach.requestSave(true)") }
    @objc func exportAction() { evalJS("window.peach && window.peach.exportHTML()") }

    @objc func revealAction() {
        guard let url = currentURL else { NSSound.beep(); return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    @objc func modeEditAction() { evalJS("window.peach && window.peach.setMode('edit')") }
    @objc func modeSplitAction() { evalJS("window.peach && window.peach.setMode('split')") }
    @objc func modePreviewAction() { evalJS("window.peach && window.peach.setMode('preview')") }
    @objc func toggleThemeAction() { evalJS("window.peach && window.peach.cycleTheme()") }

    @objc func zoomInAction() { webView.pageZoom = min(2.2, webView.pageZoom + 0.1) }
    @objc func zoomOutAction() { webView.pageZoom = max(0.6, webView.pageZoom - 0.1) }
    @objc func zoomResetAction() { webView.pageZoom = 1.0 }

    @objc func openRecentAction(_ sender: NSMenuItem) {
        guard let path = sender.representedObject as? String else { return }
        let url = URL(fileURLWithPath: path)
        guard FileManager.default.fileExists(atPath: path) else {
            presentError(title: "Dosya bulunamadı", text: path)
            return
        }
        proceedOrAsk { [weak self] in self?.openFile(url) }
    }

    @objc func clearRecentsAction() {
        UserDefaults.standard.removeObject(forKey: recentsKey)
    }

    // MARK: - Recents menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        guard menu.identifier?.rawValue == "recentMenu" else { return }
        rebuildRecentMenu(menu)
    }

    func rebuildRecentMenu(_ menu: NSMenu) {
        menu.removeAllItems()
        let paths = recentPaths()
        if paths.isEmpty {
            let item = NSMenuItem(title: "Son Açılan Belge Yok", action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
            return
        }
        for path in paths.prefix(recentsLimit) {
            let url = URL(fileURLWithPath: path)
            let item = NSMenuItem(title: url.lastPathComponent, action: #selector(openRecentAction(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = path
            item.toolTip = path
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let clear = NSMenuItem(title: "Menüyü Temizle", action: #selector(clearRecentsAction), keyEquivalent: "")
        clear.target = self
        menu.addItem(clear)
    }

    // MARK: - Menu construction

    @discardableResult
    private func add(_ menu: NSMenu, _ title: String, _ action: Selector?, _ key: String = "", _ mods: NSEvent.ModifierFlags = [.command], target: AnyObject? = nil, symbol: String? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = key.isEmpty ? [] : mods
        if let target { item.target = target }
        if let symbol, let img = NSImage(systemSymbolName: symbol, accessibilityDescription: title) {
            item.image = img
        }
        menu.addItem(item)
        return item
    }

    func buildMenu() {
        let main = NSMenu()

        // App menu
        let appItem = NSMenuItem()
        main.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Peach Hakkında", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Peach'i Gizle", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthers = appMenu.addItem(withTitle: "Diğerlerini Gizle", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(withTitle: "Hepsini Göster", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Peach'ten Çık", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu

        // File menu
        let fileItem = NSMenuItem()
        main.addItem(fileItem)
        let fileMenu = NSMenu(title: "Dosya")
        add(fileMenu, "Yeni Belge", #selector(newDocumentAction), "n", [.command], target: self, symbol: "doc.badge.plus")
        add(fileMenu, "Aç…", #selector(openDocumentAction), "o", [.command], target: self, symbol: "folder")
        let recentItem = NSMenuItem(title: "Son Açılanlar", action: nil, keyEquivalent: "")
        recentItem.image = NSImage(systemSymbolName: "clock", accessibilityDescription: "Son Açılanlar")
        let recentMenu = NSMenu(title: "Son Açılanlar")
        recentMenu.identifier = NSUserInterfaceItemIdentifier("recentMenu")
        recentMenu.delegate = self
        recentItem.submenu = recentMenu
        fileMenu.addItem(recentItem)
        fileMenu.addItem(.separator())
        add(fileMenu, "Kaydet", #selector(saveAction), "s", [.command], target: self, symbol: "square.and.arrow.down")
        add(fileMenu, "Farklı Kaydet…", #selector(saveAsAction), "s", [.command, .shift], target: self, symbol: "square.and.arrow.down.on.square")
        add(fileMenu, "HTML Olarak Dışa Aktar…", #selector(exportAction), "e", [.command, .shift], target: self, symbol: "safari")
        fileMenu.addItem(.separator())
        add(fileMenu, "Finder'da Göster", #selector(revealAction), "r", [.command, .shift], target: self, symbol: "folder")
        fileMenu.addItem(.separator())
        add(fileMenu, "Pencereyi Kapat", #selector(NSWindow.performClose(_:)), "w")
        fileItem.submenu = fileMenu

        // Edit menu
        let editItem = NSMenuItem()
        main.addItem(editItem)
        let editMenu = NSMenu(title: "Düzenle")
        add(editMenu, "Kes", #selector(NSText.cut(_:)), "x")
        add(editMenu, "Kopyala", #selector(NSText.copy(_:)), "c")
        add(editMenu, "Yapıştır", #selector(NSText.paste(_:)), "v")
        add(editMenu, "Tümünü Seç", #selector(NSText.selectAll(_:)), "a")
        editItem.submenu = editMenu

        // View menu
        let viewItem = NSMenuItem()
        main.addItem(viewItem)
        let viewMenu = NSMenu(title: "Görünüm")
        add(viewMenu, "Yazıcı", #selector(modeEditAction), "1", [.command], target: self, symbol: "pencil")
        add(viewMenu, "Bölünmüş Görünüm", #selector(modeSplitAction), "2", [.command], target: self, symbol: "rectangle.split.2x1")
        add(viewMenu, "Okuyucu", #selector(modePreviewAction), "3", [.command], target: self, symbol: "book")
        viewMenu.addItem(.separator())
        add(viewMenu, "Temayı Değiştir", #selector(toggleThemeAction), "l", [.command, .shift], target: self, symbol: "circle.lefthalf.filled")
        viewMenu.addItem(.separator())
        add(viewMenu, "Yakınlaştır", #selector(zoomInAction), "+", [.command], target: self)
        add(viewMenu, "Uzaktanlaştır", #selector(zoomOutAction), "-", [.command], target: self)
        add(viewMenu, "Gerçek Boyut", #selector(zoomResetAction), "0", [.command], target: self)
        viewMenu.addItem(.separator())
        let fullScreen = NSMenuItem(title: "Tam Ekran", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f")
        fullScreen.keyEquivalentModifierMask = [.command, .control]
        viewMenu.addItem(fullScreen)
        viewItem.submenu = viewMenu

        // Window menu
        let windowItem = NSMenuItem()
        main.addItem(windowItem)
        let windowMenu = NSMenu(title: "Pencere")
        windowMenu.addItem(withTitle: "Simge Durumuna Küçült", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "Yakınlaştır", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        windowMenu.addItem(.separator())
        windowMenu.addItem(withTitle: "Öne Getir", action: #selector(NSApplication.arrangeInFront(_:)), keyEquivalent: "")
        windowItem.submenu = windowMenu
        NSApp.windowsMenu = windowMenu

        NSApp.mainMenu = main
    }
}

// MARK: - Entry point

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
