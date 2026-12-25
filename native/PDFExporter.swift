import AppKit
import WebKit

/// Renders a self-contained HTML document (already styled for print) into a paginated A4 PDF.
///
/// WKWebView's `printOperation(with:)` is the only path on macOS that produces real,
/// paper-sized, searchable vector pages. It must be driven asynchronously through
/// `runModal(for:delegate:didRun:contextInfo:)` — calling `run()` hangs or runs away.
/// The web view lives in an offscreen borderless window, which WebKit still requires
/// for printing to work.
final class PDFExporter: NSObject, WKNavigationDelegate {
    private static let pageSize = NSSize(width: 595.28, height: 841.89) // A4, 72 dpi

    private let html: String
    private let baseURL: URL?
    private let targetURL: URL
    private let tempURL: URL
    private let window: NSWindow
    private let webView: WKWebView

    private var completion: ((Result<Void, Error>) -> Void)?
    private var operation: NSPrintOperation?
    private var finished = false

    init(html: String, targetURL: URL, baseURL: URL?) {
        self.html = html
        self.targetURL = targetURL
        self.baseURL = baseURL
        self.tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("peach-export-\(UUID().uuidString).pdf")

        let frame = NSRect(origin: .zero, size: Self.pageSize)
        self.webView = WKWebView(frame: frame, configuration: WKWebViewConfiguration())
        self.window = NSWindow(
            contentRect: NSRect(x: -20000, y: -20000, width: Self.pageSize.width, height: Self.pageSize.height),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        super.init()

        window.isReleasedWhenClosed = false
        window.contentView = webView
        webView.navigationDelegate = self
        window.orderBack(nil)
    }

    func run(completion: @escaping (Result<Void, Error>) -> Void) {
        self.completion = completion
        webView.loadHTMLString(html, baseURL: baseURL)
    }

    // MARK: - WKNavigationDelegate

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        // Give WebKit a beat to settle layout and fonts before printing.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            self?.printNow()
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        finish(.failure(error))
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        finish(.failure(error))
    }

    // MARK: - Printing

    private func printNow() {
        guard !finished, operation == nil else { return }

        let info: NSPrintInfo = NSPrintInfo.shared.copy() as! NSPrintInfo
        info.paperSize = Self.pageSize
        info.orientation = .portrait
        // All margins come from the @page rule in the HTML.
        info.topMargin = 0
        info.bottomMargin = 0
        info.leftMargin = 0
        info.rightMargin = 0
        info.isHorizontallyCentered = false
        info.isVerticallyCentered = false
        info.jobDisposition = .save
        info.dictionary().setObject(tempURL, forKey: NSPrintInfo.AttributeKey.jobSavingURL.rawValue as NSString)

        let op = webView.printOperation(with: info)
        op.view?.frame = NSRect(origin: .zero, size: Self.pageSize)
        op.showsPrintPanel = false
        op.showsProgressPanel = false
        operation = op
        op.runModal(
            for: window,
            delegate: self,
            didRun: #selector(printDidRun(_:success:contextInfo:)),
            contextInfo: nil
        )
    }

    @objc private func printDidRun(_ operation: NSPrintOperation, success: Bool, contextInfo: UnsafeMutableRawPointer?) {
        self.operation = nil
        guard success, FileManager.default.fileExists(atPath: tempURL.path) else {
            DispatchQueue.main.async { [weak self] in
                self?.finish(.failure(PDFExportError(message: "PDF oluşturulamadı.")))
            }
            return
        }
        do {
            let data = try Data(contentsOf: tempURL)
            try data.write(to: targetURL, options: .atomic)
            // Tearing the window down inside the print callback crashes AppKit; finish on the next turn.
            DispatchQueue.main.async { [weak self] in
                self?.finish(.success(()))
            }
        } catch {
            DispatchQueue.main.async { [weak self] in
                self?.finish(.failure(error))
            }
        }
    }

    private func finish(_ result: Result<Void, Error>) {
        guard !finished else { return }
        finished = true
        window.orderOut(nil)
        webView.navigationDelegate = nil
        try? FileManager.default.removeItem(at: tempURL)
        let callback = completion
        completion = nil
        callback?(result)
    }
}

struct PDFExportError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}
