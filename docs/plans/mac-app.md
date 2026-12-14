# Silta for Mac: views and navigation

Status: active

## Goal

A native macOS 26 app shows the human what waits on them, what agents are doing, the
workspace map and its docs. It is the human's own surface (D38), built the way spec
§4.1 and §17 describe the app. It links `SiltaCore` and uses the same services as
the CLI. This plan covers reading, navigation and copyable refs and commands.
The [Mac app actions plan](mac-app-actions.md) covers in-app writes.

## Inputs

- Designs: Paper file "Silta", page "MVP v3": My work, Board, Docs and Workspace in the
  Sea glass language, a dark-mode sheet, map states and notes. Page "MVP v2" keeps the
  glossary, fixture dataset, toolbar rules and the states sheet that v3 doesn't redraw.
- The page "MVP v1" holds a feasibility review written for a CLI-based design. Its
  data mapping still applies; its process-boundary notes don't.
- Spec:
  - §4.1: one core, thin front-ends; the database is the integration point;
  - §11 and D38: the app counts as `human:*`;
  - §17: the change signal, `data_version`, `App/SiltaApp.xcodeproj`;
  - §19: logs come from the CLI front-end.
- [`workspace-knowledge.md`](workspace-knowledge.md) supplies docs and proposals.
  Doc triage (SI-134) is decided in the app from My work and the Docs Changes tab;
  diff readability came with SI-126.

## Scope

**In:**
- **Sidebar:** workspace switcher, My work, Board, Workspace and Docs, apps with open
  counts, "Claimed now", and refresh status. Paper "App features v1": claims age from
  their heartbeat (`claimed_at`), not the last task update. A claim of two hours or more,
  Core's expiry, reads "expired" in Claimed now and "claim expired · idle 3 h" on its
  Doing card, and the inspector shows when it lapsed, the last sign of work, "Copy resume
  prompt" and "Reveal worktree". Expiry and resumability come from Core: an unreadable
  heartbeat reads as expired, as Doctor treats it, and a Doing task reads "Handed off ·
  ready to resume" only when Core can resume it.
- **My work:** the human's inbox, plus tasks in `review`. The waiting badge counts
  each actionable inbox entry and each distinct review task once;
  it does not count visual groups. The maintainer chose actionable-item counts on
  2026-11-16; Paper v2's “4 waiting” group count is not the acceptance value.
  Paper "App features v1": a line under the items says how many more wait past the
  inbox cap of twelve, and "Show all" reloads My work with the whole inbox
  (`inbox --for me --all`, proposals older than 14 days included) until "Show fewer" or
  a workspace switch. The badge keeps the capped count.
- **Board** shows Todo, Doing, Waiting and Review, with proposals and seven days
  of completions. Changed compares each task with its last displayed version on
  this Mac. Needs me counts each task once across open questions, reviews, proposals
  and actionable blockers. Cards and the inspector share the latest activity and
  next step. The inspector shows the plan, claim,
  properties and discussion. Paper "App features v1": it also shows what `task show`
  returns: each blocker with Core's ready state, the reason and follow-up day; acceptance;
  the result with its final `Friction:` line set apart; the completion commit, pull
  request and a dirty-worktree warning; a handoff ready to resume; parent, subtasks,
  links, tracker and creator. One Core read in one transaction supplies them.
  Paper "Board filters v1": cards start with their app's
  sidebar square and name, and a Filter menu shows or hides blocked, proposed and
  done-this-week tasks and picks an app. Hidden blocked tasks leave a "N blocked task
  hidden · Show" line in Todo; a blocked task with an open question to the human stays.
  The blocked and done toggles are remembered (⇧⌘B toggles blocked); automated control
  runs start from the defaults and store nothing. Paper "App features v1": the app also
  reopens on the last workspace (falling back to the first when it is gone) and the
  last screen, and unsent answer and comment drafts outlast a quit. Only a real launch
  remembers these; fixture runs neither read nor store them.
- **Workspace:** apps and connections with a connection inspector, read from the
  workspace model rather than YAML. Paper "Map v2":
  - The map keeps app columns in call order. Services sit in one row under the apps,
    ordered by their callers' columns. Lines to services are faint and unlabelled until
    an app, service or connection is selected, so they are clicked through their app or
    service; each app's VoiceOver label still lists them.
  - The List shows one flat row per app in the same call order, with its open count and
    the services it uses. Opening a row adds who calls it, what it calls (with doc
    counts) and how it uses each service. Services follow, most shared first; those used
    by one app fold into one line.
- **Docs:** a three-column view with Document, Changes and Comments tabs, a revision
  menu and paging. Paper "Docs v2":
  - The list shows each document once, grouped by kind, with what it is about and its
    revision state under the title.
  - An About menu narrows the list to one app, service or topic. It uses the same exact
    match as `silta doc ls --about`, so docs about an app's connections are not
    included and are reached from Workspace.
  - The reader lists About refs in one wrapping row. Clicking one filters the list, and
    its context menu copies the ref. Markdown tables are drawn as tables.
- **Copy:**
  - a ref chip on every item;
  - command blocks whose placeholders fail safe if left unfilled: proposal refs use
    `REFS`, and question answers use `-m ""`, which Silta refuses as an empty body;
  - review items offer task-reading commands. Human completion permits an empty
    result, so a completion template cannot promise the same empty-message refusal.
    The maintainer chose to preserve CLI behavior on 2026-11-17. On 2026-11-21 they
    chose review actions in the app instead (Paper "App features v1"): a review card
    marks the task done only with a nonblank result and an optional merge commit
    (`app done`), requests changes as a question to the submitter, or drops it;
  - a Copied state;
  - ⌘C and a context menu.
  - Paper "App features v1": Board cards, done rows, review rows and Claimed now rows
    have a context menu: Open in Inspector, Copy Ref, Copy Agent Prompt (todo and doing
    tasks), Copy "task show" Command, Filter Board to the app, Show Docs About the app and
    Reveal Worktree. Sidebar apps have the two app items. An unavailable item stays
    visible, disabled, with its reason; the available ones are also VoiceOver actions.
- **States:**
  - store missing, or a newer schema than the app;
  - first load, empty, long text and many items;
  - dark mode.
- **Accessibility:** contrast at least 4.5:1 for readable text, labels on icon-only
  controls, and the keyboard shortcuts ⌘1–⌘4, ⌘F and ⌥⌘I.

**Out of v1:**
- **Writes.** The first actions are planned in [`mac-app-actions.md`](mac-app-actions.md).
- **A signed release bundle with the embedded CLI**, which is M5. v1 is a local dev
  build: `scripts/install-dev.sh` installs `silta` and `~/Applications/Silta Dev.app`
  from the same clean `main` commit, or replaces neither.
- A free-form or editable graph map, an activity feed, notifications and iOS. The
  computed workspace map is slice A6b.

## Design

- **Layers:**
  - **Root package target `SiltaAppSupport`** (Foundation + SiltaCore, no SwiftUI).
    It holds read models for the screens and command templates, with a small `public`
    API. Shared development fixture seeding is whole-file DEBUG code here, with a
    `SiltaTestSupport` wrapper (D23); the app never links test support. SiltaCore's
    services are `package`-scoped, so this target must live in the root package.
  - **Thin Xcode project `App/SiltaApp.xcodeproj`** (target `SiltaApp`). It holds the
    SwiftUI views and the asset catalog and links `SiltaAppSupport`. Native views
    import only that facade and Apple frameworks; document formatting uses
    Foundation's Markdown parser and SwiftUI.
  - **Guard:** SiltaCore stays free of UI code.
- **Store and actor:**
  - The app opens `SILTA_HOME` (default `~/.silta`) through SiltaCore's store and
    never creates or migrates it. Its writes ([`mac-app-actions.md`](mac-app-actions.md),
    D50) open the existing store only.
  - A store with a newer schema shows the "update Silta" state.
  - Queries run as `human:<USER>`, so the inbox gives human-form `next` commands such
    as `task triage --accept …`. No `--approved` placeholders.
  - Runnable recovery commands carry the selected `SILTA_HOME` with literal shell
    quoting, so a custom app home cannot recover a different default store.
  - Reads aren't logged. Each app write logs one `app <action>` line (§19).
- **Freshness:** check `PRAGMA data_version` when the window gains focus, on ⌘R, and
  on a 5-second timer while the window is frontmost. Reload when it changed or a
  one-minute cache ceiling is reached. The ceiling bounds clock-only staleness;
  a foreground tick adds at most five seconds. The
  §17 change signal (`notify_post` after each commit) replaces the timer once a slice
  adds it to SiltaCore writes.
- **Copy text:** runnable templates always pin `SILTA_HOME`: the default home uses
  `SILTA_HOME=~/.silta`, and a custom home uses its full shell-quoted path.
  Default-home identity follows Core's `SiltaHome`, including filesystem aliases. Use the inbox's
  human-form `next` where it is a runnable command,
  otherwise a template keyed by item kind. Placeholders never decide for the human:
  nothing is pre-filled for drop or reject, and there's no `-F -`. An agent prompt
  ("Work on AC-14 in Acme. Read it with `SILTA_HOME=~/.silta silta --ws 'acme' task show
  'AC-14'`, then claim it with … `task start 'AC-14'`.") pins the home the same way, so an
  agent with its own `SILTA_HOME` still acts on the human's store. The app copies it and
  launches nothing (D4).
- **Layout:** `NavigationSplitView`, with native search in the toolbar placed before the
  inspector toggle. The toolbar belongs to the detail column and starts with a flexible
  spacer, so its controls sit at the window's trailing edge. The inspector is a 340 pt
  Sea glass card beside the content (`seaInspector`), not a system `.inspector` column,
  so it shares the window's shore. Dragging the gap before it resizes it between 300
  and 500 pt (double-click resets); the width is remembered, and at the minimum window
  width the Board lanes scroll sideways. Automated control runs (snapshots, driver runs)
  pin 340 pt; a hand-launched fixture keeps the human's width. The content
  starts with one large title and its count line (`navigationTitle` still names the
  window). The app accent is tide `#0B6E8E`, from the asset catalog.
- **Appearance:** System, Light or Dark, from View ▸ Appearance or Settings (⌘,),
  stored in defaults and applied app-wide from launch. Automated control runs keep the
  launch flags' choice; a fixture launched with `-SiltaDark` starts in dark.
- **Discussion (Paper "Discussion v1"):** the task inspector groups posts into threads:
  a root keeps its author's rail and its replies sit inside it. More than two replies
  fold to the newest. A post over four lines clamps with Show more. Resolved threads,
  which Core's normal read only counts, come from one Core read with it and fold to one
  line. Reply opens a box inside the thread that posts with `replyTo`; on an open
  question to the human it answers instead.
- **Sea glass surfaces:** an opaque shore gradient is the window background, under the
  system sidebar glass. Text sits on drawn panes and cards that are at least 85% opaque.
  Reduce Transparency makes them opaque and drops the gradient's glows; Increase
  Contrast adds borders. Colour roles: tide for selection, refs and actions; brass for
  proposed or waiting on you; kelp for done. App identity uses eight hues (Paper "App
  features v1": indigo, blue, violet, plum, rose, clay, brown, slate), never green, amber
  or teal. A test keeps every hue at least ΔE2000 10 from the status colours and the
  secondary ink and 9 from each other, and at 4.5:1 as text on a card, in light and dark;
  clay, brown and slate moved from the Paper values to pass. An app's colour is automatic
  from its slug, so adding an app never recolours another; with eight hues two apps can
  still share one, and the human then chooses from the sidebar app menu or the map's app
  inspector. The choice is stored only on this Mac, by workspace and slug, so a renamed
  app falls back to automatic; fixture runs store nothing.
- **App names:** where the app names an app or a connection's end to the human (sidebar,
  board, New Task, menus, inspectors, My work, Workspace and Docs), it shows the map's
  display name and falls back to the slug. Filters, `app:` refs, picker tags and help
  keep the slug.
- **App icon:** `App/SiltaApp/AppIcon.icon`, an Icon Composer document with flat
  light and dark layers in tide. Its design, geometry and regeneration steps are in
  [`app-icon.md`](../app-icon.md).

## Slices

| Slice | Scope | Depends on | Verify with |
|---|---|---|---|
| A1a (SI-154) | `SiltaAppSupport`: workspace list, human inbox and review tasks, board and task detail; shared v2 seed in DEBUG `SiltaAppSupport/Control/` with a `SiltaTestSupport` wrapper and release-isolation guard | — | `swift test` on the seed: task counts reconcile; models match `task ls`/`task show`/`inbox --for me`; Release package build excludes fixtures |
| A1b (SI-155) | Typed workspace-map read models and persistent `data_version` probe | A1a | Map counts and edges match the seed; probe sees an external CLI write and stays unchanged by reads |
| A2 (SI-145) | Running Debug app: sidebar, My work, copyable refs/commands, isolated fixture launch, store states and refresh; folds SI-175, SI-176 and A2c into one screen PR. SI-173 commands can land separately | A1a, A1b | Native view-model tests, Debug/Release builds, state and PNG checks; unlocked interaction follow-up |
| A3 | Board and task inspector | A2 | View-model tests on the seed, state and PNG checks; unlocked interaction follow-up |
| A4 | Workspace and connection inspector | A3 | View-model tests on the Acme seed, state and PNG checks; unlocked interaction follow-up |
| A5 | Docs read models and view: list, reader, revisions, paging, Comments; Changes with the doc triage command block (Accept and Reject buttons once the app writes) | A4, SI-126, SI-134 | Read-model and view-model tests on pending-only, archived, legacy-metadata docs and a doc over 400 lines; state and PNG checks; unlocked interaction follow-up |
| A6a (SI-196) | Sea glass restyle of the shell and all four screens (MVP v3) | A5 | View-model tests for header and chrome values; light and dark PNG checks of every screen; pending unlocked check of glass, Reduce Transparency and Increase Contrast |
| A6b (SI-197) | Workspace map: a pure, tested layout in `SiltaAppSupport` (columns, order, back edges, arrow-key neighbours) and a Map/List view with app, service and connection selection, an app/service inspector, Esc to clear, and a fit-to-pane zoom between 60% and 100% (no manual zoom yet) | A6a | Layout tests on the Acme seed, a 12-app map and cycles; geometry, map-content and selection tests; PNG checks of app, service and connection selection |

Delivery order is My work, Board, Workspace, then Docs: one screen per PR. A6a is the
one cross-screen exception, because it restyles the shared shell.
Follow the [workflow](../../AGENTS.md#workflow) and [review rules](../../AGENTS.md#reviews).
Use the test-first flow for logic and view-model tests for SwiftUI layout.
Use [AGENTS.md](../../AGENTS.md#keep-it-lean) for fault probes and PR size.
Add navigation, observable state and development hooks
only when a screen needs them. The [control-plane guide](../mac-app-control.md)
covers isolated fixtures, versioned model state and offscreen root PNGs. The
terminal driver can also exercise shared UI handlers and capture an owned window
when Screen Recording and the window session permit. Follow the
[dogfooding workflow](../../AGENTS.md#dogfooding) to submit the task before merge
and finish it after merge.

## Validation

Computer use never blocks a PR. Each PR records checks from tests, versioned
`state.json`, inspected snapshot PNGs and any real UI pass. Missing real UI checks
belong under **Pending unlocked check** and run later, without waiting or retrying
computer use. SwiftPM and hosted tests must run with a locked console; record the
one-time proof in the PR. Offscreen PNGs use the real root in `NSHostingView` with
`bitmapImageRepForCachingDisplay`/`cacheDisplay`; glass and vibrancy need the later
unlocked pass. Rendering limitations are disclosed and tracked separately.

- Read models are tested in-process on fixture stores with an injected clock and ids.
  That is deterministic and covered by the existing `swift test` in `verify.sh` and CI.
- Each command template runs in a fixture workspace with its placeholders filled,
  under `/bin/sh -c`, and must exit 0 with the expected state change. Unfilled
  placeholders must fail with no write and never wait for input.
- **CI** (A2 adds it with the Xcode project; the runner already has the pinned Xcode):
  - `SiltaAppSupportTests` run in the existing `swift` job. Read-model tests stay
    in-process except CLI parity and recovery replay checks; command-template tests
    also start processes. That job is CPU-bound and the slowest one, so A1 and each
    later slice report how much test time they add.
  - The `app` job runs `scripts/verify-app.sh` beside `swift` and `evals`; `verify`
    requires all three. Guards, lint and tool installation stay in `swift`. Locally,
    `scripts/verify.sh app` adds guards/lint; `full` includes native app verification.
  - `verify.sh app` runs `xcodebuild test` for `SiltaAppTests` (Debug), then
    `xcodebuild build` (Release). Release on every PR proves the DEBUG-only control code
    compiles out. Both runs:
    - use `-derivedDataPath .build/app/DerivedData` and `-clonedSourcePackagesDirPath`;
    - use `-onlyUsePackageVersionsFromResolvedFile` and the project's own
      `Package.resolved` for the root package dependencies (D18);
    - set `SWIFT_TREAT_WARNINGS_AS_ERRORS = YES` in the project, so local builds match;
    - sign with "Sign to Run Locally", so hosted tests need no certificate.
  - A test run proves nothing unless tests ran. `verify.sh app` fails when the result
    bundle reports zero tests, any skipped test or a missing `AppStartupTests` suite.
    Other suites rely on the nonzero-test and no-skip checks.
  - A guard with self-tests checks that every package pinned in both the project's and
    the root `Package.resolved` has the same pin, so the app never builds against a
    different GRDB than the `swift` job tested (D18).
  - Budget: the `app` job must finish before the slowest other job. If it doesn't,
    measure first, then move the Release build to the weekly run, which gives up the
    per-PR proof that DEBUG-only code compiles out. Path gating comes last: the filter
    must cover everything the project compiles or imports, including
    `Sources/SiltaCore/**` and `Sources/SiltaTestSupport/**` unless a guard proves `App/`
    imports neither, so it would skip few PRs. The weekly and manual runs always run
    the app.
  - Not in CI: XCUITest and screenshot approval. Signing and notarization (M5) belong to
    a separate tag-triggered release workflow.
- **Not verified until DF3:** whether the human uses the app daily.

## Risks

- **Version skew** between the dev app and an installed CLI from another commit.
  Mitigation: one install builds both from the same commit and replaces both only
  when both builds succeed; the app's version (About panel) is that commit; a newer
  store schema refuses. M5 removes the skew by bundling.
- **SiltaCore read paths built for the CLI** (bounded text, masking) may not suit the
  views. Add typed read queries to SiltaCore that the CLI can also use; never query
  tables from the app.
- **Copy-and-paste friction.** v1 accepts it; the writes plan removes it.

## Done when

- A1–A6 have merged.
- The app is used against the dogfood workspace for a week, and every mismatch with
  `silta` output found during that week is filed and fixed.
- The states sheet and dark mode match the designs.

Then record the app's read model and refresh rules in spec §17, and delete this file.
