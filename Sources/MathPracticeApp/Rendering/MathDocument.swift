//  MathDocument.swift
//  The HTML the renderer typesets.
//
//  Built here as plain strings so the page is fully described in one readable place, and
//  so the worksheet layout is the same code path as the on-screen one.

import Foundation
import MathPracticeCore

/// One typeset block on the page.
struct MathBlock: Hashable {
    enum Style: String {
        case display
        case inline
    }

    let latex: String
    let style: Style
    /// Optional label printed before the maths, e.g. a worksheet question number.
    let label: String?

    init(latex: String, style: Style = .display, label: String? = nil) {
        self.latex = latex
        self.style = style
        self.label = label
    }
}

/// A page of maths to typeset.
struct MathDocument: Hashable {
    let title: String?
    let subtitle: String?
    let blocks: [MathBlock]
    /// Space left under each block for working, in points. Zero for on-screen rendering.
    let workingSpace: Int
    let colorScheme: ColorScheme

    enum ColorScheme: String, Hashable {
        case light
        case dark
    }

    init(
        title: String? = nil,
        subtitle: String? = nil,
        blocks: [MathBlock],
        workingSpace: Int = 0,
        colorScheme: ColorScheme = .light
    ) {
        self.title = title
        self.subtitle = subtitle
        self.blocks = blocks
        self.workingSpace = workingSpace
        self.colorScheme = colorScheme
    }

    /// A single expression, the on-screen case.
    static func expression(_ latex: String, colorScheme: ColorScheme = .light) -> MathDocument {
        MathDocument(blocks: [MathBlock(latex: latex)], colorScheme: colorScheme)
    }

    /// A printable worksheet: numbered questions with room to work underneath.
    static func worksheet(_ worksheet: Worksheet) -> MathDocument {
        MathDocument(
            title: worksheet.name,
            subtitle: Self.dateFormatter.string(from: worksheet.createdAt),
            blocks: worksheet.questions.map { question in
                MathBlock(latex: question.problem.promptLatex, label: "\(question.number).")
            },
            workingSpace: 120
        )
    }

    /// A session review page: every entry with its ID/level/outcome, plus the problem's
    /// prompt (and, per `detail`, its answer/steps) wherever `resolve` can reconstruct it.
    /// Entries logged before problem instances carried a `seed` cannot be reconstructed —
    /// those print with a note instead of hanging the export on missing content.
    static func session(
        _ session: PracticeSession,
        registry: TopicRegistry,
        detail: SessionExportDetail,
        resolve: (SessionEntry) -> GeneratedProblem?
    ) -> MathDocument {
        // Oldest first, matching the order they were actually worked in.
        let ordered = session.entries.reversed()
        var blocks: [MathBlock] = []
        for (index, entry) in ordered.enumerated() {
            let number = index + 1
            let topicText = entry.key.map(registry.displayName) ?? "—"
            let levelText = entry.difficulty.map { "Level \($0)" } ?? ""
            let idText = entry.problemID.map { "ID \($0)" } ?? ""
            let outcomeText: String
            switch entry.outcome {
            case .correct: outcomeText = "Right"
            case .incorrect: outcomeText = "Wrong"
            case nil: outcomeText = "Skipped"
            }
            let header = [topicText, levelText, outcomeText, idText]
                .filter { !$0.isEmpty }
                .joined(separator: " · ")

            guard let problem = resolve(entry) else {
                blocks.append(MathBlock(
                    latex: "\\text{Question text unavailable — logged before this export existed.}",
                    label: "\(number). \(header)"
                ))
                continue
            }

            blocks.append(MathBlock(latex: problem.promptLatex, label: "\(number). \(header)"))

            let includesWork = detail.includesWork(for: entry.outcome)
            if includesWork {
                blocks.append(MathBlock(latex: problem.answerLatex, style: .inline, label: "Answer"))
                if detail.includesSteps {
                    for (stepIndex, step) in problem.steps.enumerated() {
                        blocks.append(MathBlock(
                            latex: step.latex,
                            style: .inline,
                            label: "Step \(stepIndex + 1) · \(step.title)"
                        ))
                    }
                }
            }
        }

        let subtitleParts = [
            "\(session.correct)/\(session.attempts) right",
            session.skips > 0 ? "\(session.skips) skipped" : nil
        ].compactMap(\.self)

        return MathDocument(
            title: "Session · \(Self.dateTimeFormatter.string(from: session.startedAt))",
            subtitle: subtitleParts.joined(separator: " · "),
            blocks: blocks,
            workingSpace: 0
        )
    }

    /// Every flagged Key problem, newest first (matching `AppModel.keyProblems`), with its
    /// note printed alongside — the note is the whole point of flagging something Key.
    static func keyProblems(_ records: [KeyProblemRecord], registry: TopicRegistry) -> MathDocument {
        var blocks: [MathBlock] = []
        for (index, record) in records.enumerated() {
            guard let problem = record.problem else { continue }
            let number = index + 1
            let topicText = registry.displayName(for: problem.practiceKey)
            let header = "\(topicText) · Level \(problem.difficulty) · ID \(record.problemID)"
            blocks.append(MathBlock(latex: problem.promptLatex, label: "\(number). \(header)"))
            if !record.note.isEmpty {
                blocks.append(MathBlock(latex: latexText(record.note), style: .inline, label: "Note"))
            }
        }
        return MathDocument(
            title: "Key Problems",
            subtitle: "\(records.count) problem\(records.count == 1 ? "" : "s")",
            blocks: blocks
        )
    }

    /// Wraps free-form user text (a Key note) as a KaTeX `\text{}` block, escaping every
    /// character LaTeX would otherwise read as a control sequence. A note with an unescaped
    /// one of these (e.g. a stray `$` or `%`) made KaTeX throw, which failed the whole
    /// export.
    ///
    /// Escaped one character at a time, so the braces a replacement introduces (`\textbackslash{}`)
    /// are never themselves re-escaped. A backslash becomes `\textbackslash{}`: the old `\\`
    /// is a line break inside `\text{}`, so a note's backslash printed as a break and vanished.
    static func latexText(_ raw: String) -> String {
        let escaped = raw.map { character -> String in
            switch character {
            case "\\": return "\\textbackslash{}"
            case "{": return "\\{"
            case "}": return "\\}"
            case "$": return "\\$"
            case "&": return "\\&"
            case "%": return "\\%"
            case "#": return "\\#"
            case "_": return "\\_"
            case "~": return "\\textasciitilde{}"
            case "^": return "\\textasciicircum{}"
            default: return String(character)
            }
        }
        .joined()
        return "\\text{\(escaped)}"
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .long
        formatter.timeStyle = .none
        return formatter
    }()

    private static let dateTimeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .long
        formatter.timeStyle = .short
        return formatter
    }()

    /// The full HTML page, including the callback that signals render completion.
    ///
    /// KaTeX is invoked with `throwOnError: false` so one malformed block cannot prevent
    /// the page from ever signalling — a page that never signals would hang the export.
    /// `renderToken` is echoed back in the completion message so the renderer can tell this
    /// page's signal from a replaced page's.
    ///
    /// `awaitsFrame` must be false for a page that is never put in a window: WebKit suspends
    /// `requestAnimationFrame` there, so waiting for a frame would mean never signalling.
    func html(renderToken: Int = 0, awaitsFrame: Bool = true) -> String {
        let background = colorScheme == .dark ? "#1c1c1e" : "#ffffff"
        let foreground = colorScheme == .dark ? "#f2f2f7" : "#111111"
        let rule = colorScheme == .dark ? "#3a3a3c" : "#d8d8dc"

        let header = [
            title.map { "<h1>\(Self.escape($0))</h1>" },
            subtitle.map { "<p class=\"subtitle\">\(Self.escape($0))</p>" }
        ]
        .compactMap(\.self)
        .joined(separator: "\n")

        let body = blocks.map { block in
            let label = block.label.map { "<span class=\"label\">\(Self.labelHTML($0))</span>" } ?? ""
            let space = workingSpace > 0 ? "<div class=\"working\"></div>" : ""
            return """
            <section class="block">
              \(label)
              <span class="math-scroll"><span class="math" data-latex="\(Self.escape(block.latex))"
                data-display="\(block.style == .display)"></span></span>
              \(space)
            </section>
            """
        }
        .joined(separator: "\n")

        return """
        <!DOCTYPE html>
        <html>
        <head>
          <meta charset="utf-8">
          <meta name="viewport" content="width=device-width, initial-scale=1">
          <link rel="stylesheet" href="katex.min.css">
          <style>
            :root { color-scheme: \(colorScheme.rawValue); }
            body {
              margin: 0; padding: 20px 24px;
              background: \(background); color: \(foreground);
              font: 15px -apple-system, BlinkMacSystemFont, "Helvetica Neue", sans-serif;
            }
            h1 { font-size: 20px; margin: 0 0 2px; }
            .subtitle { margin: 0 0 20px; opacity: 0.6; font-size: 13px; }
            .block { margin: 0 0 14px; display: flex; flex-wrap: wrap; align-items: baseline; gap: 10px; }
            .label { font-variant-numeric: tabular-nums; font-weight: 600; opacity: 0.85; min-width: 26px; }
            /* Math inside a label sits in running text, so it matches the label's size. */
            .label .math { display: inline-block; font-size: 1.05em; font-weight: 400; }
            .math-scroll {
              flex: 1 1 auto; min-width: 0; overflow-x: auto; overflow-y: hidden;
              -webkit-overflow-scrolling: touch;
            }
            .math { font-size: 19px; display: inline-block; }
            .working { flex-basis: 100%; height: \(workingSpace)px; border-bottom: 1px solid \(rule); }
            .katex-error { color: #c0392b; }
          </style>
          <script src="katex.min.js"></script>
        </head>
        <body>
          \(header)
          \(body)
          <script>
            window.mathPracticeRenderToken = \(renderToken);
            window.mathPracticeAwaitsFrame = \(awaitsFrame);
            \(Self.renderScript)
          </script>
        </body>
        </html>
        """
    }

    /// The completion callback. Lifted out of `html()` so the page builder stays readable
    /// and so this — the JavaScript half of the render gate — can be read on its own.
    private static let renderScript = """
    (function () {
      var signalled = false;
      function signal(payload) {
        if (signalled) { return; }
        signalled = true;
        payload.token = window.mathPracticeRenderToken;
        window.webkit.messageHandlers.\(MathRenderer.messageHandlerName).postMessage(payload);
      }
      try {
        var nodes = document.querySelectorAll('.math');
        var failures = [];
        for (var i = 0; i < nodes.length; i++) {
          var node = nodes[i];
          katex.render(node.getAttribute('data-latex'), node, {
            displayMode: node.getAttribute('data-display') === 'true',
            throwOnError: false,
            output: 'html'
          });
          if (node.querySelector('.katex-error')) { failures.push(i); }
        }
        // Reading a layout property forces layout now, which is what starts the font loads
        // that `fonts.ready` then waits on, even when no frame is ever drawn.
        void document.body.offsetHeight;
        // Wait for the bundled faces to be in place before saying the page is done:
        // measuring or printing mid-swap is what produces blank or reflowed output.
        var ready = document.fonts ? document.fonts.ready : Promise.resolve();
        ready.then(function () {
          function finish() {
            // Measured after the fonts have swapped in, so the height matches what is
            // actually on screen rather than the pre-KaTeX fallback layout.
            var height = document.body.scrollHeight;
            signal({ status: 'rendered', count: nodes.length, failures: failures, height: height });
          }
          if (window.mathPracticeAwaitsFrame) { requestAnimationFrame(finish); } else { finish(); }
        });
      } catch (error) {
        signal({ status: 'failed', message: String(error) });
      }
    })();
    """

    /// Lays a rendered page out for paper and evaluates to the number of sheets it needs. A
    /// block that would straddle a page edge is pushed to the top of the next page, so no
    /// expression is cut in half (unless it is taller than a whole page).
    static func paginationScript(pageHeight: CGFloat, margin: CGFloat = 36) -> String {
        """
        (function () {
          var pageHeight = \(pageHeight), margin = \(margin);
          var blocks = document.querySelectorAll('.block');
          var bottom = 0;
          for (var i = 0; i < blocks.length; i++) {
            var box = blocks[i].getBoundingClientRect();
            var top = box.top + window.scrollY;
            var page = Math.floor(top / pageHeight);
            if (top + box.height > (page + 1) * pageHeight - margin && top > page * pageHeight + margin + 1) {
              var spacer = document.createElement('div');
              spacer.style.height = ((page + 1) * pageHeight + margin - top) + 'px';
              blocks[i].parentNode.insertBefore(spacer, blocks[i]);
            }
            bottom = blocks[i].getBoundingClientRect().bottom + window.scrollY;
          }
          return Math.max(1, Math.ceil(bottom / pageHeight));
        })();
        """
    }

    /// A label as HTML, typesetting any `$…$` spans inside it rather than printing them
    /// literally. Step titles name the term they act on ("Differentiate $x^{3}y^{3}$"), and
    /// before this the LaTeX came out raw on screen and in every export. The delimiter is
    /// the same single `$` the Markdown view already uses, so one convention covers both.
    ///
    /// Math spans become `.math` nodes, which the render script typesets alongside the
    /// block expressions — so the completion gate still waits for them, and a malformed one
    /// is still counted as a failure.
    static func labelHTML(_ text: String) -> String {
        // Odd indices are the insides of matched `$…$` pairs. A trailing unmatched `$`
        // leaves an even-indexed final piece, which falls through as ordinary text.
        let pieces = text.components(separatedBy: "$")
        guard pieces.count > 2 else { return escape(text) }
        let hasUnmatchedDelimiter = pieces.count % 2 == 0

        return pieces.enumerated().map { index, piece in
            let isMath = index % 2 == 1 && !(hasUnmatchedDelimiter && index == pieces.count - 1)
            guard isMath, !piece.isEmpty else {
                // Put back the `$` that `components` consumed ahead of a piece that turned
                // out not to open a math span after all.
                return (index % 2 == 1 ? "$" : "") + escape(piece)
            }
            return "<span class=\"math\" data-latex=\"\(escape(piece))\" data-display=\"false\"></span>"
        }
        .joined()
    }

    private static func escape(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}
