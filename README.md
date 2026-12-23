# MathPractice

[![GitHub release](https://img.shields.io/github/v/release/jsglazer/math-practice?logo=github)](https://github.com/jsglazer/math-practice/releases) [![Swift 6.0](https://img.shields.io/badge/Swift-6.0-F05138?logo=swift&logoColor=white)](https://swift.org) [![License](https://img.shields.io/badge/License-MIT-blue.svg)](https://github.com/jsglazer/math-practice/blob/main/LICENSE) [![Made with Claude](https://img.shields.io/badge/Made_with-Claude-D97756?logo=anthropic)](https://claude.ai) [![Gemini Flash Antigravity](https://img.shields.io/badge/Gemini%20Flash-Antigravity-4f86f7?logo=google-gemini&logoColor=white)](https://github.com/google-gemini) [![CI](https://github.com/jsglazer/math-practice/actions/workflows/ci.yml/badge.svg)](https://github.com/jsglazer/math-practice/actions/workflows/ci.yml) [![CodeQL](https://github.com/jsglazer/math-practice/actions/workflows/codeql.yml/badge.svg)](https://github.com/jsglazer/math-practice/actions/workflows/codeql.yml) [![OpenSSF Scorecard](https://api.scorecard.dev/projects/github.com/jsglazer/math-practice/badge)](https://securityscorecards.dev/viewer/?uri=github.com/jsglazer/math-practice)

A calculus drill app for macOS and iOS built around working problems **on paper** — not typing answers into a screen.

Pick a topic and a sub-type, get a problem, solve it by hand, then ask for the answer. Separately, ask to see the derivation **one step at a time**. Self-report right or wrong. The app tracks that record per problem type and moves the difficulty up or down accordingly.

Most maths apps are answer-entry quiz engines: they want the answer typed in, they grade it, and they show the solution as one wall of text. MathPractice inverts all three. It never asks for the answer, it gates disclosure behind explicit requests, and it reveals the derivation incrementally so a stuck problem can be unstuck with the smallest possible hint.

## Features

- **Never asks for the answer.** There is no input field anywhere in the app, and no grading. Correctness is a self-reported `Right`/`Wrong` — the app is a drill partner, not an examiner.
- **Incremental reveal, in one selectable pane.** `Show next step` releases exactly one further line of the derivation. `Show answer` releases the answer. Once the answer is out there is nothing left to protect, so a step request then returns the complete worked solution at once — every revealed step followed by the answer, all rendered together in one pane, so the whole derivation can be selected and copied in a single drag.
- **Skip, with a note.** A problem that's off-topic today can be skipped instead of worked, with an optional note explaining why — skips are logged and reviewable but never touch the difficulty ladder.
- **Adaptive difficulty, 1–10, per `(topic, sub-type)`.** The chain rule tracks separately from the power rule, because being good at one says nothing about the other.
- **Configurable ladder.** Harder after *N* correct in a row, easier after *M* wrong, with a hold period so one bad patch does not drop you three levels.
- **Custom mix: a chosen pool of sub-types at one fixed level.** A "Custom mix…" picker (Practice and Worksheets) lists every topic's sub-types as checkboxes — check any subset, pick a level, and each problem (or worksheet question) after that draws at random from just that checked pool at that level, replacing the ordinary single topic/sub-type picker until you Clear it. The checked set and level are remembered across launches.
- **24 derivative templates** across power, product, quotient, chain, trigonometric, exponential/logarithmic, and partial-derivative rules — every one of them verified against SymPy before it ships (see [Correctness](#correctness)). Product- and quotient-rule answers that don't reduce to a closed form by simplification alone (a distributed numerator, or a second factor multiplied through) are expanded and collected, not left half-factored — the `Substitute` step still shows the raw `g'h + gh'` form a person writes by hand, and a following `Expand and collect` step reaches the single polynomial the app treats as the answer. The partial-derivative sub-type covers first-order `∂/∂x` and `∂/∂y` in two variables across four families — polynomial, product-of-factors, exponential, and trig — each holding the other variable constant.
- **Every problem carries a short, stable ID.** Deterministic from `(template, difficulty, seed)`, shown in a large monospaced font on the same line as the practice controls and logged with every attempt or skip — enough to reference one exact problem later without the app persisting anything extra for it.
- **Progress matrix and session history, in its own tab.** Topic × sub-type × difficulty, showing where you are strong and where you are not, plus **Sessions** — a list of past practice sessions (grouped by a 30-minute gap in activity) you can open and review problem by problem. Every number is folded out of the log on the spot; nothing on that screen is stored beyond the event log itself.
- **Flag a problem as Key, and note any problem whether or not it's starred.** A star toggle in Practice — and a matching one on any past problem in Sessions, both sized for a quick tap — marks it Key. A Note field sits alongside every problem in Practice and Sessions, starred or not; un-starring a problem keeps its note rather than discarding it. Sessions and Practice both show every entry as a single compact line: topic · sub-type, level, ID, the Key star, right/wrong/skip, the typeset equation itself, and the time, with a `+` button that pops up just that equation as copyable Markdown. The **Key** tab lists every starred problem with its prompt and note for quick review; tapping its star to unstar only stages the removal — dimmed until you leave the tab — so an accidental unstar is easy to undo, and each row has its own equation-only Markdown popup alongside an "Export PDF" button that turns every starred problem (with its note) into one PDF.
- **One-line practice header.** With custom mix on, the label, `Edit…` and `Clear`, the "N sub-types · Level L" summary, the problem ID and the note field all sit on one row; with the ordinary pickers, the ID and note share the `Custom mix…` row. Changing or clearing the custom mix replaces the problem on screen (unlogged) with one drawn from the new selection.
- **Markdown notes with a pop-up editor.** Notes accept inline Markdown (bold, italics, code, links) and are shown rendered under the problem in Practice, Sessions and Key. Each note field has an expand button that opens a larger editor with a live preview.
- **Hide steps.** A `Hide steps` button in the Reveal row folds the revealed answer and steps away so the problem can be re-attempted from a clean screen; `Show steps` (or any further reveal) brings them back. Scrolling the window with the pointer over the worked solution now scrolls the page instead of getting stuck in it.
- **Classes.** Every practice session and worksheet can be tagged with the class it counts toward: a Class picker on the Practice tab (default: the device's Default class), one when creating a worksheet, and one on each saved worksheet (that tag syncs with the worksheet). The class list and Default class are edited in **Settings → Classes**.
- **View any solution as Markdown.** A "View as Markdown" button in the Reveal section pops up the current problem, its instruction, and whatever's been revealed — steps, then the answer — as raw, selectable Markdown source (maths wrapped in single `$...$` delimiters), plus a one-tap Copy button that puts the same text on the clipboard, ready to paste into Obsidian or any other Markdown-aware app.
- **PDF worksheets, session reviews, and Key-problem exports (macOS).** Name a sheet, export it, work it on paper, then come back and click Right/Wrong by question number — the printed numbers and the in-app rows are the same ordinals by construction. A past session can be exported the same way, at one of four detail levels: questions only, all answers, all shown work, or shown work for wrong answers only. A session's problems are regenerated deterministically from the seed captured when it was worked; sessions logged before that capture existed export with their ID/level/outcome but no question text. Every flagged Key problem can likewise be exported to one PDF, note included. Exports run onto as many US Letter pages as they need, and a problem that would cross a page edge moves whole to the next page. The PDF is finished before the save panel opens, so a failed export shows an error and saves nothing.
- **Problem-pack import.** Drop in a JSON pack of LLM-authored problems for cases templates handle poorly. Packs sync, are validated wholesale, and are versioned. Imported problems are drawn in Practice and Worksheets alongside the templates whenever their topic, sub-type and level match the selection (custom mix included); a superseded version stops being drawn but still shows up in Sessions history.
- **Multi-device sync via CloudKit.** Two Macs and an iPhone, some online and some not, converge on the same state — see [How sync works](#how-sync-works).
- **App version in the toolbar, keyboard shortcuts in Settings.** The running build's version number shows next to Skip with no button chrome around it, so you always know what you're on without opening About. `⌘⇧[` / `⌘⇧]` cycle between tabs from anywhere in the app; both are listed in **Settings** for reference.

**v1 topic scope is derivatives.** Integrals, limits and advanced algebra are topics 2, 3 and 4, and the app is built so adding one is a new directory plus a single line in `TopicRegistry.standard` — a claim the test suite verifies by registering a topic the app has never heard of and driving the selector, the router, the ladder and the dashboard entirely through it.

## ActivityWatch

On **macOS only**, MathPractice reports what it is doing to a local [ActivityWatch](https://activitywatch.net) server so time spent can be credited to the right class (ActivityWatch has no iOS server; the iOS build compiles a no-op instead).

- **Bucket:** `aw-watcher-mathpractice_<host>`, where `<host>` is the `hostname` from the server's `GET /api/0/info`, so it matches the window watcher on the same Mac. Created on first use.
- **Type:** `app.mathpractice.activity`, client `math-practice`.
- **Heartbeats:** `POST /api/0/buckets/<id>/heartbeat?pulsetime=60` — sent at once whenever the context changes, and every 30 s while it stays the same, so ActivityWatch merges them into one event. Only while MathPractice is the active app; nothing is sent while it's in the background or after quit (the window and AFK watchers cover that).
- **Data:** `{"class", "tab", "topic", "subtype", "level", "problem", "mode"}`, all strings. `tab` is Practice / Progress / Sessions / Key / Worksheets / Settings. `topic` and `subtype` are the selected ones (`random mix` when unselected), or `topic` = `custom mix` with the checked sub-types comma-separated in `subtype`. `level` is the current difficulty. `problem` is the short ID on screen (blank off the Practice tab). `mode` is `practice` (Practice, Settings), `worksheet` (Worksheets) or `review` (Progress, Sessions, Key).
- **How the class is chosen:** on the Worksheets tab with a worksheet open, that worksheet's tag; otherwise the Practice tab's Class picker; if either is untagged, the **Default class** from Settings (pre-filled `Data-POGO-511`). `""` means deliberately no class. Names must match the Classes dashboard's class folders exactly (e.g. `Data-POGO-511`, `Econ-PUBP-720`, `RD-POGO-801`).
- **Never in the way:** requests run off the main thread with a 2 s timeout; if ActivityWatch isn't running the heartbeat is dropped silently and retried after 15 s. Nothing about ActivityWatch goes into the event log or CloudKit.
- **Settings → ActivityWatch:** on/off switch (on by default), server URL (default `http://127.0.0.1:5600`), and a status line with the bucket name and the last heartbeat's time and result.

## How sync works

The interesting problem in this app is not the maths. It is that two devices, both offline, both being practised on, must not disagree when they reconnect.

The design dissolves the conflict rather than resolving it:

- **The attempt log is a strictly append-only event stream.** Attempts, worksheet self-reports, manual difficulty overrides, and ladder-threshold changes are all events in that one stream. Nothing is ever mutated or deleted after insert.
- **The difficulty level is never stored.** It is computed as a pure, order-independent fold over the event stream, sorted into one total order — `(timestamp, deviceID, eventID)` — that every device agrees on. A synced *mutable* level is the one value two offline devices could legitimately disagree about, so there isn't one.
- **Uniqueness is a value, not a constraint.** SwiftData with CloudKit cannot express a unique constraint, so every syncable record carries a `dedupeKey`: a deterministic digest of its logical identity. A dedup pass runs on every remote change and collapses duplicates. The app then reloads, so records synced in from another device (and the difficulty level folded from them) appear straight away instead of waiting for the next local action.
- **Dedup resolution is order-independent.** The survivor is the record with the earliest `createdAt`, ties broken by the lexicographically smallest UUID string — deliberately *not* wall-clock last-writer-wins, which is not order-independent and lets two devices keep different survivors from the same data.
- **Annotations merge, they don't race.** If the same problem is starred or noted on two devices before they sync, the surviving Key record takes the star if either copy had it and keeps every distinct note, so neither device's note is lost to the tiebreak.
- **Device identity stays unique.** An event's identity is `(kind, deviceID, ordinal)`. The device ID is recorded with a fingerprint of the hardware it was minted on, and is re-minted after a restore or migration to new hardware, or when the local store holds no events under it (a reset store). That way two genuine events can't share a key.
- **A failed save is never silent.** Every write either saves or rolls back and reports the error. An attempt that couldn't be saved stays on screen so it can be recorded again, and a pack import whose save fails changes nothing.
- **Two stores, two containers.** `Library` holds the read-mostly imported packs; `Log` holds the write-heavy event stream. Disjoint model sets, separate iCloud containers.

## Correctness

There is no computer algebra system in the app. Each template states its own derivative in closed form and assembles it structurally — which raises the obvious question of who checks the closed form.

`Tools/verify_templates/` does, at build time. It runs every template at three difficulties across three fixed seeds, differentiates each generated problem with **SymPy**, and refuses to write the golden fixture unless the template's stated answer is symbolically equal to it *and* the last step of the worked solution lands on that same answer. The Swift suite then asserts the generators still reproduce that fixture byte for byte.

So a template cannot change without the gate being re-run — and `swift test` needs no Python at all. SymPy is never shipped, never a runtime dependency, and never a test dependency.

A template's *prose* is checked separately, because a correct derivative posed as the wrong question is still a wrong problem — and SymPy has no opinion about English. Each template's instruction is asserted against its own `verificationRule`, the enum that decides what counts as a correct answer, so the question and the marking scheme cannot drift apart silently: a `∂/∂x` template must ask for `∂f/∂x` and must not name `y` as the variable it is differentiated by. Step titles are checked too — every title of every template, across its whole difficulty band, must keep any LaTeX inside balanced `$…$` delimiters, so nothing reaches the screen as raw markup.

Generation is seeded end to end: every template and selector takes an injected `RandomNumberGenerator`, core ships a deterministic SplitMix64, and no free call to `.random(in:)`, `.randomElement()` or `.shuffled()` appears anywhere in the core module. A generated problem persists its seed and reproduces byte for byte.

## Architecture

```
Sources/MathPracticeCore/     pure domain logic — no SwiftUI, WebKit, SwiftData, or I/O
  Expressions/                a small exact expression tree + LaTeX and SymPy renderers
  Templates/                  the ProblemTemplate protocol, difficulty scaling, goldens
  Topics/Derivatives/         topic 1: 24 templates across 7 sub-types
  Ladder/                     the adaptive ladder, as a pure fold over the event stream
  Events/                     the append-only event stream and its total ordering
  Dedup/                      dedupe keys and the order-independent survivor rule
  Reveal/                     the disclosure state machine
  Dashboard/                  the progress matrix aggregation
  Sessions/                   groups the event stream into reviewable practice sessions
  Packs/  Worksheets/  Selection/  Random/

Sources/MathPracticeApp/      the OS shell
  Persistence/                SwiftData models and the two-configuration container
  Services/                   event store, key-problem store, dedup service, pack import, app model
  Rendering/                  locally bundled KaTeX in a WKWebView
  Export/                     the export protocols, and the save step all three PDF exports share
  Export/macOS/               the only WorksheetExporting, SessionExporting and KeyExporting conformances
  Export/iOS/                 their counterparts, which return nil

Tools/verify_templates/       the offline SymPy gate (build-time only, never shipped)
```

`MathPracticeCore` is a Swift package; the macOS and iOS app targets are generated by XcodeGen from `project.yml` and link that library. `swift test` is the headless gate and never needs the app targets. The app shell has its own suite, `MathPracticeAppTests` (in `Tests/MathPracticeAppTests`), which compiles the shell's sources into an unhosted test bundle and exercises the SwiftData stores against in-memory containers, pack import, the dedup pass, `AppModel` wiring, the KaTeX renderer and real end-to-end PDF exports. It never launches the app or touches CloudKit.

Step labels are typeset, not just the expressions beside them. A step that names the term it acts on ("Differentiate $x^{3}y^{3}$") delimits that maths with the same single `$` the Markdown view uses, and the renderer typesets those spans as part of the same page — so one convention covers the screen, the PDF exports and the copyable Markdown.

Maths is typeset by **KaTeX 0.16.22**, bundled locally — the engine, the stylesheet and all twenty `woff2` faces ship inside the app and are served to the web view over a private URL scheme. The rendering path makes no network request of any kind.

PDF export is gated on a callback: the page posts a completion message once `katex.render` has run over every block *and* `document.fonts.ready` has resolved, and that message resolves the single continuation the exporter awaits. There is exactly one such await point in the codebase — not a timeout, and not a polling loop, either of which would be a race dressed up as a fix. Each page echoes a per-render token in that message, so a late signal from a page that has since been replaced is ignored. An export's page is never in a window, where WebKit draws no frames, so unlike an on-screen page it signals without waiting for `requestAnimationFrame`. If the web content process dies mid-render, the render fails with an error rather than leaving an export waiting forever. Renderers hold no reference cycle with their web view, so each one is freed as soon as its view or export is done.

## Building

Requires Xcode 16 or later (built against Xcode 26.6 / Swift 6.3.3) and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
# The headless gate — no Xcode project, no Python, no network.
swift test

# Generate the app project, then build either target.
xcodegen generate
xcodebuild -project MathPractice.xcodeproj -scheme MathPractice     -destination 'platform=macOS' build
xcodebuild -project MathPractice.xcodeproj -scheme MathPractice-iOS -destination 'generic/platform=iOS' build

# The app-shell suite (stores, pack import, dedup, AppModel, renderer, PDF export).
xcodebuild -project MathPractice.xcodeproj -scheme MathPractice -destination 'platform=macOS' test CODE_SIGNING_ALLOWED=NO

# Lint (fails on errors only).
swiftlint lint
```

CI (`.github/workflows/ci.yml`) runs all three: SwiftLint, `swift test`, and the app build plus `MathPracticeAppTests`.

To re-run the SymPy gate after changing a template:

```sh
python3 -m venv Tools/verify_templates/.venv
Tools/verify_templates/.venv/bin/pip install -r Tools/verify_templates/requirements.txt
Tools/verify_templates/.venv/bin/python Tools/verify_templates/verify_templates.py
```

Never edit `Tests/MathPracticeCoreTests/Golden/templates.json` by hand — a hand-edited golden is an unverified golden.

## Problem pack format

A pack is a JSON file identified by `(identifier, version)`. Re-importing the same pair is a no-op; a higher version supersedes and *hides* the earlier one without deleting it, because the append-only log still references its problems. A pack is validated wholesale and rejected in full on any single failure. Pack files are read and decoded off the main thread and are limited to 8 MB. If saving an import fails, the import reports the failure and nothing changes, including the hiding of an older version.

```json
{
  "identifier": "llm-chain-rule",
  "version": 1,
  "title": "Chain rule, LLM authored",
  "topicID": "derivatives",
  "problems": [
    {
      "index": 0,
      "subTypeID": "chain",
      "difficulty": 6,
      "instruction": "Differentiate with respect to x",
      "promptLatex": "\\sin\\left(x^{2}\\right)",
      "answerLatex": "2 x \\cos\\left(x^{2}\\right)",
      "canonicalPrompt": "sin((x)**(2))",
      "canonicalAnswer": "(2*x*cos((x)**(2)))",
      "steps": [
        { "title": "Apply the chain rule", "latex": "f'(g(x))\\, g'(x)" },
        { "title": "Substitute", "latex": "2 x \\cos\\left(x^{2}\\right)", "canonical": "(2*x*cos((x)**(2)))" }
      ]
    }
  ]
}
```

The `canonical*` fields use the same SymPy-parseable schema the golden fixtures use, so a pack can be put through the same verifier the built-in templates are.

## Platforms

| | macOS 14+ | iOS 17+ |
|---|---|---|
| Practice, reveal loop, self-report | ✅ | ✅ |
| Adaptive ladder, dashboards | ✅ | ✅ |
| Problem-pack import | ✅ | ✅ |
| CloudKit sync | ✅ | ✅ |
| PDF worksheet export | ✅ | — |
| PDF session export | ✅ | — |
| PDF Key-problem export | ✅ | — |

PDF export has no iOS conformance to the `WorksheetExporting`/`SessionExporting`/`KeyExporting` protocols, and `Export/macOS/` is excluded from the iOS target's sources — the exporters do not merely go unused there, they are not in the binary.

## Licence

MIT — see [LICENSE](LICENSE).

Bundled KaTeX is © 2013–2020 Khan Academy and contributors, MIT licensed; its licence ships alongside the engine at `Sources/MathPracticeApp/Resources/katex/KATEX-LICENSE`.
