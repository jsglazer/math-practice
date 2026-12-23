//  MathRenderer.swift
//  The one shell type that owns KaTeX rendering, and the ONE place render completion is
//  awaited anywhere in this codebase.
//
//  WKWebView's PDF generation is asynchronous and will happily emit a blank page — or raw
//  LaTeX — if it is invoked before KaTeX has finished putting glyphs in the DOM. The fix is
//  not a timeout and not a polling loop, either of which would be a race dressed up as a
//  fix. Instead the page posts a completion message to a `WKScriptMessageHandler` once
//  `katex.render` has run over every block AND `document.fonts.ready` has resolved, and
//  that message resolves the single continuation below.
//
//  NOTE FOR REVIEW: `awaitRenderCompletion()` is the only `withCheckedThrowingContinuation`
//  for rendering in the app, and `pdfData()` cannot be reached without passing through it —
//  it re-checks `state == .rendered` and throws otherwise, so ordering is enforced by a
//  guard rather than by convention.

import Foundation
import PDFKit
import WebKit

/// A web view that never traps vertical scrolling. Each `MathTextView` sizes itself to its
/// content, so the page inside has nothing to scroll vertically — but on macOS a WKWebView
/// still swallows every scroll-wheel event, which froze the window whenever the pointer sat
/// over a revealed solution. Mostly-vertical gestures are handed on to the enclosing scroll
/// view (the Form); mostly-horizontal ones stay here so a wide expression can still pan.
#if os(macOS)
final class PassthroughScrollWebView: WKWebView {
    override func scrollWheel(with event: NSEvent) {
        if abs(event.scrollingDeltaY) >= abs(event.scrollingDeltaX), let outer = enclosingScrollView ?? nextResponder {
            outer.scrollWheel(with: event)
        } else {
            super.scrollWheel(with: event)
        }
    }
}
#else
typealias PassthroughScrollWebView = WKWebView
#endif

enum MathRenderError: Error, LocalizedError {
    /// KaTeX reported a failure, or the page could not be loaded.
    case renderFailed(String)
    /// PDF generation was reached without a completed render. Should be unreachable.
    case notRendered
    /// WebKit returned something that is not a usable PDF page.
    case pdfFailed
    /// The renderer was torn down while a render was in flight.
    case cancelled
    /// The web content process died (e.g. under memory pressure) before the page signalled.
    case webContentTerminated

    var errorDescription: String? {
        switch self {
        case let .renderFailed(message): return "Maths rendering failed: \(message)"
        case .notRendered: return "The page had not finished rendering."
        case .pdfFailed: return "The PDF pages could not be created."
        case .cancelled: return "Rendering was cancelled."
        case .webContentTerminated: return "The rendering process stopped unexpectedly. Please try again."
        }
    }
}

@MainActor
final class MathRenderer: NSObject {
    /// The JS-side name of the completion channel. Referenced by `MathDocument.html()`.
    nonisolated static let messageHandlerName = "mathPracticeRenderComplete"

    private enum State: Equatable {
        case idle
        case rendering
        case rendered
        case failed(String)
    }

    let webView: WKWebView

    private var state: State = .idle
    private var continuation: CheckedContinuation<CGFloat, any Error>?
    /// Identifies the render in flight. Each page posts back the token it was built with, so
    /// a completion from a page this renderer has since replaced cannot resolve the new await.
    private(set) var renderToken = 0
    /// Set while exporting. The export's web view is never in a window, where WebKit draws no
    /// frames, so its page must not wait for one before signalling.
    private var isExporting = false

    /// Whether a render is awaiting its completion message.
    var isRenderPending: Bool { continuation != nil }

    init(bundle: Bundle = .main) {
        let configuration = WKWebViewConfiguration()
        configuration.setURLSchemeHandler(KaTeXSchemeHandler(bundle: bundle), forURLScheme: KaTeXAssets.scheme)
        webView = PassthroughScrollWebView(frame: .zero, configuration: configuration)
        super.init()

        // Registered through a weak proxy: the controller retains its handlers strongly, and
        // this renderer owns the web view that owns the controller, so registering `self`
        // directly leaked every renderer and its WebContent process for the app's lifetime.
        configuration.userContentController.add(
            WeakScriptMessageHandler(target: self),
            name: Self.messageHandlerName
        )
        webView.navigationDelegate = self
        #if os(macOS)
        webView.setValue(false, forKey: "drawsBackground")
        #else
        webView.isOpaque = false
        webView.scrollView.isScrollEnabled = false
        #endif
    }

    deinit {
        // The continuation must be resolved exactly once, even on teardown.
        continuation?.resume(throwing: MathRenderError.cancelled)
    }

    /// Loads `document` and returns only once KaTeX says every block is typeset, with the
    /// rendered content's height in points — so the on-screen view can size itself to the
    /// content instead of clipping it to a guessed fixed height.
    ///
    /// THIS IS THE SINGLE RENDER-COMPLETION AWAIT POINT IN THE CODEBASE.
    @discardableResult
    func render(_ document: MathDocument) async throws -> CGFloat {
        finishPending(with: MathRenderError.cancelled)
        state = .rendering
        renderToken &+= 1
        webView.loadHTMLString(document.html(renderToken: renderToken, awaitsFrame: !isExporting), baseURL: KaTeXAssets.baseURL)

        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<CGFloat, any Error>) in
            self.continuation = continuation
        }
    }

    /// Renders `document` off screen and returns its PDF, one `pageSize` sheet per page.
    ///
    /// The render is awaited first, and the completed state is then re-checked, so
    /// `createPDF` can never be reached on a page KaTeX has not finished with.
    func pdfData(for document: MathDocument, pageSize: CGSize = MathRenderer.letterSize) async throws -> Data {
        isExporting = true
        defer { isExporting = false }
        // The view starts with a zero frame; the page has to be laid out at paper width.
        webView.frame = CGRect(origin: .zero, size: pageSize)
        _ = try await render(document)
        guard state == .rendered else { throw MathRenderError.notRendered }

        let script = MathDocument.paginationScript(pageHeight: pageSize.height)
        guard let pageCount = try await webView.evaluateJavaScript(script) as? Int else {
            throw MathRenderError.pdfFailed
        }

        // One capture is one PDF page, however tall, so each sheet is captured on its own.
        let output = PDFDocument()
        for index in 0..<pageCount {
            let configuration = WKPDFConfiguration()
            configuration.rect = CGRect(
                origin: CGPoint(x: 0, y: CGFloat(index) * pageSize.height),
                size: pageSize
            )
            let data = try await webView.pdf(configuration: configuration)
            guard let page = PDFDocument(data: data)?.page(at: 0) else { throw MathRenderError.pdfFailed }
            output.insert(page, at: index)
        }
        guard let data = output.dataRepresentation() else { throw MathRenderError.pdfFailed }
        return data
    }

    /// US Letter at 72dpi.
    nonisolated static let letterSize = CGSize(width: 612, height: 792)

    private func finishPending(with error: (any Error)?, height: CGFloat = 0) {
        guard let pending = continuation else { return }
        continuation = nil
        if let error {
            pending.resume(throwing: error)
        } else {
            pending.resume(returning: height)
        }
    }
}

// MARK: - Render completion channel

extension MathRenderer {
    /// Handles one completion message from the page. Separated from the WebKit callback so
    /// it can be exercised directly.
    func handleCompletion(_ body: [String: Any]?) {
        // A message from a page that has since been replaced — or with no token at all —
        // belongs to no render this renderer is waiting on.
        guard let token = (body?["token"] as? NSNumber)?.intValue, token == renderToken else { return }
        let status = body?["status"] as? String ?? "failed"
        let detail = body?["message"] as? String ?? "unknown rendering error"
        let failures = (body?["failures"] as? [Any])?.count ?? 0

        guard status == "rendered" else {
            state = .failed(detail)
            finishPending(with: MathRenderError.renderFailed(detail))
            return
        }
        guard failures == 0 else {
            let summary = "\(failures) expression(s) could not be typeset"
            state = .failed(summary)
            finishPending(with: MathRenderError.renderFailed(summary))
            return
        }
        state = .rendered
        let height = (body?["height"] as? NSNumber)?.doubleValue ?? 0
        finishPending(with: nil, height: CGFloat(height))
    }
}

extension MathRenderer: WKNavigationDelegate {
    // A page that fails to load will never post the completion message, so the failure has
    // to be turned into one here or the await would hang forever. `WKNavigation!` is the
    // delegate's own signature and cannot be narrowed.
    // swiftlint:disable implicitly_unwrapped_optional
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {
        state = .failed(error.localizedDescription)
        finishPending(with: MathRenderError.renderFailed(error.localizedDescription))
    }

    func webView(
        _ webView: WKWebView,
        didFailProvisionalNavigation navigation: WKNavigation!,
        withError error: any Error
    ) {
        state = .failed(error.localizedDescription)
        finishPending(with: MathRenderError.renderFailed(error.localizedDescription))
    }
    // swiftlint:enable implicitly_unwrapped_optional

    /// The WebContent process can die mid-render (memory pressure, a WebKit crash); its page
    /// will never post, so the await is resolved with an error here instead of hanging an
    /// export forever.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        state = .failed("web content process terminated")
        finishPending(with: MathRenderError.webContentTerminated)
    }
}

/// Forwards script messages to a renderer it holds only weakly, which breaks the
/// controller → handler → renderer → web view → controller retain cycle.
private final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
    weak var target: MathRenderer?

    init(target: MathRenderer) {
        self.target = target
    }

    func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage
    ) {
        MainActor.assumeIsolated {
            target?.handleCompletion(message.body as? [String: Any])
        }
    }
}
