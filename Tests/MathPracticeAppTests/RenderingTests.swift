//  RenderingTests.swift
//  The KaTeX renderer's lifetime and completion channel, and Key-note escaping
//  (Update011, audit findings 1, 7, 8).

import Foundation
import Testing
import WebKit

@MainActor
@Suite("MathRenderer")
struct MathRendererTests {
    let bundle = Bundle(for: SwitchableSave.self)

    @Test("A renderer is released once nothing holds it — no script-handler retain cycle")
    func rendererIsReleased() {
        weak var released: MathRenderer?
        weak var releasedWebView: WKWebView?
        autoreleasepool {
            let renderer = MathRenderer(bundle: bundle)
            released = renderer
            releasedWebView = renderer.webView
        }
        #expect(released == nil)
        #expect(releasedWebView == nil)
    }

    /// Starts a render and waits until its continuation is installed.
    func startRender(_ renderer: MathRenderer) async -> Task<CGFloat, any Error> {
        let task = Task { try await renderer.render(.expression("x^{2}")) }
        while !renderer.isRenderPending { await Task.yield() }
        return task
    }

    @Test("A completion from a replaced page cannot resolve the current render")
    func staleCompletionIsIgnored() async throws {
        let renderer = MathRenderer(bundle: bundle)
        let task = await startRender(renderer)
        let current = renderer.renderToken

        renderer.handleCompletion(["status": "rendered", "failures": [Any](), "height": 999, "token": current - 1])
        renderer.handleCompletion(["status": "rendered", "failures": [Any](), "height": 999])
        #expect(renderer.isRenderPending)

        renderer.handleCompletion(["status": "rendered", "failures": [Any](), "height": 42, "token": current])
        #expect(try await task.value == 42)
    }

    @Test("A dead WebContent process fails the render instead of hanging it")
    func terminatedProcessFailsTheRender() async throws {
        let renderer = MathRenderer(bundle: bundle)
        let task = await startRender(renderer)
        renderer.webViewWebContentProcessDidTerminate(renderer.webView)
        do {
            _ = try await task.value
            Issue.record("expected the render to fail")
        } catch let error as MathRenderError {
            guard case .webContentTerminated = error else {
                Issue.record("expected .webContentTerminated, got \(error)")
                return
            }
        }
    }

    @Test("The page echoes the render token it was built with")
    func pageCarriesItsToken() {
        let html = MathDocument.expression("x").html(renderToken: 17)
        #expect(html.contains("window.mathPracticeRenderToken = 17;"))
        #expect(html.contains("payload.token = window.mathPracticeRenderToken;"))
    }
}

@Suite("Key-note escaping")
struct LatexTextTests {
    @Test("A backslash prints as a backslash, not a line break")
    func backslashIsTextBackslash() {
        #expect(MathDocument.latexText("a\\b") == "\\text{a\\textbackslash{}b}")
    }

    @Test("Braces introduced by an escape are not themselves escaped")
    func escapesAreNotReEscaped() {
        #expect(MathDocument.latexText("\\{~") == "\\text{\\textbackslash{}\\{\\textasciitilde{}}")
    }

    @Test("Every LaTeX special character is escaped")
    func specialsAreEscaped() {
        #expect(MathDocument.latexText("$&%#_^") == "\\text{\\$\\&\\%\\#\\_\\textasciicircum{}}")
    }
}
