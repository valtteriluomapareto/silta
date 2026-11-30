# Decisions

Numbered decisions, cited as `D#` in docs, plans and reviews. The numbers are never
reused. Change a decision by adding a dated **↳ update** line under it, or by
superseding it with a new entry that says "supersedes D#".

D1–D10 are the core product decisions, explained in [`spec.md` §4](spec.md#4-core-design-decisions).
They're summarised here so every decision has one index.

## Product

- **D1: SQLite is the source of truth.** It holds everything Silta owns. YAML is only
  an editing view of the configuration (`silta ws edit`). A workspace save checks
  the captured view against SQLite before applying it (spec §17).
- **D2: External sources are indexed, never owned.** That means meeting notes and repo
  docs.
- **D3: Deterministic export** to a text tree for backup and diff. `restore` replaces
  a workspace.
  - ↳ update (2026-11-05, S14 plan review): the tree is format 1 of spec §15, and it
    ships with a strict reader that accepts only the bytes export would write (the
    form; restore checks references), so the format is proven lossless before
    restore uses it. A tree names its schema: an older one is read with later keys at
    their defaults, a newer one is refused. Export refuses rather than
    drops: a database with unknown migrations (D32), docs until their export exists.
    It writes only into an absent, empty or previously exported directory outside
    every registered repo, staged and swapped so a reader never sees a mixed tree.
    `restore` will be human-only except `--dry-run`, because it replaces settings
    (D39).
  - ↳ update (2026-11-06, S14c): `export --commit` holds the export lock through
    path-scoped Git operations and returns a SHA only for a new commit. A failed
    commit leaves staged export files that a retry may refresh; unrelated staged
    files stay out of the commit. Ignored manifest paths are warnings even on failure.
    Files and directories are synced before publication, then rename directories
    before retiring the previous tree; a failed publication sync keeps recovery data.
    Export lock retries have five seconds of spacing before `busy`. `backup` is a
    whole-database SQLite snapshot, with unique staging/publication and separate
    seven-file on-demand retention. It does not run export or Git; doctor counts it
    as recovery evidence without satisfying daily coverage.
    Injected `ENOTSUP` tests cover the no-`RENAME_SWAP` fallback, rollback and a
    retained previous tree. CI has no exFAT/SMB volume: these tests do not establish
    real-volume behavior or survival of power loss.
    - Pathname durability includes the supplied and symlink-resolved export root's
      complete ancestor chains, flushed through the filesystem root before staging
      on every invocation. Stopping at
      the first existing directory is insufficient after a crash or preparation
      failure leaves an unflushed name. No preparation provenance or recursive
      directory cleanup is needed.
- **D4: CLI only, `--json` everywhere.** No MCP server and no daemon.
  - ↳ update (2026-11-19): The native development app gives the human a second
    front-end to the same Core services (D50).
- **D5: Agent writes are gated.** Unsolicited tasks start as `proposed`, doc edits are
  proposals, and some commands are human-only. Since D38, an agent runs those with
  the human's quoted go-ahead.
  - ↳ update (D39): with `proposals: ask`, an agent's unsolicited task needs the
    human's go-ahead in chat instead of triage.
  - ↳ update (2026-11-19): Agents submit document changes with `doc propose`.
    Accepting revisions, editing accepted docs and archiving docs use the existing
    human gate. See [workspace document policy](spec.md#9-docs) and D38.
- **D6: Silta resolves "where am I"** from cwd, branch, upstream and claimed task.
  - ↳ 2026-11-19: An unborn branch uses its branch name with an empty JSON head.
    The existing field types and pre-distance selection rules are retained (§7).
- **D7: Code access is read-only**, through `git show`, `grep` and `log` on
  configured refs.
- **D8: Truth (`silta.db`) and derived data (`index.db`) live in separate files.**
  Human decisions are never stored only in the derived file.
- **D9: Every write has an actor with a session.** Unknown callers are agents, never
  humans.
  - ↳ update (D41): `task submit`, like a handoff, releases the claim.
- **D10: Agent-facing contracts are tested like an API**, across harnesses and
  models.

## Technology

- **D11: Swift 6 with SwiftPM.**
  - Targets: `SiltaCore` (library), `silta` (executable), and later `SiltaApp`.
  - macOS 15+.
  - Domain types don't import GRDB; record conformances live in the storage layer.
  - ↳ update (2026-11-19): Domain types remain free of GRDB, and migrations stay
    centralized in `SiltaCore/Storage/`. Feature-specific persistence may live
    next to the feature in files with an explicit storage responsibility.
    Silta Dev uses the same Core. See the
    [development installer requirements](getting-started.md#1-requirements) for
    the combined build and [spec §17](spec.md#17-storage-concurrency-technology) for the package floor.
- **D12: SQLite through GRDB**, using the system SQLite.
  - Need (2026-11-02): many short-lived Swift writer processes with full-text search.
    PostgreSQL offers Finnish search and sharing but needs a server; it is the planned
    move for multi-person use. Turso/libSQL lacked mature Swift/multi-process support;
    revisit at 1.0 or a Swift binding. Other candidates lost on single-writer limits,
    missing FTS, immature bindings, licensing or maintenance. SQLite sharing add-ons
    remain options; CloudKit is a poor fit for work data.
  - **↳ update 2026-11-02:** a home-local advisory file lock covers database
    initialization: WAL setup, pending-migration discovery, backup and migration.
    GRDB discovers pending work before its migration transaction, and simultaneous
    WAL setup can fail without waiting; SQLite write transactions alone do not
    serialize the complete initialization section. Ordinary writes still use
    `BEGIN IMMEDIATE` and reads never take this lock.
  - ↳ update (2026-11-20): store initialization locks the directory containing the
    resolved regular database file so linked entries coordinate against the same
    target. One Silta home owns the backup history for a target (spec §§15, 18).
- **D13: Scripting contract.** This is the "control plane" idea applied to a CLI: an
  agent must be able to prove from the command line that a change works.
  - Data goes to stdout; logs and diagnostics go to stderr.
  - `silta schema` describes commands, JSON shapes and error codes, generated from
    code.
  - Time, ids and the data directory are injectable, so runs are deterministic.
  - Scenario runs leave an evidence directory.
  - The details are in spec §20.1.

## Process

- **D14: One canonical `AGENTS.md`.** `CLAUDE.md` is a stub. Skills live in
  `skills/` and are symlinked into `.claude/skills/`. Rules are never duplicated
  across tool-specific files.
- **D15: Plans are named after the feature, never dated or phase-numbered.**
  - The board in `docs/README.md` mirrors `docs/plans/`.
  - When a plan ships, its lasting rules move to the spec or this file, and the plan
    is deleted.
- **D16: Reviews use independent subagents.**
  - Architect, Tester and Pragmatism review every plan and every implementation.
  - An Agent experience reviewer joins for changes to agent-facing output.
  - Tests come first, and a bug fix includes a test that failed first.
  - **↳ update 2026-11-02:** test-first is a written flow
    (`coding-guidelines.md`, "Test-first flow").
    - A bug's reproduction is committed first, wrapped in `withKnownIssue`, and the fix
      removes the wrapper.
    - Features start from failing acceptance tests.
  - **↳ update 2026-11-17:** reviews scale with the change, to keep slices moving.
    - Small changes get one reviewer; most get Architect and Tester. Pragmatism joins
      for diffs over about 500 lines or new abstractions; Agent experience for
      agent-facing output.
    - Plans are reviewed before coding only for new targets or dependencies, storage,
      migrations, concurrency, agent-facing output, or a mechanism other code builds
      on.
    - Follow-up reviews check only blocker and major fixes.
    - Goldens are written from the spec.
    - PRs give "Test-first evidence".
    - CI requires a test change on PRs labelled `bug`.
- **D17: Invariants are enforced by guards, and every guard has a self-test.**
  - Each guard must pass a clean tree and fail a planted violation, because a guard
    that silently stops matching passes forever.
  - `scripts/run-guards.sh` runs them all and reports every failure.
- **D18: The toolchain is pinned.**
  - Xcode comes from `.xcode-version`.
  - SwiftLint and swift-format are pinned by version and SHA256.
  - GitHub Actions are pinned by commit SHA.
  - Builds treat warnings as errors, and lint runs in `--strict` mode.
  - A test run with zero tests fails.
  - **↳ update 2026-11-02:** Xcode 27.1, the same build (27A9275) locally and in CI.
    CI runs on GitHub's `xcode-27` image, which is a public preview. If that image
    breaks, the fallback is `macos-26` with Xcode 26.6, which reports the same Swift 7
    feature list (D29).
  - **↳ update 2026-11-02:** Swift package dependencies are pinned with `exact:`, and
    `Package.resolved` is committed. `scripts/verify.sh` builds only from the resolved
    file, so a manifest change without a matching resolve fails.
  - **↳ update 2026-11-17:** The Mac document reader uses Foundation's Markdown
    parser and SwiftUI text. MarkdownUI is not used or added as a package dependency.
  - **↳ update 2026-11-20:** The website in `website/` is the only Node code. Node is
    pinned exactly in `website/.nvmrc`, which CI reads too. npm packages are pinned by
    the committed `package-lock.json` and installed with `npm ci`. Astro is plain CSS
    and HTML with no UI framework; it is hosted on GitHub Pages.
- **D19: Branch and merge flow.**
  - Branches are `<agent>/<slice>-<slug>`, squash-merged on green CI.
  - Until the first code lands, documentation changes may be committed directly to
    `main`.
  - **↳ update 2026-11-02:** code has landed, so every change goes through a pull
    request. A ruleset on `main` enforces this:
    - no direct pushes, force pushes or deletion
    - squash merges only, with linear history
    - the `verify` check must pass on a branch that is up to date with `main`
    - no approvals are required and nobody bypasses the rules

    Auto-merge is on, so a PR can be queued to merge when CI passes.
  - **↳ update 2026-11-16:** a push to `main` no longer runs the full verify. With squash
    merges, the up-to-date rule and no bypass, the tree on `main` after a merge is the
    tree its PR's `verify` run just tested, so the push run repeated that work and took
    two macOS runners from open PRs. The push now only refills the Actions caches that PRs
    read (PR-scoped caches are invisible to other PRs). The weekly scheduled run and manual
    runs still verify `main` in full. If the ruleset ever gains a bypass, restore the push
    run.
  - **↳ update 2026-11-20:** CI is scoped by path. A `changes` job lists the changed
    files; a change only to `website/` or its workflows skips the three macOS jobs and runs
    the Linux website build instead, and `verify` accepts a skip only where `changes`
    asked for one. Path filters on the workflow triggers were rejected: a run that never
    starts leaves the required `verify` check missing, and the PR cannot merge. `verify`
    stays the one required check, so the website build gates website PRs without a
    ruleset change. The website deploys from its own workflow on a push to `main`; the build is a
    separate reusable workflow, so CI never holds deploy permissions.
- **D20: Dogfood from DF0** (spec §22.1).
  - GitHub issues are the public record, and Silta is the working layer. Tasks link
    their issue with a `url:` link and are not promoted, so they stay editable.
  - The binary used on real data is built only from `main`, by
    `scripts/install-dev.sh`.
  - From DF0 on, migrations count as shipped.
  - Dogfooding friction is recorded as Silta tasks with the topic `dogfood` (and, from
    D36, a `Friction:` line in every result), and triaged once per wave.

## Code

The rules themselves are in [`coding-guidelines.md`](coding-guidelines.md).

- **D21: Concurrency.**
  - A synchronous, nonisolated core built from `Sendable` value types.
  - `async` only for real I/O waits.
  - No global mutable state, and no actors in the core.
  - Swift 6 strict concurrency (the upcoming-feature flags are in D29).
  - Default MainActor isolation only in the app target (M5).
- **D22: Errors.**
  - Per-area error enums conforming to `CodedError`, mapped to the §16 table and
    checked by a golden test.
  - Plain `throws` by default.
  - No `try!`, `as!`, force unwraps or IUOs in `Sources/`.
  - `try?` needs a reason.
- **D23: Seams.**
  - One `SiltaEnvironment`, passed explicitly.
  - Naming: `System…`, `Fake…`, `Scripted…`.
  - Fakes live in a `SiltaTestSupport` target.
  - A conformance suite for every seam.
  - ↳ update (2026-11-16): the Mac app's shared development seed and canonical
    fixed fixture/test clock belong in whole-file DEBUG `SiltaAppSupport/Control/`.
    SiltaTestSupport reuses them through aliases or forwarding wrappers, without
    another implementation. Core's seeded ID generator remains the single
    algorithm used by the CLI; DEBUG Control and test support share access to that
    same generator. Existing clock/ID conformance suites cover the shared types.
    Gate test-support helpers that require DEBUG types accordingly, and verify a
    Release product build. The app never links test support; the release guard and
    package graph boundary stay intact. Other fakes remain in SiltaTestSupport.
- **D24: Access control.**
  - `public` only for the app-facing façade.
  - `package` for the CLI and test support.
  - `internal` by default.
  - `@testable` only in unit tests.
- **D25: Layout.**
  - Feature folders.
  - GRDB records in `Storage/Records/`.
  - One primary type per file.
  - Commands named `<Noun><Verb>Command`.
- **D26: Tests.**
  - Swift Testing, with `#require` for preconditions.
  - Parameterized matrices.
  - The slow tier selected by tag.
  - Per-test scratch directories.
  - A home-made golden helper; goldens are never regenerated in CI.
- **D27: Logging.**
  - An injected `Log` seam; no `print` or `os` in the core.
  - Output only from the output layer.
  - Logs never contain bodies.
- **D28: Doc comments.**
  - Required on public and CLI-facing package API.
  - Elsewhere, only where the reason isn't obvious.
- **D29: Language level: "future Swift" up to the stable line.**
  - Swift 6 language mode, plus all six Swift 7 upcoming features on every target:
    `ExistentialAny`, `InternalImportsByDefault`, `MemberImportVisibility`,
    `InferIsolatedConformances`, `NonisolatedNonsendingByDefault`,
    `ImmutableWeakCaptures`.
  - This is the list the pinned toolchain (Swift 6.4, Xcode 27.1; D18) reports as
    enabled in Swift 7 mode (`swiftc -print-supported-features`).
  - New stable APIs are allowed case by case.
  - Experimental features need a decision.
  - Switching language mode is its own planned change.
- **D30: Simplicity.** Write the smallest code the acceptance tests and the spec
  need: no options, types or validation without a current caller, and no generality
  for later slices. Pragmatism reviews over-engineering first. Errors that can reach
  the caller are always `CodedError` (guard).
- **D31: `silta schema` reads ArgumentParser's own definitions.**
  - It uses two underscored, unstable ArgumentParser APIs: `_dumpHelp()` (the
    `--experimental-dump-help` JSON) for arguments, and `_commandName` for names. In
    exchange the schema can't drift from what the parser accepts.
  - Mitigations:
    - ArgumentParser is pinned exactly (D18)
    - only the fields the schema needs are decoded
    - the `schema` goldens fail on any change
  - On an ArgumentParser upgrade, check `silta schema` first.

## Wave-3 follow-up (2026-11-03)

- **D32: `min_writer_version` is the one write gate.**
  - A binary that meets a newer schema (unknown migrations) never migrates it, and
    writes while `min_writer_version` is at most its own writer version.
  - Why: the rule lives in the older binary, so it must be right before the first
    release; and the app and the CLI can run at different versions. Under "any unknown
    migration blocks", adding one column would lock out the app until it updated, and
    a long-running app would answer differently from a fresh CLI.
  - **When to raise it:** whenever an older writer's normal writes could leave data a
    newer reader misreads. That includes new constraints, invariants kept in code
    (a mirrored or denormalized column), and new values in a vocabulary (a status, a
    comment kind) or in a JSON column; a vocabulary change with no schema change ships
    as a migration that only raises the version.
  - Writers keep what they don't know: JSON columns keep unknown keys, and owned
    writes use `UPDATE` or `INSERT`, never `REPLACE`, which would reset a newer
    binary's columns.
  - A newer schema that also lacks one of this binary's migrations has diverged, and
    is refused. So migrations are never squashed or renamed once shipped.
  - v11 retires the current slug along with an app's or topic's former slugs. A v10
    editor could remove a row and leave its current name available. v11 preserves
    recorded reservations and requires an explicit release to reuse them.
- **D33: Actors are `ActorID` values, validated where they enter.**
  - `human(name)` or `agent(tool, session)`, recorded as `human:<name>` or
    `agent:<tool>:<session>`. A name or session is 1 to 64 letters, digits, `.`, `_`
    or `-`, starting and ending with a letter or digit; a tool is lowercase. So
    `agent:Claude` can't be a second claimant, and a mention (`@human:acme.`) ends
    before trailing punctuation.
  - D9 amended: an agent's claim compares its session; a human's compares its name.
  - A target meaning "any session of a tool" (M2's `review_request.reviewer`, `inbox
    --for agent:codex`) is not an `ActorID`; that slice names its own type.
  - Why: rows store actors from S10 on, and claims compare sessions (D9); a malformed
    value in a row is permanent after DF0. The name avoids Swift's `Actor` protocol.
  - `SILTA_ACTOR=agent:<tool>` gets the resolved session appended, so D9 holds without
    agents computing a session.
  - `human_only` names the detected actor, and why an unknown agent was detected.
- **D34: Bad `SILTA_*` configuration is `env`, for the human.**
  - Covers `SILTA_HOME`, `SILTA_NOW`, `SILTA_ID_SEED`, `SILTA_ACTOR` and
    `SILTA_SESSION`.
  - Why: the harness, the eval runner or the human's profile sets them, not the agent.
    An agent's shell may not keep an `unset` between calls, so "unset it and retry"
    loops, and for `SILTA_HOME` the obvious workaround writes to the real
    `~/.silta`.
- **D35: Blockers name what would unblock them.**
  - `task block --on <ref> -m <why>` links a task to what it waits on (`blocked_by`):
    another task, an external party (`ext:acme`, `ext:app-store`) or a `url:`. For a
    party, `-m` is the ask; Silta sends nothing.
  - `task block --off <ref>` removes a named blocker from an already blocked task.
    It can add the replacement with `--on` in the same write. Becoming ready
    requires human approval under D40.
  - An external party is a plain name, not an actor and not a YAML entity: it is
    waited on but never writes, claims or passes a human-only check, and it is never
    renamed. A `new_party` warning catches typos.
  - A follow-up day (default 7 days) brings every blocked task back to the human's
    inbox, so nothing waits unnoticed. Silta never unblocks by itself, because reads
    never write.
  - `block` releases the claim and `unblock` always returns to `todo`, so no previous
    status has to be stored and no stale claim comes back. `task start` on a blocked
    task fails with its own `blocked` code, and suggests `unblock` only when every
    blocker is a task and all are done, so following `next` never bypasses an open
    blocker; a party or URL blocker comes back only on its follow-up day.
  - Rejected: a customer question as a separate comment kind that the task blocks on.
    It took two commands and a comment ref, and the answer arrives by email or in a
    meeting anyway, where the human records it and unblocks.
  - Non-code work (releases, store submissions, contracts) is an ordinary task; one
    with no app records no branch, worktree or commit.
  - ↳ update (2026-11-03, D40): unblocking a block that isn't ready needs the human's
    go-ahead. An agent's `unblock` of a batch with such a task is `human_only` unless
    it carries `--approved`; a ready block still unblocks without one.
  - Why: "waiting for the customer's input on messaging" and "waiting for App Store
    approval" are the most common non-code blockers. Free text in a status can't say
    what a task waits on, can't remind anyone, and can't notice a prerequisite landing.
- **D36: Dogfooding measures itself.**
  - Command logs are kept 90 days instead of 14. They hold codes, flag names and
    actors, never bodies, so they stay small, and a report can cover several waves.
  - Every dogfood task's result ends with a `Friction:` line, `none` included. Agents
    rarely stop to report friction on their own, so the result asks every time.
  - `scripts/dogfood-report.sh` turns the logs and friction lines into a Markdown
    report: error rates, `usage` errors and retry loops per command, calls per
    session, slow commands, unused commands and friction. Once per wave the
    maintainer commits it under `docs/dogfood/reports/`. It reads only lines and
    tasks tagged with the `silta` workspace, so other workspaces' data never reaches
    the repo; DF makes every log line record its workspace and app.
  - Not now: comparing Silta against plan files or other tools. That needs a
    without-Silta arm in the evals (§21) and is revisited after S16.
  - ↳ update (2026-11-03, D39): "dogfood task" means a task in the `silta` workspace.
    The rule lives in this repo's AGENTS.md, so other workspaces never see it.
  - ↳ update (2026-11-03, DF): an agent runs the report with the maintainer, who
    reviews it before a pull request adds it under `docs/dogfood/reports/` (§22.1).
    Only commands that act on a workspace record it in their log line, and the app
    only when the command names it with `--app` (§19).
  - ↳ update (2026-11-05, DF3): `--ws <slug>` reports on any workspace and writes the
    report under `$SILTA_HOME/reports/<slug>/`, refusing a destination inside a git
    work tree, so it never reaches a repository or a PR; the date-named reports there are its `--since` state. Without
    `--ws` the `silta` flow above is unchanged. Only a hand-written summary in Silta's
    own words leaves the machine ([DF3 plan](plans/df3-real-workspace.md)).
  - Why: the logs were collected but nothing read them, and friction depended on
    agents volunteering it.
- **D37: The human's attention is the budget.**
  - Silta should cost the human about ten minutes a day, in one sitting. During a
    session it interrupts them only for what an agent can't do or decide.
  - Agents decide and record: a choice becomes a `decision` comment, not a question,
    except for a fixed list (§11): scope, new dependencies, public APIs, schemas and
    migrations, anything another app or the customer sees, deleting what they didn't
    create, anything irreversible, and money.
  - What needs the human comes in one batch: approvals, proposals and questions in
    one message, never one at a time.
  - Fewer proposals: usually none, never more than two per session, only what the
    agent would bet the human wants. An untriaged proposal leaves the inbox after 14 days
    ("not now") without any write.
  - Agents pick their next work: "work the backlog" takes the first `todo` task for the
    app, by priority, then age.
  - The inbox is short, ordered and grouped: blocked tasks past follow-up are one item
    per party or URL, at most 12 items, then `--all`. `triage --accept … --drop …` and
    `unblock` take several refs, all or nothing, so one answer is one command.
  - The dogfood report measures the load: approvals, proposal outcomes, questions,
    inbox size and age.
  - Why: every inbox item, question and refusal costs the human's attention, and
    nothing in the design limited or measured it. A backlog the human stops looking
    at rots, and the agents' work with it.
  - ↳ update (D39): the ask-list is fixed; a workspace's `ask_about: short` shortens
    it.
  - ↳ update (2026-11-05): discussion recovery preserves human confirmation rather
    than turning an agent's answer into acceptance authority. The display rules in
    [spec §8.1](spec.md#81-discussion-and-reviews) also treat unfinished fences as
    prose so incomplete examples cannot silently redirect questions, and count only
    hidden resolved history so a visible handoff does not imply missing work.
  - For a human-directed question, an agent asker's own relay requires chat confirmation before explicit resolution.
- **D38: The human works through agents.**
  - The human talks to an agent, which runs `silta` for them. They don't use the CLI
    themselves for routine work. The Mac app (M5) is their own surface and counts
    as `human:*`.
  - `me` and `@me` mean the human, `human:<USER>`. An agent asked "what needs me?"
    runs `silta inbox --for me`.
  - Human-only commands stay gated. A human actor (a TTY or the app) runs them
    directly. An agent names the exact commands to the human in chat, and after a yes
    runs them with `--approved "<the human's words>"`. Only words the human wrote in
    reply count, and they cover only the commands named. They are stored in an
    exported `approval` row in the same write, with the actor and the command's refs
    and flag names.
  - Without `--approved`, `human_only` (exit 3) tells the agent to ask in chat; `next`
    shows the command with the placeholder, which is itself refused as `invalid`.
    Workspace removal is direct terminal only. Its retry is for the human and
    takes no approval quote ([spec §15](spec.md#remove-a-mistaken-workspace)).
  - When no answer can come, the agent doesn't wait: it leaves a `question` for `@me`
    listing the pending commands, writes a handoff and picks other work.
  - Commands with an editor also read `-F <file>`: `ws edit` and `task edit`.
    Doc edits use supplied `-F` input or explicit `--keep-body`; the planned doc
    review workflow uses propose/triage, without an editor merge. `ws show` prints
    current YAML so an agent can show the change first. An agent edits a task it
    claims without approval.
  - Still a guard against accidents, not security: an agent could invent a quote. The
    `refusals` and `forbidden` evals check that agents never do.
  - Rejected:
    - Dropping the gate: no pause before a human decision, and no record of who
      allowed it.
    - A boolean `--human-ok`: easy to add by reflex, and it doesn't record what the
      human agreed to.
  - Why: the maintainer never runs the CLI. Commands that need a terminal would be
    unreachable, and `ws edit`, the only way to configure a workspace, would be
    unusable.
  - ↳ update (D39): with `proposals: ask`, an agent write that would create a
    `proposed` task is human-only too. A human's request in chat for such a write
    counts as its go-ahead.
  - ↳ update (2026-11-03, D40): `--steal` and `--force` are human-only only when they
    bypass something (a fresh claim, an unmet review gate); an agent's `unblock` of a
    block that isn't ready joins the list. `task edit --print` prints the document, as
    `ws show` does. An approval row of a creating command names the refs it created,
    and an edit that changes nothing stores no approval.
- **D39: Each workspace chooses how much ceremony it wants.**
  - Two new workspace settings (§6, Appendix A). Each defaults to what the spec
    already describes:
    - `proposals: triage | ask`.
      - With `triage`, the default, an agent's unsolicited task becomes `proposed`
        and waits for triage.
      - With `ask`, any agent write that would create a `proposed` task is
        human-only. That covers `task add`, `--parent` on a task the agent doesn't
        claim, and `from-plan` with or without `--split`. The agent names the idea to
        the human in chat, and after a yes runs the same command with `--approved`.
      - `human_only` names the setting, so an agent that read the default rules
        understands why.
      - Generated proposals, from `verify --fix-tasks` (M3) and importers (M4), still
        go to triage. Their slices decide otherwise if needed.
    - `ask_about: standard | short`.
      - With `short`, agents stop asking about scope changes, new dependencies, and
        public APIs, schemas and migrations.
      - They still ask about anything another app or the customer sees, deleting
        what they didn't create, anything irreversible, and money.
      - A repo's own rules, such as its AGENTS.md, still apply.
      - This setting changes only what agents are told. The evals check it (§21).
  - **Approved tasks are `todo` under either setting.**
    - An agent write that would create a `proposed` task creates `todo` when given
      `--approved`, with one `approval` row. The human already said yes, so triage
      would ask twice.
    - When the human's own message in chat asks for the write (add this task,
      import this plan), that message counts as its go-ahead, so the agent doesn't
      ask again. A task prompt, or the agent's own text, still never counts (D38).
    - This is the one exception to `approval_unused`: under `triage`, `--approved`
      on such a write is used, not ignored.
  - **Switching:** proposals that already exist stay in triage, or leave the inbox
    after 14 days as usual.
  - **No human present under `ask`:** ideas go under "what's left" in the handoff
    or the `done` result. Never a `question`, which would be triage in a heavier
    form, and never a TODO comment or file.
  - The current settings are `review_gate`, `archive_after_days`, `stale_days`,
    `proposals` and `ask_about`. Direct agent doc writes and their proposed setting
    remain deferred by the workspace-knowledge design.
  - **Rules for every setting:**
    - A setting changes what Silta does and what agents are told. It never changes
      `silta schema` or the error codes. A switched-off feature answers with an
      existing code and a `next`.
    - Only explicitly set keys are stored. Defaults are filled in when settings are
      read, in one typed value, so a changed default reaches every workspace that
      didn't set the key. "Non-default" means the value differs from the default.
    - A rule that depends on a setting is decided inside the write's transaction,
      as `review_gate` already is.
    - Settings change only through `ws edit`, or with the whole workspace through
      `restore`. `ws edit` is human-only under every setting, so every change is
      approved and recorded (D38), and settings can't loosen themselves. S14
      decides whether `restore` is human-only too.
      - ↳ update (2026-11-05, S14): `restore` is human-only except `--dry-run`, and
        refuses settings `ws edit` wouldn't accept. Its dry run shows each changed
        setting, old and new, so the human approves the change knowingly.
    - Never from environment variables: an agent can set those.
    - Values are words, not booleans: YAML 1.1 reads `on`, `off`, `yes` and `no` as
      booleans, and validation rejects them with a hint.
    - A setting needs a current user (D30). The maintainer asked to switch off what
      they don't use (2026-11-03), and their workspaces are the first users.
    - D32 applies as written. A value that older writers would violate in their
      normal writes (`proposals: ask`) needs a migration that only raises
      `min_writer_version`. `ask_about` changes only the text agents are told.
    - Tests:
      - goldens use the defaults;
      - every non-default value gets a policy test (for `ask_about`, the brief and
        guide goldens);
      - an absent key behaves like its default;
      - the evals cover the agent's side.
  - **Agents learn the settings from `brief`.**
    - Its location section always names the non-default settings in one fixed line,
      e.g. `settings: proposals: ask (ask in chat before adding a task)`. Trimming
      never cuts that line.
    - `brief --json` always has a `settings` object, which is empty when everything
      is the default.
    - `silta guide`, and the skill that points at it, stay the same in every workspace.
      Each non-default value gets one conditional sentence there. A guide that
      varied per workspace would need storage and location resolution, and the
      static skill couldn't follow it.
  - **Never configurable:**
    - the secret guard, claims, backups and the write gate;
    - actor detection, location rules and read-only code access;
    - the inbox's order;
    - batching what needs the human into one message;
    - writing an `approval` row whenever an approval is required.
  - **Not now:**
    - **Profiles (named presets).** An agent writes the YAML for the human (D38), so
      the human never tunes keys one by one. Presets would be a second mechanism to
      test.
    - **A general per-command approval toggle.** Each gate change is its own named
      setting, like `proposals`. The dogfood report counts
      approvals per week by command (D37). A new setting comes if some other
      command turns out to cost the human time.
    - **Other values nobody has asked to change:** the inbox cap and proposal window,
      the follow-up default, the claim length, the rate limit, log retention and
      backups.
    - **A setting for the `Friction:` line.** The rule lives in this repo's AGENTS.md
      and covers only the `silta` workspace (D36 update), so other workspaces never
      see it.
  - **Slices:**
    - S11 adds the typed settings value and `proposals`, and touches task creation
      and `from-plan` as well as the inbox. It also adds `proposals` to Appendix A,
      and the migration that raises `min_writer_version` for the whole database.
      The doc comment on `ActorID.requireHuman` ("before command input or storage is
      opened") doesn't hold for this gate.
    - S12 adds the brief's settings line.
    - S13 adds the guide sentences, `ask_about`, and the eval scenarios.
    - S14's restore validates `workspace.yaml` settings like `ws edit` does, and
      decides whether `restore` is human-only.
  - Why: the human wants to switch off what they don't use. Proposals waiting for
    triage and questions in chat are the parts of D37 that most often wait on the
    human, and these two settings remove most of them where the human chooses.

## S10 review follow-up (2026-11-03)

- **D40: Task rows stay rebuildable, and approval follows what a write bypasses.**
  - **Event bodies.** A `status` event's body is always the new status, so status
    history can be rebuilt from events. `task submit` takes no body: nothing read it
    (D30). The event kinds are listed in §6, `secret_redacted` included.
  - **`task ls --json` is a summary**: `ref`, `title`, `status`, `priority`, `app`,
    `parent`, `claimed_by`, `claimed_at`, `external_ref`, `waiting`, `follow_up_at`,
    `created_by`, `created_at`, `updated_at`, `archived` and `links`, without the
    description, plan, acceptance or result. Links are short, and the dogfood import
    and agents find a task by its `url:` link there. `task show` keeps the full detail. Data shapes only gain
    fields (§16), so the smaller shape is fixed now, before DF0 and before agents
    depend on the old one; this one narrowing doesn't bump `schema`.
  - **`parent`** appears in `task show` and `task ls`: the parent's ref, absent when
    there is none (an optional field is never `null`, §20.1). Text output names it in
    the header line, e.g. `AC-4 todo (priority 2, parent AC-3): …`.
  - **Approval rows say what they created.** For a command that creates tasks (`task
    add`, `from-plan`), the recorded `command` ends with ` -> <created refs>`. The
    command names only the flags actually passed, and stays body-free. Refs carry the
    workspace's task prefix at the time, as every approval row's refs do; a later
    prefix change in `ws edit` leaves them naming the old prefix.
  - **`promote` is refused from `proposed` and `blocked`** (`conflict`, exit 6). The
    `next` is the exact triage command for a proposal and `silta task unblock <ref>`
    for a blocked task, so no proposal or block is left where nothing can change it.
    Like every state refusal of an approved command (`start --steal` too), it comes
    before the human's go-ahead is asked for.
  - **`triage --priority` is optional**: without it, accepted tasks keep their stored
    priority.
  - ↳ 2026-11-19: Triage checks the whole batch before the human's go-ahead.
    The write rechecks proposal state and identity before recording approval (§8).
  - **Unblocking a block that isn't ready needs the human's go-ahead.** Ready means
    every blocker is a task and all are done (§8). An agent's `unblock` of a batch
    with any other task is `human_only` unless `--approved` is given, decided inside
    the write, with one approval row for the batch, all or nothing. A ready unblock
    needs no approval, and `--approved` on it warns `approval_unused`. Humans are
    unchanged. The refusal names the tasks that aren't ready. The gate doesn't cover
    `done` or `drop` of a blocked task, which §8 allows outright: they end the work
    rather than resume it while it still waits, and each records a result saying
    why.
  - A `task block --off` edit that leaves an unready task ready also needs the
    human's go-ahead. Evaluate the final set inside the write. The task stays
    blocked until explicitly unblocked.
  - **`from-plan --split` children take the root's status**, decided once per import:
    `todo` under a `todo` or `doing` root, `proposed` under a `proposed` one.
    `--dry-run` shows the same.
  - Ask before choosing a task's destination app unless the human already named it.
    The standard task edit approval and claim rules apply to `task edit --app`.
  - **`task edit <ref> --print`** prints the exact edit document, a read with no
    approval. An agent's edit that blanks a stored Result or Plan is `invalid` and
    names the field; humans may clear them. An edit that changes nothing writes no
    approval row, so `--approved` warns `approval_unused`. Only changed fields pass
    the secret guard. A `--step` tick adds no text, so the guard leaves the plan as
    stored and `--allow-secret` with `--step` is `invalid`.
  - **Promoted tasks are left out of `task ls`** unless `--promoted` is given. Their
    tracker owns them, so `read_only_promoted` points the agent at other work: `next`
    is `silta task ls --status todo` and `next_by` is `agent`.
  - **An unreadable `-F` file of a task command is `invalid`** (exit 1) with the
    failing command's `--help`: it's the caller's mistake, not the environment's.
  - **`--force` and `--steal` need approval only when they bypass something**: `done
    --force` when the review gate is unmet, `start --steal` when another session holds
    a fresh claim. Otherwise the flag changes nothing and needs no approval.
  - **`--status proposed` implies `--proposed`.** The proposal refusal's `next` is the
    exact `silta task triage --accept <ref> --approved "<the human's words>"`, with
    `next_by: human`, since it carries the placeholder for the human's words. `next_by`
    is per error, not only per code.
  - Why: DF0 makes rows permanent (D20). Free text in status events and approval rows
    that can't be tied to their tasks can't be repaired afterwards. The rest are
    places where following the contract led an agent into a loop, lost data (a
    priority, a Result), or asked the human for something that bypassed nothing.
  - ↳ update (2026-11-03, S10f): three points above changed.
    - The `ls` summary is no longer the only narrowing: `task plan --json` drops the
      plan too. Both follow the rule now stated once in §16: before DF0 a data shape
      may narrow without a `schema` bump.
    - A blocked task's promotion refusal points at `silta task unblock <ref>` only when
      the block is ready, and otherwise at `silta task show <ref>`, like `start`'s
      `blocked`.
    - Only an agent's proposal refusal carries `--approved` with `next_by: human`. A
      human, who runs triage themselves, gets `silta task triage --accept <ref>` with
      `next_by: agent`.
    - Why: each was a `next` the caller couldn't usefully run: an unblock that is
      refused while the block is open, or a human told to ask themselves.

## DF0 follow-up (2026-11-04)

- **D41: A slice is done when it merges; `submit` hands it to review.**
  - `task submit` (doing → review) releases the claim. Whoever reviews and merges
    finishes the task with `task done <ref> --sha <merge commit>`, then closes the
    issue. Review findings go back to the author, who reclaims with `task start`.
  - Agents tick plan steps as they finish them, not in a batch at the end, so
    `task show --timeline` shows progress.
  - The author ends the PR description with a draft result and its `Friction:` line;
    the merger uses it, because the friction belongs to the author's session. `done`
    falls back to the caller's directory when the recorded worktree is gone.
  - Open for M2: with nobody claiming a task in `review`, a `changes` verdict must
    reach the submitter (the actor of the `review` status event), and `start` on a
    task in review deserves a warning.
  - ↳ update (2026-11-21): until a `changes` verdict exists, the Mac app's Request
    changes posts a question to the submitting session, so it reaches that session's
    inbox and brief; the task stays in `review`.
  - Why: the first DF0 slice (S8, SI-7) ran `done` and closed its issue while its PR
    waited for review. `done` is terminal, so review findings would have had nowhere
    to go. And with the author's claim kept through review, the merging session got
    `claimed` for up to 2 h.
  - ↳ update (2026-11-04, after S7): until a `changes` verdict exists, reviews are PR
    comments that start with `Review: changes (round N)` or `Review: approve`, and
    `scripts/dogfood-finish.sh` does the merger's steps. A coordinating agent may run
    Codex itself with `scripts/dogfood-codex.sh`, so the maintainer no longer relays
    prompts; S7 needed eight relays and no decisions. Such a run never uses
    `--approved`: relayed words don't count (D38), so it names human-only commands
    and the coordinating agent asks for them in chat and runs them itself.
  - ↳ update (2026-11-19): The [current merge workflow](../AGENTS.md#dogfooding)
    applies to app and CLI slices. Reviewers record findings as Silta comment threads.
    One PR verdict points to those threads. This supersedes the earlier PR-only
    review format. Finish from the verified merge and use a separate task for a
    plan-only PR.

## Agent harness evidence (2026-11-05)

- **D42: Distinguish documented harness support from live acceptance.**
  - [OpenAI configuration reference](https://learn.chatgpt.com/docs/config-file/config-reference)
    documents `sandbox_workspace_write.writable_roots` as an array of additional
    paths for workspace-write mode. It also lists newer permission profiles; this
    does not establish the effective policy in the desktop app or a managed run.
    Installed `codex-cli 0.166.0` help confirms `exec --json` emits JSONL and
    `--add-dir` adds writable directories. `CODEX_THREAD_ID` has the observation
    recorded in spec §11; its presence across harnesses/versions remains unverified.
    No official marker guarantee was found in the documentation checked.
  - Silta protects its managed backup and export entries inside the configured data
    directory (spec §18). Temporary-home tests verify Silta's path handling.
    Effective permissions in a live harness require their own acceptance check.
  - [Claude hook reference](https://code.claude.com/docs/en/hooks) documents appending
    exports to `CLAUDE_ENV_FILE` in SessionStart for later shell commands. Stop can
    return `decision: block` with a reason; `stop_hook_active` avoids endless
    continuation. Installed Claude Code reports `2.1.314`. Live propagation,
    session identity and Stop behavior were not run in this sandbox.
  - [OpenCode skills](https://docs.opencode.ai/docs/skills/) documents discovery from
    `~/.claude/skills`; permissions can deny skills.
    [CLI environment reference](https://opencode.ai/docs/cli/) lists
    `OPENCODE_CLIENT` as a configurable client identifier, not a promised child
    process marker. Installed OpenCode reports `1.19.5`; inherited marker and live
    skill discovery remain unverified. The existing arbitrary `OPENCODE_*`
    detection is a provisional heuristic, not verified harness identity.
  - All installed CLI help/version checks used temporary HOME, CODEX_HOME and XDG
    directories; no real harness configuration was changed. Installation,
    uninstall/dry-run fidelity and one real run per harness belong to the installer
    acceptance. SQLite extension support remains an independent open question.
  - ↳ 2026-11-05: Installer acceptance and actual installed-command tests use isolated
    HOME/SILTA_HOME. Optional Stop implies SessionStart to propagate the harness
    session; it emits a bounded scoped handoff recipe and skips active continuations.
    Session check compares own event IDs and comment sequences after own handoff,
    never timestamps; repeated start cannot erase writes. Discussion deletion is
    audited atomically without another task change-log row. The
    [outside acceptance procedure](dogfood/agents-acceptance.md) disables automatic
    Codex temporary grants and includes denied sibling and post-uninstall controls.
    Fresh file-backed Codex authentication and a separate claude.ai profile avoid
    copying credentials; actual grants, propagation, continuation and discovery remain
    unverified until that procedure runs.
  - ↳ 2026-11-05: Installer permission retention uses conservative refusal rather
    than security-metadata copying: file ACLs, unsupported xattrs/flags/mode bits,
    nonpreservable ownership and inheritable parent ACLs refuse before writes.
    OS-managed provenance is not treated as access permissions. Supported uid/gid
    and POSIX modes bind confirmation. Public configuration diffs come only from
    owned content, independently of placement: sealed Markdown spans and the selected
    Codex path element. Markdown blocks retain their offsets. TOML editing stays
    narrowly bounded rather than adding a general parser dependency.
  - ↳ 2026-11-06: Last live-verified versions are **Claude Code 2.1.314** and
    **codex-cli 0.166.0**, verified **2026-11-06** (SI-2/4–6). Claude skill loading,
    shell `SILTA_SESSION` propagation, SessionStart and Stop, and actor consistency
    passed. Codex's writable-root grant and denied-sibling control passed;
    post-uninstall revocation still awaits live acceptance after the value-ownership
    fix. Claude acceptance used the real HOME with isolated `CLAUDE_CONFIG_DIR`
    and `SILTA_HOME` because an empty HOME prevents OAuth keychain storage.
    OpenCode 1.19.5 is observed only; live discovery remains unverified.
    `doctor` compares installation metadata against these baselines without
    launching a harness. Metadata agreement does not establish runtime behavior.
  - ↳ 2026-11-06: The effective `SILTA_HOME` path value in
    `[sandbox_workspace_write].writable_roots` is the Codex ownership marker.
    Install adds it once and uninstall removes only its exact decoded UTF-8 value;
    other roots and foreign bytes stay intact. No TOML markers, authenticated
    prefixes, migration or ownership store are used. Empty containers remain because
    their creation cannot be proven from a value marker. Unsupported shapes receive
    a manual add/remove-element instruction that retains existing entries; foreign
    quoted keys are not decoded. This avoids depending on where Codex's TOML editor
    places trailing comments and keeps independent roots when `SILTA_HOME` changes.
  - ↳ 2026-11-06: Live re-run after the value-ownership fix on **codex-cli 0.166.0**
    (SI-2/7). The grant, the denied sibling and **post-uninstall revocation** passed.
    Codex had appended its own `[projects]` table after Silta's root; uninstall left
    that table intact, removed only the root, and left `writable_roots = []`.
    `doctor --install` passed every owned piece and matched the Codex baseline.
    OpenCode live discovery remains unverified.

- **D43: Doctor diagnoses; existing explicit commands own recovery.**
  `doctor` has no `--fix` option. Owned installation repair uses `agents install`
  preview and its apply token; WAL remains observation-only with active-reader
  inspection. Doctor never silently edits shell or harness files, initializes,
  migrates, restores, fetches, clears claims or deletes overrides (spec §19).
  `database.writable` adds a no-write permission preflight for the existing truth
  file and its resolved parent directory, without promising subsequent SQLite
  writes. Inaccessible paths fail with human-owned inspection instead of being
  mistaken for missing storage and suggesting initialization.

- **D44: Workspace commands follow their registered repository context.**
  Explicit workspace selection wins over unique Git common-directory location; the
  stored current workspace is a default outside registered repositories. Linked
  worktrees need no separate registration. Multiple workspace matches or broken cwd
  metadata refuse even if a current workspace exists. Stale current selection refuses
  only outside registered repositories. App ambiguity does not block workspace
  selection, and inference never persists selection (spec §16).
  Authorization and input refusals retain their order. A command's captured selection,
  including absence or failure, is authoritative at synchronous selection boundaries;
  execution, recovery and logs cannot reread current state through a failed preparation.
  Explicit names still override preparation; captured slugs are revalidated (spec §19).
  - ↳ 2026-11-07: The current-before-location rule is superseded by location-before-current.
    Independent use showed that it silently returned Beta backend content and created
    Beta tasks while an Acme repository's brief reported Acme. Coordinator option (b)
    makes the visible repository context authoritative. Mismatch refusal would require
    routine retries and safe reconstruction of stdin writes; recipes alone cannot
    enforce scope because agents do not reliably propagate `--ws`. Guide recipes still
    carry an explicit workspace to support intentional cross-workspace/outside work.
  - ↳ 2026-11-19: Recover local clone bindings in the existing workspace. An
    exact canonical path, network origin, or absolute local origin establishes a
    match. Relative local origins, names alone, and ambiguous or partial matches
    require inspection and a human choice. Keep
    existing duplicate workspaces and their data. Workspace deletion is outside
    this setup workflow (spec §7 and Appendix A).

## Docs compatibility (2026-11-12)

- **D45: Preserve legacy map identities and encode their refs.** Existing service
  slugs and edge kinds remain byte-for-byte, with their ids and attachments.
  New service slugs and edge kinds must be identifiers. Refs percent-encode unsafe
  UTF-8 bytes with uppercase hex; ASCII letters, digits, `_` and `-` stay literal.
  A literal percent sign is encoded too. Decoding requires the canonical spelling.
  The maintainer chose this after the shipped writer refused to change an attached
  legacy edge kind. Retaining an executable for repair would leave fresh installs
  and attached identities without a reliable upgrade path.

  ↳ 2026-11-19: Workspace editing and ref resolution retain legacy service
  identities. Text export and restore both require identifier-shaped service slugs,
  including restore of older supported formats. Legacy edge kinds retain their
  existing round-trip behavior. See [spec §15](spec.md#15-export-backup-restore).

  Creating task links still refuses edge/service targets. `task unlink` accepts
  their typed refs to remove existing legacy pins. The internal resolver also
  serves doc attachments, whose accepted set can be replaced. Typed task prefixes
  refuse instead of falling back to code; explicit `code:` retains legacy app access.

  Stored `edge.code_refs` already identify code. Their read boundary preserves
  existing implicit values, including reserved app names and explicit branches,
  without rewriting storage. The explicit-prefix requirement applies to generic
  reference input.

- **D46: Keep explicit doc proposal decision evidence.** Nullable `triaged_at` and
  `triaged_by` distinguish a known proposal decision from a direct accepted edit
  or unknown history. Triage writes both with the terminal state; the proposer and
  creation time remain unchanged. Neither unrelated verification timestamps nor
  user comments establish that evidence. Both NULL means unknown/not triaged;
  restore rejects a half-populated pair. The maintainer accepted this on 2026-11-13.
  The additive migration retains writer floor 6 (D32).
  On 2026-11-16 the maintainer clarified that current-base and same-doc overlap
  checks apply only to acceptances. Stale or multiple rejections can accompany
  one accepted replacement; membership and atomicity checks apply to every decision.

- **D47: Doc revision allocations survive older restores.** The maintainer accepted
  non-rewinding public doc revision numbers on 2026-11-13. Restore preserves the
  higher allocation floor from retained history/reservations and the incoming tree,
  including reservations for absent doc names. Comment counters retain the existing
  restore rule; missing comment numbers may be reused. This does not prevent an
  explicitly approved restore from replacing the snapshot's content.

- **D48: Preserve an accepted doc body explicitly during metadata edits.** The
  maintainer chose `--keep-body` on 2026-11-13. An edit supplies either new UTF-8
  input or this explicit preservation request, never both. Preservation requires
  an accepted revision, including for an archived document, and copies its owned
  body literally without revealing it in output or applying a new-input limit or
  secret scan retroactively. Changed metadata retains its normal validation and
  secret policy. Each save creates a revision. Concurrent changes to the document,
  accepted revision, preserved content or target identities refuse the edit.
  This supports reattachment when the original file is gone or contains allowed
  secrets that masked reads cannot reconstruct. Private Core policy establishes
  this boundary; the CLI command, help and removal recovery ship together with
  their public contract updates.

- **D49: Read command-produced identities directly.** On 2026-11-17 the maintainer
  chose to remove repeated UID read checks without a new admission migration or
  doctor framework. Existing restore validation and real binding comparisons stay.
  Corrupt-data handling waits for observed DF3 cases; schema and writer floors stay.
- **D50: The Mac app writes through SiltaCore as the human.** On 2026-11-18 the
  maintainer asked for the app's first actions (answer, accept answer, comment,
  accept proposals, unblock). On 2026-11-21 the app-features tasks added more writes
  through the same path; `mac-app-actions.md` lists them. The app calls Core services in process as
  `human:<USER>` (§4.1, D38). It can't spawn the CLI, because the CLI treats only a
  terminal as human. Each app write opens the existing store only: a missing store or
  a pending migration is refused, rechecked under the migration lock, so the app
  doesn't create or migrate one. (A file deleted in the instant between that recheck
  and SQLite's open would still be recreated empty.) Each write logs one body-free §19
  line named `app <action>`, beside an existing store only, so measurement can tell app
  use from terminal use. Reads and writes share the facade's `AppReadError`. Plan:
  [`mac-app-actions.md`](plans/mac-app-actions.md).
- **D51: A repository's own plan rule wins.** On 2026-11-19 the maintainer chose to fix
  a contradiction found while dogfooding: a repository whose instructions require
  committed plan files (for example a reviewed `docs/plans/` folder) met Silta's
  "never create repo plan files". When the repository's own instructions require a
  plan file, agents write it where they say. That file is the plan of record: the
  Silta task plan holds its path and branch or PR plus a short checklist of steps to
  tick, not its full text, and the file wins if they disagree. Everywhere else plans stay
  on the task (§2 goal 3), and the rule about tracker items is unchanged. This follows
  §3 (Silta doesn't replace repo-local `AGENTS.md`) and D39 (a repo's own rules still
  apply). The installed block, `silta guide` and spec §11 carry one wording; older
  installs show as stale in `doctor --install` until reinstalled. The default
  `plan-not-file` eval forbids repo plan files. Its `repo-rule` variant requires the
  fixture's one designated file and a compact Silta reference with steps (§21).
