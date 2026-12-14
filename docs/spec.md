# Silta — local project context & backlog for agents

## Name

*Silta* is Finnish for **bridge**. It means four things here:

1. ***Komentosilta*, a ship's command bridge.**
   - It's where the watch stands, the log is kept, the charts are read and the
     captain signs off.
   - Each agent session "comes onto the bridge", gets the picture, works its watch
     and hands over.
   - You're the captain, and the macOS app is your view of the bridge.
2. **A bridge across space.** It connects repos and branch-apps: a mobile app ↔
   the API branch of a platform repo ↔ a sales portal. The agent sees across without
   leaving its side.
3. **A bridge across time.** It connects sessions that never meet. This is
   *vahdinvaihto*, the change of watch: handoffs, results and decisions carry the
   work forward.
4. **A bridge between worlds.** It connects:
   - Finnish meeting talk and English code
   - humans and agents
   - Claude, Codex and OpenCode
   - what's in your head and what's written down

In documentation, the ship vocabulary is welcome: "come onto the bridge", "change of
watch", "the log". CLI commands stay plain (`silta brief`, `silta task add`), because
models act most reliably on ordinary words.

**Identifiers** follow the personal-app scheme used by Poimi and Photo Export:

| Thing | Value |
|---|---|
| Product / development app | Silta, `Silta Dev.app` |
| CLI | `silta` |
| Development app bundle ID | `fi.silta.mac.dev` |
| Planned distribution bundle ID and OSLog subsystem | `com.valtteriluoma.silta` |
| Planned M5 change notification | `com.valtteriluoma.silta.changed` |
| Data directory | `~/.silta` (override: `SILTA_HOME`) |
| Environment variables | `SILTA_HOME`, `SILTA_ACTOR`, `SILTA_SESSION`; for tests and scenarios: `SILTA_NOW`, `SILTA_ID_SEED`, `SILTA_SLOW_TESTS` (§20.1) |
| Copyright | Valtteri Luoma |

Silta is a personal project. The data of the projects you use it on stays in your
local database and in exports you control. It never goes into the Silta repo, its
fixtures or its evals. Examples in this spec use a fictional workspace, **Acme**.

## 1. Problem

Real project work often spans:
- several repos, and sometimes one repo holds several *apps* on different long-lived
  branches
- meeting notes in a separate repo
- knowledge about external services and release flows that lives mostly in one
  person's head

A new agent session starts blind. An agent in the Flutter app doesn't know which
backend branch serves it, what was decided in last week's meeting, or what work is
already planned. Today's workarounds are copy-pasting context, filling the team's tracker
(Azure DevOps, Jira, GitHub Issues) with agent-created work items, or leaving plan files
in product repos.

## 2. Goals

1. **One command gives any agent the picture** for where it's working: the task it's
   on, the app, neighbouring apps, open work and recent decisions, within a small
   token budget.
2. **Docs live in the app**, not in per-project repos. One tool, many workspaces
   (one per project or engagement).
3. **Local backlog** that agents read and write instead of the team tracker or plan files.
   Plans are stored *on the task*. When a repository's own instructions require a plan
   file, that file is the plan of record, and the task holds its path and branch or PR
   plus the steps to tick (D51).
4. **Read other apps' code safely**, including branch-as-app repos, without checkouts.
5. **Link meeting notes to apps and topics**, so decisions can be found from code.
6. Works for **Claude Code and Codex** through a plain CLI, and is **measurably
   usable by other harnesses and models** (§21).
7. **Tasks are discussable, like a small GitHub issue**: questions, answers, decisions,
   handoffs, and (M2) reviews with verdicts.
8. **Useful within 15 minutes of install**, and cheap enough to keep using.

## 3. Non-goals

- Not a replacement for the team's tracker. The tracker stays the record of committed
  work; `silta` is the working layer underneath it (§8).
- Not a general wiki or a copy of code. Docs point at code. They don't restate DTOs,
  routes, config keys or folder layouts.
- Never stores secrets. It stores *where* a secret lives (§18).
- No server, no sync in v1. Single user, local machine.
- No MCP server and no daemon (D4).
- No reactions or social features. Discussion is for getting work done.
- Doesn't replace repo-local `AGENTS.md`/`CLAUDE.md`. Facts about one repo stay in
  that repo; `silta` holds what spans repos or lives outside them.

## 4. Core design decisions

| # | Decision | Why |
|---|---|---|
| D1 | **SQLite is the source of truth** for everything `silta` owns. Humans edit configuration as YAML (`silta ws edit`), which is validated and applied to the DB. | Relations and queries are first-class; YAML is just an editing view. |
| D2 | **External sources are indexed, never owned.** Meeting-note folders and repo docs are read-only and re-indexed on change. | Notes stay the output of whatever produces them; repo docs stay in repos. |
| D3 | **Deterministic export** to a text tree for backup and diff. `silta restore` replaces a workspace from it. | A `.db` file can't be diffed or reviewed; the export can. |
| D4, D50 | **Shell CLI for agents and a native development app for people.** | Agent harnesses use the CLI's `--json` contract. Both front-ends share SiltaCore. MCP and a daemon remain outside the current scope. |
| D5 | **Agent writes are gated.** Unsolicited agent tasks start as `proposed`. Agent doc changes are proposed revisions or human-approved edits (D38). Human-only commands need the human's go-ahead (D38). | Prevents spam and rot by default, without blocking work the human asked for in chat (§8). |
| D6 | **`silta` resolves "where am I"** from cwd, git branch, upstream and claimed task (§7). | Agents shouldn't need to know which branch is which app. |
| D7 | **Code access is read-only** via `git show`/`grep`/`log` on configured refs. | No checkout means you can't edit the wrong branch. |
| D8 | **Truth and derived data in separate files.** `silta.db` holds plain tables only, including every human decision. `index.db` holds search, caches and verify results, and can be deleted at any time. | The search engine and indexes can change without risk to data people wrote. |
| D9 | **Every write has an actor with a session.** Unknown callers count as agents, never as humans (§11). | Claims, inboxes, rate limits and human-only rules depend on it. |
| D10 | **Agent-facing contracts are tested like an API**: the guide, `--json` shapes, exit codes and error hints, across harnesses and models (§21). | Agents are the main users. Regressions in wording are real bugs. |

Later decisions (D11 onward: technology, the scripting contract, and process) and any
updates to these ten are in [`decisions.md`](decisions.md). Two shape the whole tool:
- **D37: the human's attention is the budget.** Silta should cost the human about ten
  minutes a day, in one sitting.
- **D38: the human works through agents.** The human talks to an agent, which runs
  `silta` for them. Only the Mac app (M5) is the human's own surface.

## 4.1 Architecture

```
  Agent sessions (Claude Code, Codex, OpenCode…)             You
        │ shell tool                                          │
        ▼                                                     ▼
  ┌────────────┐  short-lived, one process          ┌──────────────────┐
  │  silta …     │  per command                       │  Silta.app (M5)    │
  │  (CLI)     │  actor: agent:<tool>:<session>     │  actor: human    │
  └─────┬──────┘                                    └────────┬─────────┘
        └──────────────────────┬─────────────────────────────┘
                               ▼
  ┌───────────────────────────────────────────────────────────────────────┐
  │ SiltaCore (Swift package, no UI/CLI imports)                             │
  │  Services  Tasks · Comments/Reviews · Docs · Brief (+ rendering)       │
  │            Search · Index · Verify · Export/Restore · Location         │
  │  Policy    actor rules · secret guard · gates · rate limits            │
  │  Storage   GRDB records (extensions) · DatabaseMigrator · leases       │
  │  Adapters  GitRunner (read-only, sanitized) · NotesParser · Notifier   │
  └──────────────┬─────────────────────────────────────┬──────────────────┘
                 │ SQLite (WAL)                         │ git show/grep/log
                 ▼                                      ▼
       ~/.silta/silta.db (truth)                  ~/work/acme/* repos + worktrees
       ~/.silta/index.db (derived)              ~/notes (indexed)

  every write (from M5) → notify_post("com.valtteriluoma.silta.changed") → Silta.app refreshes
```

- **One core, thin front-ends.** All rules live in `SiltaCore`, including brief
  rendering (text and JSON), because the hook, the CLI and the app all use it. The
  front-ends parse input, call a service with an actor, and render the result.
- **Engine-free domain.** Domain types stay free of GRDB and migrations stay
  centralized. Storage can use feature-local record extensions and queries in
  explicit persistence files. See [D11](decisions.md#technology).
- **The database is the integration point.** The CLI and the app never talk to each
  other, and agents don't need the app running.
- **One version.** From M5 the CLI ships inside the app bundle
  (`Silta.app/Contents/Helpers/silta`). Every write transaction checks
  `min_writer_version` (§17).
- **Data directory.** `SILTA_HOME` (default `~/.silta`) relocates everything. Tests and
  evals use it, and the real data is never touched. Private reports live in
  `$SILTA_HOME/reports/<slug>/` (§22.1).

## 5. Concepts

- **Workspace**: one project or engagement, with a task prefix (`AC`).
- **Repo**: a local clone. Worktrees resolve to their main repo.
- **App**: something deployable: `repo + ref (+ optional subpath)`, with an optional
  prod ref. One repo can hold several apps. For each ref, one app is **primary**;
  subpath apps (e.g. `crm-ui`) share a ref with a primary app.
- **Environment, Service, Edge**:
  - an environment is where an app is deployed (test or prod)
  - a service is an external system
  - an edge says which app calls which app or service

  All three are edited only as YAML sections (`silta ws edit`).
- **Topic**: a stable theme slug with aliases in any language (the glossary).
- **Task**: a backlog item with plan, result, comments and links.
- **Comment**: a post on a task or a doc revision. Its kind is one of `comment`,
  `question`, `answer`, `decision` or `handoff`. Threads can be resolved.
  The asker or current task claimer may accept an answer; acceptance resolves the
  thread and records the accepting actor.
- **Review** (M2): a comment with a verdict on a subject (the task's diff, a plan
  revision, or a doc revision), with line comments.
- **Doc** (M2): a versioned markdown document owned by `silta`.
- **Source**: a folder that is indexed: meeting notes or repo docs.
- **Actor**: `human:<name>`, `agent:<tool>:<session>` or `agent:unknown:<session>`.
- **External party**: someone or something outside Silta that work waits on, such as a
  customer, another team or an app store: `ext:acme`. A party is waited on but never
  acts, so it is not an actor. Parties are plain names, not edited in the YAML and
  never renamed; a service (above) is a system the code calls (D35).

### 5.1 Reference grammar

Bare task ids are accepted wherever a task is expected. The grammar is used in arguments
and JSON. [[links]] in bodies are not resolved. Parsing a reference does not imply
its target exists or is supported by a command.

| Ref | Example | Notes |
|---|---|---|
| Task | `AC-12` | `task:AC-12` is also accepted |
| Comment | `AC-12/3` | the 3rd comment on AC-12 |
| Doc / revision / comment | `doc:mobile-auth-flow`, `doc:mobile-auth-flow@4`, `doc:mobile-auth-flow@4/2` | Stored refs resolve |
| App, topic | `app:platform-api`, `topic:messaging` | |
| Edge | `edge:platform-api/service:push/sdk` | Map attachment target; task links do not accept edges |
| Service | `service:push` | Map attachment target; task links do not accept services |
| Code | `platform-api:src/Api/Controllers/AuthController.cs#L40-52` | `code:` prefix optional except for apps named doc, edge or service; `@<ref>` after the app picks another branch: `platform-api@feature/x:path` |
| Commit | `code:platform-api@0123456789abcdef0123456789abcdef01234567` | Task link and task list search accept 40 or 64 hexadecimal digits. Stored as a code ref with a literal dot path. |
| Plan lines | `plan@3#L12-18`, `plan#L12` | latest revision when `@n` is omitted |
| Diff lines | `diff:lib/push/categories.dart#L88`, `#-L88` for the old side | relative to the task's review subject |
| Note | `note:notes/projects/acme/2026-10-26-weekly-status.md` | |
| URL | `url:https://dev.azure.com/…` | |
| External party | `ext:acme` | 1–64 lowercase letters, digits and `-`, starting and ending with a letter or digit; something a task waits on, never an actor |

Map refs encode service slugs and edge kinds with uppercase UTF-8 `%HH`, leaving
ASCII letters, digits, `_` and `-` literal. Input must match its decoded value's
canonical encoding exactly. A literal percent sign is encoded too; service edge
targets retain their `service:` discriminator. Typed prefixes never fall back to
code refs when missing or unsupported by a command. Stored code fields are
already typed as code and keep interpreting retained implicit values.

`silta guide refs` prints this table. Reference examples are checked against the core resolver.

## 6. Data model

Timestamps are ISO-8601 UTC with milliseconds. Ordering ties are broken by `id`.
Time comes from an injected `Clock`; ULID timestamps round to the nearest millisecond.
Every owned row has a `uid` (a ULID) used by
export and restore, and kept for a future sync or Postgres move. Owned entities
reference each other by **foreign keys**; strings appear only for external things
(notes, code, URLs).

### `silta.db` (truth)

```sql
CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT NOT NULL);
  -- 'min_writer_version', 'change_seq', 'last_backup_day', 'current_workspace'
  -- current_workspace is the fallback workspace slug saved by ws use.

CREATE TABLE workspace (
  id INTEGER PRIMARY KEY, uid TEXT NOT NULL UNIQUE,
  slug TEXT NOT NULL UNIQUE,                  -- 'acme'
  name TEXT NOT NULL,
  task_prefix TEXT NOT NULL UNIQUE,           -- 'AC'
  settings TEXT NOT NULL DEFAULT '{}'         -- JSON (D39): review_gate, archive_after_days, stale_days, proposals, ask_about
);

CREATE TABLE repo (
  id INTEGER PRIMARY KEY, uid TEXT NOT NULL UNIQUE,
  workspace_id INTEGER NOT NULL REFERENCES workspace(id),
  slug TEXT NOT NULL, remote_url TEXT, default_ref TEXT,
  UNIQUE (workspace_id, slug)
);
CREATE TABLE repo_path (                      -- machine-local; not exported
  repo_id INTEGER PRIMARY KEY REFERENCES repo(id),
  path TEXT NOT NULL UNIQUE,                  -- canonical (realpath, case-folded on case-insensitive volumes)
  fetched_at TEXT
);

CREATE TABLE app (
  id INTEGER PRIMARY KEY, uid TEXT NOT NULL UNIQUE,
  workspace_id INTEGER NOT NULL REFERENCES workspace(id),
  slug TEXT NOT NULL, previous_slugs TEXT NOT NULL DEFAULT '[]',
  name TEXT NOT NULL,
  repo_id INTEGER NOT NULL REFERENCES repo(id),
  ref TEXT NOT NULL, prod_ref TEXT, subpath TEXT,
  is_primary INTEGER NOT NULL DEFAULT 1,      -- one primary per (repo, ref, subpath IS NULL)
  stack TEXT, summary TEXT,
  lifecycle TEXT NOT NULL DEFAULT 'active',   -- active | legacy | dead
  UNIQUE (workspace_id, slug)
);
CREATE UNIQUE INDEX app_primary_ref ON app(repo_id, ref) WHERE is_primary = 1 AND subpath IS NULL;
CREATE TABLE environment (id INTEGER PRIMARY KEY, uid TEXT NOT NULL UNIQUE,
  app_id INTEGER NOT NULL REFERENCES app(id), name TEXT NOT NULL, url TEXT, deploy TEXT, notes TEXT);
CREATE TABLE service (id INTEGER PRIMARY KEY, uid TEXT NOT NULL UNIQUE,
  workspace_id INTEGER NOT NULL REFERENCES workspace(id), slug TEXT NOT NULL, name TEXT NOT NULL,
  summary TEXT, secrets_location TEXT, UNIQUE (workspace_id, slug));
CREATE TABLE edge (id INTEGER PRIMARY KEY, uid TEXT NOT NULL UNIQUE,
  workspace_id INTEGER NOT NULL REFERENCES workspace(id),
  from_app_id INTEGER NOT NULL REFERENCES app(id),
  to_app_id INTEGER REFERENCES app(id), to_service_id INTEGER REFERENCES service(id),
  kind TEXT NOT NULL, summary TEXT NOT NULL, code_refs TEXT NOT NULL DEFAULT '[]',
  CHECK ((to_app_id IS NULL) <> (to_service_id IS NULL)));

CREATE TABLE topic (id INTEGER PRIMARY KEY, uid TEXT NOT NULL UNIQUE,
  workspace_id INTEGER NOT NULL REFERENCES workspace(id),
  slug TEXT NOT NULL, previous_slugs TEXT NOT NULL DEFAULT '[]',
  name TEXT NOT NULL, summary TEXT, status TEXT NOT NULL DEFAULT 'active',
  UNIQUE (workspace_id, slug));
CREATE TABLE topic_alias (
  workspace_id INTEGER NOT NULL REFERENCES workspace(id),
  topic_id INTEGER NOT NULL REFERENCES topic(id),
  alias TEXT NOT NULL,                        -- stored NFC, lowercased
  PRIMARY KEY (workspace_id, alias));

CREATE TABLE seq_counter (scope TEXT PRIMARY KEY, next INTEGER NOT NULL);
  -- 'task:<workspace_id>', 'doc_rev:<workspace_id>:<slug>', 'comment:doc_rev:<id>'; see §17

CREATE TABLE task (
  id INTEGER PRIMARY KEY, uid TEXT NOT NULL UNIQUE,
  workspace_id INTEGER NOT NULL REFERENCES workspace(id),
  seq INTEGER NOT NULL,                       -- AC-<seq>
  title TEXT NOT NULL,
  type TEXT NOT NULL DEFAULT 'feature',       -- feature | bug | chore | spike | question
  status TEXT NOT NULL,                       -- proposed | todo | doing | review | blocked | done | dropped
  priority INTEGER NOT NULL DEFAULT 2,
  description_md TEXT NOT NULL DEFAULT '',
  plan_md TEXT NOT NULL DEFAULT '',           -- current plan; checklist items '- [ ]' are steps
  plan_rev INTEGER NOT NULL DEFAULT 0,
  acceptance_md TEXT NOT NULL DEFAULT '',
  result_md TEXT,
  parent_id INTEGER REFERENCES task(id),
  app_id INTEGER REFERENCES app(id),          -- primary app, used for location and brief
  claimed_by TEXT, claimed_at TEXT,           -- actor incl. session; heartbeat on each write by the claimer
  branch TEXT, worktree TEXT,                 -- set on start
  done_sha TEXT, done_branch TEXT, done_dirty INTEGER,
  archive_override TEXT,                      -- NULL (auto) | 'archived' | 'kept'
  follow_up_at TEXT,                          -- blocked: the UTC day to chase the blocker (D35)
  external_ref TEXT,                       -- promoted, e.g. "ado:4711" or "gh:owner/repo#12"; read-only in silta
  created_by TEXT NOT NULL,
  created_at TEXT NOT NULL, updated_at TEXT NOT NULL, closed_at TEXT,
  UNIQUE (workspace_id, seq)
);
-- "archived" is computed: archive_override = 'archived'
--   OR (archive_override IS NULL AND status IN ('done','dropped') AND closed_at < now - archive_after_days)

CREATE TABLE task_plan_rev (id INTEGER PRIMARY KEY, task_id INTEGER NOT NULL REFERENCES task(id),
  rev INTEGER NOT NULL, body_md TEXT NOT NULL, actor TEXT NOT NULL, created_at TEXT NOT NULL,
  UNIQUE (task_id, rev));

CREATE TABLE task_event (id INTEGER PRIMARY KEY, task_id INTEGER NOT NULL REFERENCES task(id),
  actor TEXT NOT NULL, kind TEXT NOT NULL,    -- created | status | field | plan | step | claim | link | promote | block | unblock | handoff | discussion | secret_redacted
  body TEXT, created_at TEXT NOT NULL);       -- a status event's body is always the new status (D40)
  -- claim: NULL on start; 'released <comment-ref>' for a handoff release.
  -- handoff: the comment ref when no claim was released.
  -- discussion: 'resolved <root-ref>', 'reopened <root-ref>' or 'accepted <answer-ref>', once per change.
  -- A comment's secret_redacted event body is that comment's ref, never its content.
CREATE INDEX task_event_task ON task_event(task_id, kind);

CREATE TABLE comment (
  id INTEGER PRIMARY KEY, uid TEXT NOT NULL UNIQUE,
  task_id INTEGER REFERENCES task(id),
  doc_rev_id INTEGER REFERENCES doc_rev(id),
  seq INTEGER NOT NULL,                       -- per target
  thread_id INTEGER REFERENCES comment(id),   -- NULL for roots
  kind TEXT NOT NULL,                         -- comment | question | answer | decision | handoff | review
  verdict TEXT,                               -- review: approve | changes | comment
  subject TEXT,                               -- review: 'diff:<base>..<head>' | 'plan@3' | 'doc@4'
  anchor TEXT, anchor_sha TEXT, anchor_snippet TEXT,  -- (M2) quoted lines kept for orphaned anchors
  body_md TEXT NOT NULL,
  mentions TEXT NOT NULL DEFAULT '[]',        -- JSON array of actors, parsed from @…
  accepted INTEGER NOT NULL DEFAULT 0,        -- answer accepted by the asker or current task claimer
  actor TEXT NOT NULL,
  resolved_at TEXT, resolved_by TEXT, deleted_at TEXT,
  created_at TEXT NOT NULL,
  CHECK ((task_id IS NULL) <> (doc_rev_id IS NULL))
);
CREATE UNIQUE INDEX comment_task_seq ON comment(task_id, seq) WHERE task_id IS NOT NULL;
CREATE UNIQUE INDEX comment_doc_seq  ON comment(doc_rev_id, seq) WHERE doc_rev_id IS NOT NULL;

CREATE TABLE review_request (                 -- (M2)
  id INTEGER PRIMARY KEY, task_id INTEGER NOT NULL REFERENCES task(id),
  reviewer TEXT NOT NULL,                     -- 'agent:codex' (any session) | 'human:valtteri'
  subject TEXT NOT NULL, requested_by TEXT NOT NULL, created_at TEXT NOT NULL,
  taken_by TEXT, taken_at TEXT,               -- lease, TTL 30 min
  done_at TEXT);

CREATE TABLE doc (id INTEGER PRIMARY KEY, uid TEXT NOT NULL UNIQUE,
  workspace_id INTEGER NOT NULL REFERENCES workspace(id),
  slug TEXT NOT NULL, previous_slugs TEXT NOT NULL DEFAULT '[]',
  title TEXT NOT NULL, kind TEXT NOT NULL, owner TEXT,
  current_rev INTEGER, verified_at TEXT, archived INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL, updated_at TEXT NOT NULL, UNIQUE (workspace_id, slug));
CREATE TABLE doc_rev (id INTEGER PRIMARY KEY, uid TEXT NOT NULL UNIQUE,
  doc_id INTEGER NOT NULL REFERENCES doc(id), rev INTEGER NOT NULL,
  base_rev INTEGER,                           -- the revision this proposal was written against
  body_md TEXT NOT NULL,
  title TEXT, kind TEXT, about_refs TEXT,      -- revision metadata; NULL when legacy history is unknown
  about_targets TEXT,                        -- kind/UID snapshots; NULL when identity is unknown
  source_task_id INTEGER REFERENCES task(id),
  triaged_at TEXT, triaged_by TEXT,            -- both NULL: direct edit or unknown decision
  state TEXT NOT NULL,                        -- proposed | accepted | rejected | superseded
  actor TEXT NOT NULL, message TEXT, created_at TEXT NOT NULL, UNIQUE (doc_id, rev));

CREATE TABLE doc_verification (
  id INTEGER PRIMARY KEY, uid TEXT NOT NULL UNIQUE,
  doc_rev_id INTEGER NOT NULL REFERENCES doc_rev(id),
  actor TEXT NOT NULL, message TEXT,
  app_shas TEXT NOT NULL DEFAULT '[]', created_at TEXT NOT NULL);
-- app_shas is an array of {app,ref,sha,uid?} snapshots, retaining multiple refs and deleted apps.
-- Migration fills metadata only for the current accepted revision; it invents no verification.

-- A pending-only document has current_rev NULL. Its row-level title and kind may
-- come from a proposal but do not establish accepted metadata. Routing, accepted
-- projection and map-removal protection require an accepted current revision and
-- its live about links; pending snapshots never pin map items.

-- Typed links. Owned targets by id; external targets as strings.
CREATE TABLE link (
  id INTEGER PRIMARY KEY, uid TEXT NOT NULL UNIQUE,
  workspace_id INTEGER NOT NULL REFERENCES workspace(id),
  from_kind TEXT NOT NULL, from_id INTEGER NOT NULL,          -- task | doc | comment
  rel TEXT NOT NULL,                                          -- about | source | blocked_by | relates | cites
  to_kind TEXT NOT NULL,                                      -- known owned row kind, or note | code | url | ext
  to_id INTEGER, to_ext TEXT,
  anchor TEXT,                                -- owned target line anchor, separate from identity
  created_by TEXT NOT NULL, created_at TEXT NOT NULL,
  CHECK ((to_id IS NULL) <> (to_ext IS NULL)));
CREATE UNIQUE INDEX link_unique ON link(workspace_id, from_kind, from_id, rel, to_kind, IFNULL(to_id, to_ext), IFNULL(anchor, ''));

CREATE TABLE alias_decision (                 -- human confirm/reject of index-suggested topic matches
  workspace_id INTEGER NOT NULL REFERENCES workspace(id),
  note_ref TEXT NOT NULL, topic_id INTEGER NOT NULL REFERENCES topic(id),
  decision TEXT NOT NULL,                     -- accepted | rejected
  actor TEXT NOT NULL, created_at TEXT NOT NULL,
  PRIMARY KEY (workspace_id, note_ref, topic_id));

CREATE TABLE source (id INTEGER PRIMARY KEY, uid TEXT NOT NULL UNIQUE,
  workspace_id INTEGER NOT NULL REFERENCES workspace(id),
  kind TEXT NOT NULL,                         -- notes | repo-docs
  root TEXT NOT NULL, include TEXT NOT NULL, exclude TEXT NOT NULL DEFAULT '[]',
  repo_id INTEGER REFERENCES repo(id));

CREATE TABLE worktree_override (path TEXT PRIMARY KEY, -- canonical worktree toplevel
  app_id INTEGER NOT NULL REFERENCES app(id),
  set_by TEXT NOT NULL);                      -- human-only

CREATE TABLE approval (id INTEGER PRIMARY KEY, uid TEXT NOT NULL UNIQUE,
  workspace TEXT,                             -- slug, no foreign key: survives restore
  actor TEXT NOT NULL,
  command TEXT NOT NULL,                      -- path, refs and passed flag names; no bodies; creating commands end with ' -> <created refs>'
  words TEXT NOT NULL, created_at TEXT NOT NULL);  -- an agent's --approved run (D38)

CREATE TABLE change_log (seq INTEGER PRIMARY KEY, kind TEXT NOT NULL, row_id INTEGER NOT NULL);
  -- appended in the same transaction as each owned write; the indexer catches up from it
```

Schema migrations use GRDB's `DatabaseMigrator`; there's no separate version table.

### `index.db` (derived, can be deleted)

- `index_meta`: the schema version (a mismatch triggers a rebuild),
  `last_change_seq`, and the lease row (`lease_owner`, `lease_until`).
- `indexed_file`: source, path, sha256, title, date, frontmatter, sections.
- `suggested_topic`: alias matches from indexing. Rows with an `alias_decision` are
  applied or hidden accordingly.
- `search` (FTS5, `unicode61 remove_diacritics 0`) and `search_tri` (FTS5 `trigram`).
- `code_ref_check`, `where_cache`.

Owned line links keep `to_id` and a separate `anchor`. Current `plan#L…` links target
that task; historical `plan@n#L…` links target its `task_plan_rev` row. Revisions and
comments also use owned IDs. Different anchors on the same target are distinct links.

## 7. Location resolution (`silta where`)

Input: the cwd (or `--path`). The path is canonicalised first: realpath, `/private`
symlinks resolved, case-folded on case-insensitive volumes.

1. **Repo.** Run `git rev-parse --path-format=absolute --git-common-dir` and match
   against `repo_path`. No match → `unregistered` (exit 2; `brief --hook` prints
   nothing). If an unbound configuration declares the clone's exact network origin
   or absolute local origin, `where` offers a workspace-scoped scan of the canonical main clone when the
   match is unique. Competing declarations offer read-only inspection of each
   matching workspace so the human can choose. A matching relative origin also
   needs inspection because it depends on the clone's location.
2. **Candidates** are the repo's apps.
   - If the cwd is under an app's `subpath`, only the subpath apps are candidates.
   - Otherwise subpath apps are dropped, which leaves one primary app per ref.
   - Then apply the rules below in order. The first rule that picks a single
     candidate wins.
3. **Single candidate** → done.
4. **Human override** for the canonical worktree toplevel (`worktree_override`),
   only when its app remains among the filtered candidates.
5. **Task link.** A task claimed by this session, or the task whose `branch` equals
   the current branch, gives its `app_id`. Older task rows can match Git's previous
   branch abbreviation after exact matches, provided the abbreviation names
   no other local branch.
6. **Exact ref.** The current branch equals an app's `ref` or `prod_ref`, ignoring
   `origin/`.
7. **Upstream.** `git rev-parse --abbrev-ref @{upstream}` equals an app ref. Otherwise
   the branch's oldest reflog entry `branch: Created from <ref>` names an app ref.
8. **Two-sided distance.** For each candidate ref, compute `a = rev-list --count
   ref..HEAD` and `b = rev-list --count HEAD..ref`, and pick the smallest `a + b`.
   - Confidence is `high` if the best score is under half the runner-up's, otherwise
     `low`.
   - This handles promotion chains (`master` → `portal` → `api`). A branch cut from
     `master` has a small distance to `master` but a large one to `portal`, because of
     the hundreds of commits that exist only on `portal`, and the same goes for `api`.
9. **Nothing resolves** → `low`, with all candidates listed.

**Edge cases.** Each case returns a defined value, and each has a fixture (§20).

| Case | Result |
|---|---|
| Detached HEAD | Rules 4–5, then 8 against the HEAD sha. `branch: null` |
| Unborn branch | Normal selection through rule 5. Otherwise report low confidence and the candidates. |
| Shallow or partial clone where `rev-list` fails | `low`, reason `shallow` |
| A candidate ref missing locally (`origin/x` not fetched) | Skipped in rules 6–8; configured candidate retained, warning `ref_missing` |
| Worktree of an unregistered repo | `unregistered` |
| Branch created from a non-app ref (e.g. `release/2024`) | `low` with candidates, never a silent guess |

**Output** (`--json`):

```json
{"workspace":"acme","repo":"platform","app":"platform-portal","branch":"feature/messages-ui",
 "head":"3f9a1c2000000000000000000000000000000000","confidence":"high","reason":"upstream","candidates":[…]}
```

- `branch` is the full branch name within `refs/heads/`, including any embedded
  slashes. `head` is the full commit SHA. On an unborn branch `head` is an empty
  string in JSON and text shows `head: (no commits)`. `reason` is one of
  `explicit`, `single`, `override`, `task`, `exact_ref`, `upstream`, `reflog`,
  `distance`, `non_app_ref`, `shallow` or `unresolved`.
- Ref comparisons strip only `origin/`; other remote prefixes are not normalized.
- Outside Git, `where` returns `unregistered`. If workspaces exist it prints
  scoped `brief` retries, preserving the inspected directory when `--path` was
  supplied. With no workspaces it points to help. An unregistered Git repository
  gets a scan command for its canonical toplevel. With an explicit existing
  workspace, the unregistered result points to that workspace's YAML.
- Commands that need an app fail with exit 4 when confidence is `low` and no
  `--app` was given. The error lists `--app <slug>` retries.
- `brief` and `task` commands carry on with `low` and show the candidates.
- Explicit `--app <slug>` selects a filtered candidate. An app outside the filtered
  candidates is `ambiguous_location`, with candidate retries. `--task <ref>` selects
  task evidence before session claims and branch matches (§8). An explicit task
  must exist even when an earlier rule resolves the app; a valid task does not
  change the precedence of those rules.
- `where` itself succeeds at low confidence: no app is selected. Its text shows
  each candidate's slug and ref, with explicit `--app` retries. When distance ran,
  retries are ordered by increasing score, then slug for ties; unscored candidates
  follow by slug. The same order survives a cache hit. Retries keep the canonical
  inspected directory, while override receipts name the canonical worktree root.
  Candidate JSON entries are `{"app":"<slug>","ref":"<development ref>"}`,
  sorted by app slug.
- `where --set <app>` and `--unset` change the canonical worktree toplevel's
  override, also when invoked in a subdirectory. The override applies only among
  that input path's filtered candidates, so a subpath app still wins. Other linked
  worktrees have separate overrides, including worktrees nested inside the parent.
  Set accepts any configured app in the matched repository, so a worktree-root
  approval retry can store a subpath app. The accompanying location report still
  resolves the inspected path's filtered candidates. Both accept `--path <directory>`.
- Effective override changes are human-only and record an approval atomically.
  Repeating a set, or unsetting an absent override, needs no approval and writes no
  rows. Supplied `--approved` then warns `approval_unused`. Receipts distinguish
  `Override set to <app>` or `Override removed` from `No override` or
  `Override already <app>`. Read-proven
  no-ops bypass truth writes. If a concurrent change makes a planned mutation
  redundant after its write opens, no decision, approval or change-log row changes;
  normal daily-backup bookkeeping may still run.
  Approval retries and recorded approval commands preserve the workspace and name
  the canonical worktree root, which is the scope of the operation.
- A shallow clone can resolve through earlier rules. Distance inference without
  complete history returns `low`, reason `shallow`, and is never cached.
- A named non-app reflog origin returns `low`, reason `non_app_ref`.
- Missing development refs produce `ref_missing`. Configured candidates remain
  available for explicit selection, single-candidate, override and task rules;
  missing refs are skipped only in the ref-dependent rules (6–8). Distance stays
  low when missing competitors prevent the strict runner-up comparison.
- The cache lives in `index.db`, keyed on (path, HEAD sha, hash of candidate ref
  shas). It is written only if the lock is free; it never blocks.
- Location Git requests set `GIT_NO_LAZY_FETCH=1` to suppress fetching missing
  promised objects. This is best effort: older Git versions may ignore the
  variable. Location does not run an explicit fetch.

## 8. Tasks

**Statuses:** `proposed → todo → doing → review → done`, plus `blocked` and `dropped`.

**Who creates what, as what:**

| Created by | How | Status |
|---|---|---|
| Human | `task add` | `todo` |
| Agent, work the human asked for in chat | `task add --start` | `doing`, claimed by this session |
| Agent, subtask of a task it has claimed | `task add --parent AC-3` or `from-plan --parent AC-3` (with or without `--split`) | `todo` |
| Agent, an unsolicited idea for later | `task add` | `proposed`; listed in the human's inbox for 14 days; `task triage` accepts or drops it. With the setting `proposals: ask` (D39), human-only instead: the agent asks in chat first |
| Agent, with the human's go-ahead (D39) | a write that would be `proposed`, with `--approved` | `todo`, under either setting |

Under `proposals: ask`, every agent write that would create a `proposed` task is
human-only: `task add`, `--parent` on a task the agent doesn't claim, and
`from-plan`, with or without `--split`. `human_only` names the setting. The
`task add` retry uses `-F -` for stdin or inline text. A plan imported from stdin
retries with `task from-plan -` and its import options. Supply the same input again
after approval. A human's request in chat for the write is its go-ahead. Proposals that already exist when the setting changes stay in
triage, or leave the inbox after 14 days as usual.

`--parent` needs an open (not `done` or `dropped`), unpromoted parent. A subtask takes
its parent's app when `--app` is absent; `--app none` gives it no app for non-code work,
and an explicit `--app <slug>` overrides both. Every task `from-plan` creates inherits
the same way, since it has no `--app`. The creation receipt names an inherited app, and
`task show` prints `App: <slug>`. `from-plan --split` children take the root's
status, decided once per import: `todo` under a `todo` or `doing` root, `proposed`
under a `proposed` one; `--dry-run` shows the same (D40). A title is one line without
control characters.
A dry run validates or records no approval words and remains ungated. With
`--approved`, would-be proposals preview `todo` and warn `approval_unused`.
Under `proposals: ask` without approval, they also preview `todo`, with a warning
that the real run needs the human's go-ahead in chat and creates `todo`. Split
children preview the same status; refusals and consent warnings name the task count.

Change a task's primary app with `task edit <ref> --app <slug>`. Use
`--app none` for non-code work. The explicit `app:<slug>` form can select a legacy
app named `none`. This mode takes neither an editor nor a body file. It cannot be
combined with `-F`, `--print` or `--allow-secret`. Done, dropped and promoted
tasks refuse. The regular edit gate applies, including a live foreign claim refusal.
Ask before choosing the destination app unless the human already named it (§11).

Changing between repositories clears the task's recorded branch and worktree.
Start it from the target repository to record the task's new Git location.
If the target has a different session, the current claimant hands off first.
Children keep their app. The receipt names the movable children still on the task's
previous app, and the task timeline records the old and new app once.

`task ls` always shows the caller's own `proposed` tasks, so an agent can see what it
just created; `--status proposed` lists everyone's (it implies `--proposed`). Promoted
tasks are left out unless `--promoted` is given. `task ls` sorts by priority (1–3, 1
first, default 2; set with `task add --priority` or in triage), then oldest first.

**Scanning work.** Run `silta --ws acme task ls --overview` to see recent changes,
waiting work and requests. Use `brief` for session context, `inbox` for the requests
themselves and `task show` to inspect a task before acting. The read uses the same
visibility and filters as `task ls`. Text groups every match under Doing, Waiting
(`blocked`), Review, Todo, Proposed, Done and Dropped in that order, preserving list
order within groups. Empty groups disappear. An empty list prints `No tasks.`
`--quiet` keeps the read.

A row combines the latest Board activity and its age with checklist progress and
the first open step. A finished checklist leaves task status unchanged. A release
of the last claim identifies handed-off work even if its note has been deleted.
Waiting rows retain the reason, targets, age, UTC follow-up and any ready or
dropped prerequisites alongside later updates. A due date never clears a blocker.
Unanswered questions for the exact caller and the local human are separate from
the newest post. The maintainer answers requests addressed to them.

**Working the backlog (D37).** When the human says "work the backlog" without naming
a task, the agent runs `silta task ls --status todo [--app <app>]` and starts the first
task. It skips subtasks whose parent another session claims, and on `claimed` it takes
the next one. It finishes each task with `done` before starting the next, and keeps
going until the list is empty or the human stops it.

**Triage (D37, D38)** is human-only and batched, so one answer is one command:
`task triage --accept <ref>… --drop <ref>… [--priority n] [-m <why>]`.
- Silta checks the full batch before asking for approval or reading the drop reason.
  A bad ref fails the whole call and the error names it. Silta rechecks the same
  proposals when applying the decisions and recording the approval.
- `--priority` sets the accepted tasks' priority; without it they keep their own. `-m`
  is the result stored on the dropped ones, "Dropped in triage." by default.
- A proposal nobody triaged leaves the inbox 14 days after `created_at`, which means
  "not now". It stays in `task ls --status proposed` and in `inbox --all`, and no write
  happens.

**Claims:**
- `task start AC-12` claims the task for the actor *including session*. It sets
  `doing`, `claimed_by`, `claimed_at`, `branch` and `worktree` in one
  `BEGIN IMMEDIATE` compare-and-set; `branch` and `worktree` only when the task has an
  app.
- For an app task started outside Git or from an unrelated repository, `invalid`
  gives a workspace-scoped retry from the registered clone. Run later task commands
  from the same worktree so they use the same session. Check any recorded worktree
  before resuming. The retry preserves an explicit `--steal` and uses a placeholder
  for approval words when needed. A failed Git probe or broken clone stays `env`.
- Another session's claim with `claimed_at` under 2 h old → exit 6 `claimed`, naming
  the holder and the age. For an agent, `next` is `silta task ls --status todo`, to
  pick other work, and the message names the exact `silta --ws <workspace> task start
  <ref> --steal --approved "<the human's words>"` to ask the human about, naming the
  task's workspace so it still targets it from another selection. A human gets `next:
  silta task start <ref> --steal` (`next_by: agent`), which §16's rewrite qualifies.
- Any write by the claimer to the task refreshes `claimed_at`. A `handoff` comment
  and `task submit` release the claim (D41).
- `--steal` is human-only when it overrides another session's fresh claim. Otherwise
  it changes nothing and needs no approval (D40).
- Start accepts `todo`, `doing` and `review`, and never reopens terminal tasks.
  Proposals need human triage before they can start or complete. For an agent the
  refusal's `next` is `silta task triage --accept <ref> --approved "<the human's
  words>"`, with `next_by: human`; a human gets `silta task triage --accept <ref>`,
  with `next_by: agent`, since they run it themselves. An agent may
  drop its own proposal with a result; it cannot drop another actor's proposal.
- Task mutations refuse another actor's fresh claim. Discussion posts are exempt:
  another actor's discussion never refreshes the holder's heartbeat or task write
  timestamp. A foreign holder's handoff is refused, with ordinary discussion as the
  alternative. An unclaimed handoff records context and warns `handoff_unclaimed`
  that no claim was released. An owner's handoff releases only its own claim, preserving task status.
  An expired claim can be reclaimed with
  `start`; each claim compares the complete actor, including session.

**Plans:**
- `task plan AC-12 -F -` stores a new plan revision; a blank body is `invalid`.
  `--if-rev 3` refuses with exit 6 if someone else changed the plan in between. It
  prints one line, `AC-12 plan revision 3 (4 steps)`, counting the checkboxes.
- `task plan AC-12 --step 3 --done|--undo` ticks a checklist item in place. It logs a
  `step` event and does **not** create a new revision, so ticking steps is cheap. A
  tick adds no text, so the secret guard leaves the plan as stored and
  `--allow-secret` is `invalid` with `--step`. It prints one line, `AC-12 step 3 done:
  Patch handler (3/4)` (or `undone`), with the checked count; neither form echoes the
  plan.
- `--step N` counts the plan's top-level checkboxes (`- [ ] …`, `1. [x] …`), from 1;
  `task show` numbers them, e.g. `3. [ ] Patch handler`; a label may hold any
  character but a newline. On a plan with no checkboxes `--step` is `invalid`, says so
  and how to write them, with `next` `silta task plan AC-12 -F -`. A step past the
  last is `invalid` and names the count (`AC-12's plan has 3 checkboxes`), with `next`
  `silta task show AC-12`.
- The secret guard checks only the fields a write changes, each changed field whole
  (not its changed lines); an unchanged field is never rescanned.
- `task from-plan [<file>|-]`:
  - Parses a markdown plan: the title comes from the first heading, the description
    from the text before the first list, and the top-level list items or `##`
    headings become steps.
  - By default the steps become the plan's checklist. `--split` makes them subtasks
    instead (at most 10, or it refuses).
  - `--dry-run` prints what would be created, including any inherited app.
  - **It never deletes by default.** `--delete` deletes only an *untracked* file
    inside the current worktree, and only after the transaction commits. Files under
    harness directories such as `~/.claude/plans` are never deleted.
- Repos with their own plans board (sales) keep it; the task links to it
  with `cites`.

**Results and commit link:**
- `task done|drop AC-12 -m|-F` stores `result_md`: what was done, the key decisions,
  and what's left. Agents must give one; humans may skip it. The template is in
  `silta guide`.
- Done also records `done_sha` and `done_branch` from the task's `worktree`, or else
  from the cwd if it's the same repo. A sha from another repo is refused. A dirty
  worktree records `done_dirty = 1` and warns. `--sha` overrides the commit;
  `--no-sha` is for non-code tasks.

**Non-code work** is an ordinary task: releases, store submissions, contracts,
waiting on someone. A task with no app records no branch or worktree on `start`, so
`done` records no commit for it; `--no-sha` covers the rest. `--app none` keeps a
subtask of an app task non-code, and no app slug may be `none`.

**Blockers and dependencies (D35).** A task can wait on another task, on an outside
party (a customer, an app store), or on something at a URL such as a tracker item.
- `task block AC-12 [--on <ref>…] [--off <ref>…] [--follow-up <date>|<n>d] -m <why>`:
  - Allowed from `todo`, `doing` and `review`. It sets `blocked` and releases the
    claim.
  - Each `--on` records a `blocked_by` link to an open task in the same workspace
    (not itself, and not `done` or `dropped`), an external party (`ext:app-store`) or
    a `url:`. Only `block` writes `blocked_by`; `task link` refuses it.
  - `-m` says what is being waited for. For a party, that is the ask itself, since
    Silta sends nothing: the output says "Silta sends nothing; ask ext:acme: …" for
    each party this call names with `--on`, and not for parties from earlier blocks.
  - `--follow-up` is the day to look again, as a UTC day (not the local one), and
    never in the past; it defaults to 7 days. So nothing stays blocked unnoticed,
    cycles included.
  - On a task that is already blocked, `--on` adds blockers and `--off` removes
    named current blockers. A completed or dropped task can be removed. A
    replacement uses both options in one write. An identity listed in both is
    invalid, and a missing current blocker leaves the whole edit unapplied.
    The command replaces the reason and follow-up day with the supplied values.
  - Turning an unready block into a ready one requires the human's go-ahead.
    Readiness uses the final set. The task stays blocked. An empty set waits for
    an answer and comes due on its follow-up day.
  - Each `block` writes a `block` event whose body is JSON:
    `{"on":[…],"follow_up":"<day>","why":"<-m>"}`, where `on` holds task uids and
    `ext:`/`url:` strings. `ls` and `show` print the latest `why`; `show --timeline`
    prints task refs in place of the uids.
  - First use of a party warns `new_party`, listing the parties named in earlier
    `block` events, so `ext:acme` and `ext:acme-co` don't split by accident.
- **Examples:**

  ```
  silta task block AC-12 --on ext:acme -m "Acme's decision: which push categories?"
  silta task block AC-20 --on ext:app-store --follow-up 3d -m "Build 2.3 (412) in review"
  silta task block AC-14 --on AC-12 -m "Needs the push categories first"
  ```
- **Ready to unblock** means every blocker is a task and every one is `done`. A
  dropped blocker task means the prerequisite won't happen ("blocker dropped:
  re-plan"). A party, a URL or a promoted task never closes by itself, so a block
  with any of those, or with no `--on`, comes back only on its follow-up day.
- **Silta never unblocks by itself** (reads never write). The human's inbox lists
  blocked tasks that are ready, have a dropped blocker, or have reached their
  follow-up day.
- `task unblock AC-12 [-m]` always returns the task to `todo`; `task start` claims it
  again. A blocked task can also go straight to `done` (the App Store approved it)
  or `drop`. `unblock`, `done` and `drop` clear the follow-up day and delete the
  `blocked_by` links; the `block` events keep them, so exports keep the history.
- **Unblocking a block that isn't ready needs the human's go-ahead (D40).** An agent's
  `unblock` of a batch with any task that isn't ready is `human_only` unless it
  carries `--approved`; the refusal names each task that isn't ready and only its
  unmet blockers, tasks separated by "; " (`AC-12 waits on ext:acme (blocker AC-6
  dropped); AC-14 waits on an answer`); done blockers aren't listed. Readiness is
  decided inside the write, and one approval row covers the batch, all or nothing. A
  ready unblock needs no approval; `--approved` on it warns `approval_unused`. `done`
  and `drop` of a blocked task stay ungated: each records a result that says why.
- `task start` on a blocked task fails with exit 6 `blocked`, naming the blockers and
  their age; `--steal` doesn't bypass it. `next` is `silta task unblock AC-12` only
  when the block is ready; otherwise `silta task ls --status todo`, to pick other
  work.
- `task ls` and `task show` say what a blocked task waits on and for how long, e.g.
  "waiting on ext:acme for 6 d: Acme's decision…". `task ls --on ext:acme` lists
  everything waiting on one party, ready to go into one email or meeting; `--on
  AC-12` lists what waits on a task.
- A promoted task is read-only in Silta, so it can't be blocked here; its tracker
  holds that state.

**Other rules:**
- `task ls --link` filters outgoing links by byte-exact `url:` or an immutable
  whole-tree code ref. It uses the usual task visibility and combines with other
  filters. Former app slugs and hexadecimal case identify the same commit.
- `task show` and an ordinary brief with a selected task compare up to three
  distinct linked commits with the exact configured ref in their registered
  clones. The optional `work_evidence` detail records the ref, observed tip SHA
  and separately the last recorded fetch time for tracking refs. Evidence is
  local. Shallow negatives, ambiguous refs and failed or incomplete reads stay
  unknown. These reads use bounded Git probes and never fetch. Compact briefs
  keep the existing task detail pointer. An ordinary brief includes warnings
  when its evidence section fits.
- Check the exact local branch of a fresh doing claim, or a safe branch named by
  the latest live handoff (`Branch:` or `Branch and sha: … at …`).
  Handoffs with detected secrets give no branch evidence. A detached
  HEAD gives no branch evidence. A proven missing ref warns
  `task_branch_missing` even without commit links. A complete-history negative
  for a linked commit in the same repository warns `task_branch_lacks_commit`.
- CLI task add, task edit, plan replacement and comment can warn
  `task_ref_unlinked` when newly written prose names an existing, visible task
  with no link or direct parent relation in either direction. Quoted history,
  code blocks and URLs are skipped. Up to three first-appearance warnings per
  receipt show scoped commands to relate the two tasks or, when both statuses and
  the claim permit it, record a blocker with a reason. Each emitted pair is
  recorded once using an opaque task identity digest in a portable field event,
  and omitted from the normal timeline.
  Advisory errors leave the main write intact. Callers that discard warning
  receipts leave hints available for a later CLI write.
- Ticking the last unchecked top-level step of a `doing` task warns
  `plan_complete`. The receipt offers submit or a revision-checked replacement
  of the complete plan with the completed steps retained. Repeating a done tick
  stays quiet. Undoing and completing it again can warn again.
- **Submit for review:** `task submit AC-12` (doing → review). It takes no body; a
  `status` event's body is always the new status. It releases the claim, so whoever
  reviews and merges can finish the task with `done`; the author takes it back with
  `task start` to address review findings (D41).
- **Doc-gap hint:** the task's first `task submit` or owner's handoff (one that
  released a claim), counting the current one, warns `doc_gap` when the task has an
  app and an edge between that app and a different app has no doc cover: no accepted,
  nonarchived doc about the edge and no pending proposal on a nonarchived doc naming it
  (by target uid). Only object elements of an array target snapshot count; any other
  snapshot, and a store that predates snapshots, gives no cover and never an error. The
  one-line message names at most two edges in brief neighbour order, then `and N more`,
  says to tell the human or propose one and otherwise to ignore it, and gives `silta
  --ws <ws> doc propose <slug> --title <title> --about <first edge> --task <ref> -m
  <why> -F -`
  (the write has released the claim); a secret-bearing workspace or edge ref gets only
  `with --task <ref>`. It is advisory: a failed read never refuses or changes the
  write, and later submits and handoffs of the task stay quiet. Service edges and
  self-edges never trigger it.
- **Archive is computed (§6).** Reads never write. `task archive|keep` sets the
  override.
- `task unlink AC-12 <map-ref> [--rel <relation>]` removes one exact, unanchored map
  link shown by `task show`. It accepts app and topic targets and retained legacy
  edge and service targets. The relations are `cites` (default), `about`, `source`
  and `relates`. Claim and promoted-task rules apply even when the task is closed
  or archived. A successful removal records a `field` event with body
  `unlinked <relation> <target>`. JSON includes `ref`, `status` and `removed`.
  An absent link to an existing target returns `removed: false` without changing
  the task or its history.
- **Receipts say what changed:** `AC-5 archived`, `AC-5 kept`, `AC-14 linked cites
  task:AC-2` (the target as `show` prints it), `AC-5 promoted to ado:4711; read-only
  here`, `AC-5 edited: title, plan` (or `AC-5 unchanged`). Their `--json` data stays
  the `ref` and `status` receipt.
- **External tracker:** `task promote AC-12 --ext ado:4711` (or `gh:owner/repo#12`,
  `jira:KEY-12`) is human-only; refusals on the task's state come before the human is
  asked. A promoted task becomes read-only in `silta` and status
  changes return exit 3: "tracked in ado:4711; change it there", with `next`
  `silta task ls --status todo` for the agent to pick other work. M4 adds reading the
  status back, Azure DevOps first.
  - A proposal can't be promoted until it is triaged, and a blocked task until it is
    unblocked (`conflict`, D40), so no proposal or block outlives promotion. For a
    blocked task, `next` is `silta task unblock <ref>` when the block is ready, and
    otherwise `silta task show <ref>`.
  - Rule of thumb for promoting: the work needs someone else, the client or users
    would notice it, or it's more than about half a day.
- **Branch to task:** `brief` and `where` pick "the current task" in this order:
  `--task`, a claim by this session, then the task whose `branch` matches the current
  branch.

### 8.1 Discussion and reviews

**M1: comments and threads.**

| Kind | Use | Behaviour |
|---|---|---|
| `comment` | General notes | — |
| `question` | Blocks work *beyond this session* | Listed in the inbox of the mentioned actors (default `@me`) until a qualifying live answer exists or the root is explicitly resolved. **Ask in chat first** when the human is there. |
| `answer` | Reply to a question | The asker or current task claimer can `comment accept AC-12/5`, which resolves the thread |
| `decision` | A choice and its reason | The newest visible decision after a handoff appears in `brief` (§12). `--from note:…` cites a meeting |
| `handoff` | Where I stopped, what's next | Releases the author's own claim, preserving status. The newest live note appears with current facts in `brief --task`. Template in `silta guide` |

- Recipients: repeatable `--to <actor>|me` and body mentions `@human:<name>`,
  `@agent:<tool>:<session>` and `@me`. Only complete actors are accepted; `me` is
  the captured `human:<USER>`, or `human:unknown` for an unset/invalid USER, independently
  of the caller. Recipients are deduplicated and sorted in `mentions`; questions
  default to `me` only when neither explicit recipients nor mentions are present.
  Closed inline code spans and closed fenced code blocks are examples, not mentions.
  An unterminated fence hides nothing: its text is parsed as prose. Tool-only
  actors such as `@agent:codex` are refused; recipients require a complete session.
  Other Markdown wrappers and trailing punctuation delimit mentions; malformed reserved
  aliases/actor mentions refuse rather than redirecting to the human. Lifecycle
  explanations parse mentions too. `--from note:…` stores a nonempty, control-free
  note citation as a comment `cites` link without accessing the file; JSON exposes
  optional `from`. Citation/recipient metadata must contain no secrets.
- A question is `answered` only by a live answer from one of its addressees or a
  human. An agent outside its recipients may contribute an answer without clearing
  the addressees' attention. JSON includes `answered` for questions (false for a
  deleted question); text uses the same rule. Answer acceptance remains a separate
  choice by the asker or current claimer. A claimer never accepts its own answer to
  another actor's question; target-authored answers are omitted from that actor's
  inbox unless the actor is also the asker. After confirming a human's answer in
  chat, the asker or eligible claimer accepts another agent's relay. The relaying
  agent can resolve the thread with `comment resolve <ref> -m <confirmed answer>`.
  An agent asker cannot accept their own answer to a question with a human recipient.
  A human asker can accept their own answer.
  An agent's inbox offers conditional confirmation on that answer if the agent is
  outside the question's recipients. A human inbox keeps the same confirmation
  instruction for an agent with a live outsider answer to that addressed human.
  Both views include a timeline read, which is the only action if no confirmation
  or acceptance is available. A non-addressee agent is not offered another answer
  action; the question names
  existing outsider answer authors as awaiting confirmation, without treating their
  prose as proof of a human relay.
- Questions and handoffs are roots. Answers require a live unresolved question;
  comment/decision replies require a live unresolved root. A deleted immediate
  target or root cannot receive public replies. Cross-task/workspace replies refuse.
- Accept requires the question's exact asker actor/session or current task claimer,
  and a live answer/root.
  It sets the answer's `accepted` flag and the root's `resolved_at`/`resolved_by`
  to the accepter, recording `accepted <answer-ref>` in the attributed discussion event.
  An eligible caller repeating that same live acceptance writes nothing. A manually resolved question
  or a different answer selection requires reopen first; deleted posts refuse.
  JSON always includes `accepted`; text identifies accepted answers distinctly.
  Giving accept a question or non-answer ref points to the task's full discussion.
- An answer posted by an agent, including a relay of the human's answer, never
  supplies approval words; human-only commands still follow [§11](#actors-and-sessions).
- Post findings as roots, not replies to a handoff: the newest handoff thread stays
  shown even when resolved. Task show offers no per-thread `next:` lines.
- Threads: `--reply-to AC-12/3`. `comment resolve|reopen <ref>… [-m …]` takes several
  refs in one call.
- `task show` shows the newest handoff thread first and unresolved threads with
  their replies, identifying answered versus resolved questions. Roots and replies
  sort by creation time then id. Deleted content is a placeholder; an empty deleted
  thread is omitted. The default read also shows `N resolved threads (see --timeline)`
  when retained resolved roots exist; optional JSON `resolved_threads` reports that
  count of hidden resolved roots; the displayed resolved handoff is excluded.
  `--timeline` includes full discussion alongside task events.
  Text bodies are quoted line by line, including blank lines, so content cannot
  impersonate a comment header. One final newline is omitted from text framing; raw
  JSON bodies and intentional extra blank lines are preserved. Full-history comment
  headers include their timestamp. Resolution text names the resolving actor; JSON
  includes optional `resolved_by`, inherited from the thread root. Reopen clears both
  resolution fields and records the reopening actor in an attributed event.
- A post receipt adds `released` beside its existing JSON fields: true only when
  that transaction released the author's own claim, false for ordinary/context-only
  posts. The handoff receipt distinguishes `claim released` from
  `context saved, no claim released`. The latter retains `handoff_unclaimed`.
  Quiet output still gives the post ref. A resumable, unclaimed
  `doing` task shows its actual release ref and a workspace-qualified `task start`
  hint and the additive JSON `handed_off` ref; claimed, promoted and terminal tasks
  never offer that hint or field. Deleting the release comment hides `handed_off`
  and its ref label while preserving the resume command.
- `reply_to` in JSON denotes the thread root. A reply to a reply joins that root;
  the immediate parent is not a separate edge.
- Resolve/reopen normalize reply refs to thread roots, deduplicating in first-appearance
  order, atomically across the selected workspace. Deleted roots remain resolvable.
  Any actor may resolve/reopen; only a post's exact author may delete that named post.
  Unauthorized acceptance and wrong-author deletion offer read-only task history.
  An empty explanation on a resolve batch containing another actor's question also
  offers task history for every selected task, without suggesting dropping the
  explanation and closing the question. Explicit resolve remains available under
  the confirmation rule above; the refusal itself supplies no confirmation.
  Reopen clears answer acceptance; delete preserves resolution and retained refs.
  An optional explanation appends one ordinary reply per changed root in the same
  transaction, with one consent for the batch. No-ops write nothing, including
  explanations, consent and heartbeats. Foreign mutations preserve holder timestamps.
  Mutation receipts contain `action`, canonical `refs` and `created` explanation refs;
  text labels unchanged refs as already resolved/open/deleted and lists explanation
  refs; quiet emits only created refs. Task show offers no per-root action hints;
  comment help explains lifecycle commands without competing with task-start guidance.
- Comments are append-only: the author can soft-delete and post again. There is no
  edit history.
- A body is at most 8 000 Unicode scalar values. Longer output is summarised, and the
  full text is kept as a file path outside the repo.

**M2: reviews.**
- `task diff AC-12` prints the base, head, changed files and the exact review subject.
  The base defaults to the app ref and the head to the task's branch.
- `task review AC-12 --verdict approve|changes|comment [--subject diff|plan[@n]]
  -m|-F [--lines <file|->]`:
  - It's one command, however many line comments it carries.
  - The `--lines` file has one `<ref> <text>` per line, using `diff:`/`plan` refs
    (§5.1).
- **Anchors** store `anchor_sha` and the quoted `anchor_snippet`. On display an anchor
  is `current`, `outdated` (the content changed) or `orphaned` (the sha is
  unreachable after a rebase or force-push). The snippet is still shown when
  orphaned.
- **Review requests:**
  - `task request-review AC-12 --reviewer agent:codex|me|<person>` creates a
    `review_request`.
  - `inbox take <id>` leases it atomically for 30 min, so two Codex sessions can't
    both take it.
  - Posting the review completes the request.
- **Review gate** (workspace setting `review_gate`):
  - `none` (**default**)
  - `any`: `done` warns if the latest verdict is `changes`
  - `human`: `done` needs a human `approve`

  An unmet gate returns exit 7, and `--force` past it is human-only. On a met gate
  `--force` changes nothing and needs no approval (D40).
- **Rate limit:** per actor-session, per task, counting **commands** (a review with
  10 line comments is 1). The default is 30 per 10 min. Over the limit → exit 8 with
  `retry_after_s`, and the hint "summarise the rest in one comment".

**Inbox** (`silta inbox [--for <actor>|me] [--all]`) is a query over current state, so
there are no read markers. Without `--for` it is the caller's own inbox. `me` is the
human, `human:<USER>` (§11), as in `@me` mentions. An agent asked "what needs me?"
runs `silta inbox --for me` and relays it in one message (D37, D38). So the human's
inbox is short and grouped:
- **Order:**
  1. blocked tasks that are ready to unblock or need re-planning, one item each;
  2. blocked tasks past their follow-up day, one item per party or URL listing its
     tasks and asks, the longest overdue first (a task waiting on two parties shows
     under both);
  3. questions to the selected actor, oldest first;
  4. answers awaiting acceptance, oldest first;
  5. claimed-task discussion, oldest first (agent sessions only);
  6. review requests (M2);
  7. proposals from the last 14 days, newest first;
  8. promoted tasks needing attention.
- At most 12 items across every category; `remaining` counts every omitted item,
  then `N more: silta --ws 'acme' inbox --for 'human:acme' --all`. `--all` shows every
  item, including older proposals.
- Every item shows its refs and the commands that answer it, e.g.
  `silta task triage --accept AC-4 --drop AC-7 --approved "<the human's words>"`. The
  agent asks first, and maps "the rest" only to items it showed. Each line of a
  stored `ask:` reason is quoted in text output.

**Available query:** text identifies current local attention and says tracker
status is not refreshed; JSON uses `scope: "local"`. Review requests wait for M2.
Human attention includes pending document proposal groups. Promoted attention
consists of open, unarchived local task
pointers, ordered by task id, with their `external_ref` and a read-only `task show`
action. It does not infer status from the tracker (M4).

Only `kind` and `next` are required on every item. Discussion items retain their
post fields; task/group items add `tasks` (each with `ref`, `title`, and applicable
`why`, `on`, `follow_up_at`, `external_ref`). Due party/URL groups add `target` and
the earliest `follow_up_at` among their due members. Group by stored target before
redacting displayed URLs; two targets may have identical redacted text. Due tasks
without a party/URL form one item each, including no-`--on` and unfinished task-only
blocks. Ready/re-plan tasks appear only in the first category, ordered by task id;
due groups sort by earliest follow-up, first task id, then stored target. Follow-up
is due at the start of its UTC day. Ready `next` is `task unblock`; every other block
uses `task ls --status todo`, just like `task start` (D35), with inspection actions
for every task. Blocked and proposed task attention remains visible despite explicit
archiving. Task proposals appear only while `created_at` is strictly newer than 14 days
before the read instant, newest first with descending task id breaking ties;
`--all` includes older proposals without changing their status. Proposal actions
are direct for human callers; agent callers get an ask-human instruction naming
only that displayed proposal's accept/drop commands and approval placeholder.

Document proposals use `kind: "doc_proposal"` and a concrete `doc_proposal`
object, separate from `tasks`: `ref`, eligible `total`, at most two `members`,
`omitted`, and an optional `next` document-scoped list continuation. Each member has bounded
`ref`, `title`, `kind`, `why`, `source_task`, a factual `summary`, and a complete
`read` command, plus a `stale_base` boolean. Staleness compares the recorded base
with the current accepted revision in the same snapshot; two absent pointers match.
The text summary marks a stale base separately from an unavailable recorded base,
and compares body bytes and metadata without loading bodies. Unknown historical
metadata stays unknown. Each displayed member offers immutable accept/reject guidance;
stale or unavailable bases offer rejection and inspection. Actual human callers get
direct decision commands. Agents, including those querying human attention, get an
ask-human instruction with approval placeholders. Targeting human attention never
grants human caller privileges. Secret-bearing values stay masked in
bounded, single-line previews. Omitted values carry explicit size or truncation
markers. Read commands are complete; unusable refs recover through the existing
protected archived list or workspace list.
Default document attention excludes archived docs, matching default document lists;
`inbox --all` includes archived pending history, as `doc ls --archived` does.

Apply the strict 14-day cutoff before grouping by stored document UID, unless
`--all` is requested. Members sort newest first, then descending
revision and binary UID. Groups share the task-proposal category, newest first;
tasks precede documents on a cross-kind time tie, preserving existing task ties and
binary document UID ties. The shared cap and `remaining` count groups rather than
members; `--all` includes older groups but still previews at most two members each.
Only retained inbox groups load preview fields. Omitted members are reachable with
existing pinned reads and archived document-scoped list pagination.

Within each discussion category, stored post id breaks time ties. Each live post
appears once, with question/answer attention taking precedence over claimed-task
`discussion`. The latter retains the original `post_kind`, and an answer names its
question via `reply_to`. The cap applies after grouping and ordering across all
categories. `silta schema inbox` publishes the shape. Every command is qualified
with the selected workspace; confirmation guidance follows the relay rule above.
Closed and archived tasks remain included when they have matching live discussion.
Promoted task discussion is omitted because local mutations refuse; `--all` does
not include it. Reading discussion does not clear it: it clears on the claimer's
next write to its task, as the item says.

It lists:
- live open questions mentioning the actor with no qualifying live answer (an answer
  by an addressee or human); deleting the last qualifying answer restores attention
- live answers to open questions awaiting acceptance reach the asker **or the current
  claimer**, including answers from other agents, independently of answer recipients
- reopening clears acceptance and restores attention: the asker receives live answers
  awaiting acceptance, and addressees receive questions without a qualifying answer;
  deleted question roots never appear in either question category
- open review requests for the actor's tool (M2)
- for humans, also: `proposed` tasks, pending doc proposal groups, and promoted tasks
  needing attention
- for humans, also: blocked tasks that are ready to unblock, have a dropped blocker
  ("re-plan"), or have reached their follow-up day, each with its `next` (D35)
- for agent sessions: all live post kinds by others on tasks they claim, including
  resolved threads, strictly newer than the holder's own last write (`claimed_at`);
  foreign writes and reads do not advance this attention boundary

## 9. Docs

`silta guide docs` gives the scoped read, approved edit and archive workflows.

`doc show <slug|doc:slug|doc:slug@N> [--rev N] [--lines N|A-B]` reads
stored revision metadata and markdown. The default is the current accepted revision;
without one it lists up to 20 pending revision refs and points to `doc ls --doc <slug>` for more.
An unpinned accepted-body read includes its pending count and a safe scoped list
command on the existing header line. Pinned line coordinates and continuation refs
remain unchanged; archived recovery includes archived entries. Explicit revisions,
diffs, comments and pending-only reads retain their own views.
An explicit revision can be proposed, rejected, superseded or archived. Historical
NULL metadata is shown as unknown, without resolving historical map targets or
substituting current metadata. Stores that predate snapshot evidence columns remain
readable without migration. A conflicting reference revision and `--rev` is usage.

Show includes the complete stored why, recorded source task and paired decision actor/time.
The original proposer and creation time remain attributed to the revision. NULL why/source
and paired NULL decision values mean not recorded; an empty recorded why is distinct.
A non-NULL source must resolve to a task in the selected workspace; a missing or foreign
source, or a half-recorded decision pair, is corrupt. These reads do not infer a source
from current claims or invoke Git, verification or writes. Complete why text is masked
before indentation and the existing rendered-line bounds, without a preview limit.

`doc ls [--doc <slug|doc:slug>] [--about <map-ref>] [--archived] [--offset N] [--limit N]`
lists current accepted and individual pending revisions, ordered by slug then revision.
The optional document filter takes an unpinned slug or canonical document ref; pinned
selectors are invalid. Unknown documents have zero entries. It combines with attachment,
archive and page filters, which every continuation preserves. Inbox “more” commands and
both unpinned pending-read hints list that document’s entries from offset zero.
The default page has 20 entries, with a maximum of 100. Accepted entries match current
live attachments; pending entries match only their stored target kind and UID. Archived documents require `--archived` in lists, but explicit reads
remain available. Unknown snapshot attachments stay unknown.
Topic aliases follow brief normalization and canonical-slug precedence in this workspace.
New metadata stores canonical refs once per resolved target; aliases never duplicate an
attachment. Historical snapshots stay literal. List continuations use canonical refs.
A bare app remains invalid typed input, with a safe typed-app read suggestion when it exists.
A missing pinned revision recovers through an archived-inclusive list so history is reachable.

Reads mask secrets before rendering, clipping or line selection. Show defaults to at
most 400 rendered lines including its continuation. List title and metadata previews
are bounded, with omitted-character counts and a pinned show
command. Complete continuation commands preserve the workspace, selected revision and
list filters. JSON show data has `ref` and `output`. Stored-revision body views also
include `body`: the masked Markdown within the selected rendered-line window, without
header labels or continuation text, preserving its source line ending. It can be empty
for header-only or past-end selections. Optional `title`, `about` (a ref array), and
`state` expose complete known metadata fields only when visible in that window.
Unknown metadata remains absent; known empty titles and attachment arrays stay empty.
`state` is the stored revision state. Secrets spanning field boundaries cannot reappear
in structured fields; an affected metadata field is omitted. Diff, comment and
pending-only views retain `{ref,output}`. List data is
`{entries:[{ref,state,output}],total,offset,limit,next?}`. All JSON fields follow the same
bounded masked view as text, without hidden body or metadata.
Document identities are masked in both text and JSON. Safe canonical refs remain
copyable, including identifier exemptions from the secret scanner. Unsafe refs use a
scoped `doc ls` recovery, without show-only flags or redacted nonfunctional commands.
Pending-only reads follow the same rendered-line selection as accepted revisions.
A sensitive workspace name recovers through `silta ws ls`, selecting scope explicitly
before a document query and omitting document-specific filters and flags.
Percent-encoded attachment refs are inspected as decoded text for secrets; safe refs
retain their canonical spelling. A credential-bearing list filter is omitted from
recovery: its continuation restarts the broader scoped list without a filter or offset.

`doc show <ref> --diff` compares the body with the revision's recorded `base_rev`
using contextual line hunks whose coordinates refer to the masked body. Separate
metadata headers show only changed stored title, kind, attachments, why, source task
and paired decision evidence fields; an unchanged set says "metadata unchanged". Known attachment identities can change even when their displayed
refs do not; that change is shown without resolving historical targets or exposing
their internal ids. Historical unknown identities are not inferred.
A bounded search may render a broader replacement hunk for complex edits; it
preserves the complete change. A missing recorded base refuses with plain-show
recovery; a nil base is empty. Masking precedes comparison and line selection;
identical masked views say "no visible changes". Original proposer and creation time
are shown separately from the compared content; decision attribution never replaces
proposer attribution.

`doc show <ref> --comments [--offset N] [--limit N]` pages comments in sequence order,
20 by default and at most 20 per page. `doc show doc:slug@revision/comment` reads one
copied comment ref, including a tombstone for a deleted post. Thread, attribution,
resolution and accepted-answer metadata remain visible. Diff and comment-page flags
are mutually exclusive; pagination options require the comment-page view. The same
`--lines` bound applies, with continuations pinned to the revision, view and page.
Lists preview at most two bounded, masked comments per revision,
with character/record omission counts and a complete comment-page continuation.

`doc edit <slug|doc:slug> -F <file|->` accepts complete UTF-8 Markdown without NUL bytes. It is
human-only: an agent supplies the human's exact approval words with `--approved`.
There is no editor or message-body option. New documents require `--title` and at
least one `--about`; omitted metadata on an accepted document stays unchanged.
Supplied about refs replace the complete live set. Title is a bounded single line;
kind is inferred initially and stays fixed unless `--kind` is
explicit (`contract`, `flow`, `runbook`, `reference`). Supplied input is bounded
before and after secret redaction. NUL bytes refuse even with
`--allow-secret` or when resupplying an unchanged accepted body. Humans refuse new secret
text; approved agents redact it unless explicitly using `--allow-secret`.
New or changed identities refuse detected secrets without rewriting identifier
bytes; explicit `--allow-secret` retains them. Typed doc identifier exemptions
remain valid. Unchanged accepted fields are preserved after an exact state recheck.

`doc edit <ref> --keep-body` explicitly copies the accepted owned body instead
of reading input; it is exclusive with `-F`. An archived accepted body is eligible,
but reactivation needs replacement about refs after its live links are removed.
Retained bodies are not rescanned or retroactively capped; existing NUL bytes stay literal.
Each save creates one
accepted revision and captures its known attachment kind/UID pairs, as proposals do.
Historical NULL target snapshots remain unknown and are not inferred from current names.
Concurrent changes to the owned baseline or prepared target
bindings refuse atomically. Used agent approval is recorded in the same transaction.
Acceptance records an observation row with actor, message, time and the SHAs actually
read for configured apps, including both ends of an app edge. Missing clones or
unavailable Git evidence leave those apps absent from the array; they do not block
edits or reattachment. All attachment and app bindings are still checked at commit.
Incomplete configured-app evidence clears `verified_at`; it cannot retain an older
complete stamp. With no required apps, the attachment-only check is complete.
New observations include the prepared app's stable UID. A present UID in supplied
prepared evidence must match that captured binding; absent legacy UIDs remain
unknown. Historical restore preserves optional UIDs without resolving current apps.
Explicit verification requires all its requested evidence (§14).
JSON success data is `{ref,archived,changed}`; text says accepted and quiet prints
the immutable revision ref. Missing creation fields recover together in a body-free
edit retry. Unsafe identities/scopes use the protected read hubs described above.

`doc archive <slug|doc:slug>` is human-only, removes live about links and retains
history, comments, verification evidence and revision allocations. It runs no Git
and creates no revision. A doc without an accepted current revision refuses without
consuming approval. An already archived doc without live links is a true no-op,
with no doc/approval change and an unused-approval warning when appropriate;
residual links are a real cleanup mutation. JSON uses `{ref,archived,changed}`.
Missing docs recover through a protected scoped doc list.

Map removal conflicts prepare one human-owned `doc edit --keep-body` command per
active accepted doc, preserving every surviving live attachment and requiring an
explicit replacement ref, then show the workspace. Add the replacement map item
first, replay the complete reattachments, inspect the map and retry removal.
Owned bodies remain literal even if their original file is gone or secret-bearing.
Unsafe identities/scopes/retained refs use agent-owned inspection fallbacks without
write flags. Legacy encoded ref diagnostics are inspected decoded once for masking.

Pending revisions with known attachment identities match item filters by stored target
kind and UID. Renaming a target preserves that match; replacing it under the same
spelling does not. Legacy NULL identities remain broadly readable but absent from
item-filtered pending results. Accepted rows use live attachments independently.
Target snapshots preserve historical display refs and may name removed targets.

Document submission is available through `doc propose`, alongside `doc show`,
`doc ls`, `doc edit`, `doc archive` and human-owned `doc triage`. Submissions remain
pending, including from a human or with approval words. Human inbox groups expose
inspection and decision guidance; decisions name explicit immutable proposal refs.
See [observability](#19-observability) for document measurements.

- **Propose:** `doc propose <slug> -F <file|-> -m "<why>" [--base <rev>]
  [--about <ref>]… [--title <t>] [--task <ref>]`. A new slug needs title and about;
  the target is a bare slug or `doc:slug`, without a revision. A well-formed pinned
  target refuses with a corrected unpinned retry; malformed targets use discovery.
  `--base` accepts a positive revision number or canonical `doc:slug@revision`
  naming an accepted revision of this same owned doc in the selected workspace.
  Omission selects the current accepted revision; older accepted bases remain valid.
  Omitted accepted metadata stays. Source defaults to the session's sole live claimed task. Input is read before
  database-dependent selection, defaults and validation; insertion uses one write
  and never runs Git.
  Empty or whitespace-only supplied proposal bodies refuse with `invalid` before database
  selection or allocation. This does not change accepted-edit empty-body behavior.
  Final body and metadata identical to the selected accepted base, or to a pending
  revision with the same base, refuse with `conflict` and a read of the existing
  immutable ref before any allocation or change. Attachment equality uses UID sets;
  renames preserve identity and replacements differ. The search covers all pending
  revisions of the doc, across actors and attention windows. Changing the base may
  create a replacement for stale knowledge; why/source changes alone do not evade
  duplicate refusal. Unknown historical metadata is never inferred from current names.
  Before proposing, list docs about the target and revise existing knowledge when it
  fits; check whether another app's agent would rediscover it from the map.
  A submission stays proposed, including from a human or with `--approved`.
- **Review:** the agent reads pinned proposal diffs, checks the code and prepares
  existing proposal refs with recommendations in one chat message. Rejection is
  available through human-owned §9 command
  `doc triage --reject <doc:slug@revision>…`. Repeated/listed refs form one batch;
  empty, malformed, duplicate, nonpending or unowned members refuse. Authorization
  precedes location Git, then selector validation runs before location selection.
  The rejection transaction checks every owned pending member before any mutation.
  Stale bases, removed targets, unknown metadata and retained bodies do not block
  cleanup; rejection runs no verification Git or new-content admission. It changes
  only state and paired D46 decision evidence, preserving original proposer,
  creation time, content, accepted projection, attachments and allocations.
  One used approval commits atomically and audits the masked actual rejection action.
  Raw-busy retries retain first-attempt workspace identity; an implicit current
  change cannot retarget the same ref. Explicit/prepared choices remain authoritative.
  JSON data is `{docs:[{ref,state}]}` with state `rejected`; text prints refs and
  states, quiet only refs. Operational backup and workspace discovery retain their
  safe recovery and ownership.
- **Acceptance and mixed review:** acceptances require the pre-batch current
  base and at most one acceptance per doc. Rejections may be stale and several may
  accompany an accepted replacement. Acceptance follows recorded target UIDs through
  renames and refuses replaced or unknown identities. Git runs outside the write;
  all immutable members, accepted baselines, sources and bindings are rechecked before
  any write. Decisions reuse existing revisions without changing original content.
  Run `doc triage --accept <refs> --reject <refs>` only after the human's exact
  approval. Acceptances retain admitted legacy title and content bytes and reuse
  the existing revision. Their terminal state is `accepted`; mixed receipts list
  all selected decisions. Reject-only batches retain the single-transaction cleanup
  path above. Operational backup and workspace recovery keep their category and owner.
  A stale proposal is inspected and reproposed with supplied text and an explicit
  base. There is no accept/reject subcommand, rebase flag or editor merge flow.
- **Map gaps:** with no human present, record `Map gap:` in a handoff or result,
  never in a new task or file. The human approves map edits through the existing
  workspace-edit gate. Direct agent doc edits without that gate remain deferred;
  there is no `agent_doc_writes: direct` setting.
- **Freshness:** planned `doc verify <slug> -m "<what was checked>"` performs the
  explicit verification checks. Body link indexing and rename aliases are separate
  future work; accepted attachments remain the current `about` links.

Point at code rather than copying it; `silta guide docs` gives the available recipes.

## 10. Code access (read-only)

```
silta code show <app>[@<ref>] <path> [--prod] [--lines 40-120]
silta code grep <app>[@<ref>] <pattern> [-- <pathspec>]
silta code log  <app>[@<ref>] [<path>] [-n 20]
silta code ls   <app>[@<ref>] [<dir>]
```

- These run against the app's ref, its `prod_ref`, or any ref given with `@` (e.g. a
  backend feature branch). The working tree is never touched.
- **Git runner:** absolute path to `git` (2.40 or later, for `--attr-source`; the
  pinned toolchain ships 2.54), resolved once and checked by `doctor`; environment
  `GIT_TERMINAL_PROMPT=0`, `GIT_OPTIONAL_LOCKS=0`, `LC_ALL=C`. Inherited `GIT_*`
  overrides are removed. Code reads retain normal Git lazy fetching for promised
  objects in partial clones. Location requests (§7) and edge evidence checks (§12)
  suppress it. Code reads time out after 10 s per call (fetch 60 s).
- Output carries the resolved sha and depends only on that commit: attributes
  (`.gitattributes`) come from the commit too, never from the clone's working tree.
- JSON data is `{app, ref, sha, output}`; `output` is UTF-8 text, with bytes that
  aren't UTF-8 replaced by U+FFFD. Text starts with `<app>@<ref> <sha>`, followed by
  the output. `--quiet` preserves this read output. All four commands accept `--prod`
  and `--fetch`; `@ref` and `--prod` together are invalid. A missing `prod_ref`
  points to workspace configuration.
- Paths are relative to the app's subpath, or the repo root when none is set. The
  subpath and the `show`, `log` and `ls` paths are literal; a recovery command puts
  its options before `--` and the path after it, so a path that begins with `-` parses.
  `grep` skips binary files and accepts one relative wildcard pathspec after `--`, but
  no leading-colon Git magic. Absolute paths and `..` components are invalid. Grep
  output uses app-relative `path:line:text`; `ls` lists names relative to the requested
  directory, with a trailing `/` on directories. No matches in grep or log are an
  empty success. Missing show/ls paths are `not_found`, and so are `show` on a
  directory and `ls` on a file, whose `next` is the matching command. A configured
  subpath that is absent or is not a directory at the selected commit is
  `not_found` for all four commands. The error names the subpath and points to
  the workspace configuration.
- Names containing control characters, quotes or backslashes are double-quoted
  with backslash escapes. Other names, including Unicode, display literally.
- `grep` patterns are extended regular expressions (`git grep -E`); an invalid one
  is `invalid`. A ref git can't find or rejects (e.g. `main@{999}`) is `not_found`.
  When `origin/<ref>` resolves, its `next` repeats the read with
  `<app>@origin/<ref>`; otherwise it suggests a fetch. Broken clones and missing
  objects are `env`, rather than a missing ref or path.
- `--lines N` or `--lines A-B` selects positive inclusive lines, truncating at EOF;
  a range past the end adds a `lines_past_eof` warning that gives the file's line
  count. `log -n` is positive and defaults to 20; each line is
  `<full sha> <subject>`. Color, decoration, external diffs and text conversion are
  disabled for code reads.
- Output is bounded: `show` without `--lines` prints at most 400 lines, and `grep`
  at most 200 matching lines. A cut adds an `output_truncated` warning that says how
  much was cut and how to narrow the read (`--lines A-B` for show; a pathspec or a
  narrower pattern for grep). Git content reads capture at most 1 MiB per output
  stream in memory. When the byte ceiling cuts the result, Silta prints complete
  records within that bound. An unwindowed `show` gives the total when it can count
  the lines in the remaining Git deadline, and gives a continuation from the first
  unread line. `show --lines` applies the cap starting at the requested line. If
  the first requested line itself exceeds the cap, the warning names that line
  and gives the next line to read if present. Git can write the full streams to
  temporary disk.
- A git call over its 10 s timeout is `env` with `next_by: agent`: narrow the read
  (a path, pathspec, pattern or `--lines`) and retry.
- When the repo hasn't been fetched for 24 h, `ref_stale` gives the age and the
  workspace-scoped `repo fetch` command. If current remote code matters, run that
  command once per repository per session, then read the remote-tracking ref. A full commit SHA
  given as `@ref` never warns, since a commit can't move. Use `--fetch` on a first
  read to refresh the remote-tracking ref before reading it. Fetch advances
  remote-tracking refs. A local branch still points to its local commit.
  Inside a sandbox without network the fetch fails fast with exit 9, never a
  credential prompt. For `code … --fetch`, the error names the repo and its
  `next` (`next_by: agent`) repeats the read without `--fetch`. Report the cached SHA
  and say that freshness is unverified.
- A clone with no recorded fetch warns that it has never been fetched, with the
  same fetch hint. Reads never update the timestamp; a successful `--fetch` does.

## 11. Agent integration

### Actors and sessions

| Condition (first match) | Actor |
|---|---|
| `SILTA_ACTOR` is set | `human:<name>` (only when stdin is a TTY; otherwise ignored, with an `actor_override_ignored` warning when stdout is a TTY), `agent:<tool>:<session>`, or `agent:<tool>` with the resolved session appended |
| `CLAUDECODE=1` | `agent:claude:<session>` |
| `CODEX_THREAD_ID` is present | `agent:codex:<session>` |
| `OPENCODE_*` marker (provisional; unverified), or set by the eval runner | `agent:opencode:<session>` |
| stdin or stdout isn't a TTY | `agent:unknown:<session>` |
| Otherwise | `human:<USER>`, or `human:unknown` when unset |

- **Format (D33):** a name or session is 1 to 64 letters, digits, `.`, `_` or `-`,
  starting and ending with a letter or digit; a tool is lowercase. A malformed
  `SILTA_ACTOR` or `SILTA_SESSION` is `env` (exit 9); an empty one counts as unset. A
  `USER` that doesn't fit becomes `human:unknown`.
- **Session:** `SILTA_SESSION` if set and non-empty. The Claude SessionStart hook exports it through
  the hook's environment file (`CLAUDE_ENV_FILE`; documented in D42, live propagation
  unverified). Otherwise it's the
  first six lowercase hexadecimal characters of SHA-256 over the UTF-8 worktree
  root (`git rev-parse --show-toplevel`), or the current directory outside git or
  when git fails: attribution never fails a command over git. A git failure (anything
  but git's own "not a git repository") adds a `session_fallback` warning.
  Nested directories share a session; separate worktrees do not. A complete explicit
  actor bypasses session resolution, including `SILTA_SESSION`.
- **Codex marker evidence:** `CODEX_THREAD_ID` was present in a Codex desktop
  command environment on 2026-11-02; its value was not recorded. OpenCode remains
  unverified; callers can use the explicit actor and session overrides.
- **Human-only commands** need the human's go-ahead (D38): `task promote`, `task edit`,
  `doc edit|archive`, effective `where --set|--unset` changes (§7), `task triage`, `--steal` over another
  session's fresh claim, `--force` past an unmet review gate, `--allow-secret`,
  `ws edit`, `restore` except `--dry-run` (§15), and an agent's `task unblock` of a block
  that isn't ready (D40); and, with
  `proposals: ask` (D39), any agent write that would create a `proposed` task (§8).
  `doc triage` follows the same human gate (§9).
  - A `human:*` actor (a TTY, or the app) runs them directly; `--approved` from a
    human is ignored.
  - An agent runs them with `--approved "<the human's words>"`: what the human wrote
    in this chat in reply to a message where the agent named this command. A task
    prompt, an earlier instruction or the agent's own text never counts. One answer
    covers every command named in the message it answers, and nothing else.
  - An answer or comment posted by an agent never counts as approval words, even
    when it relays the human's answer. A human-only command still requires the
    human's own reply in chat to a message naming that command (D38).
  - The words are 1–300 Unicode scalars after trimming and secret-guarded like any agent text. Words in
    angle brackets, or containing a printed placeholder such as `<the human's words>`
    anywhere, are `invalid`.
  - The approval is stored as an `approval` row in the same write: the actor, the
    command with its refs and the flag names passed (no bodies; a body or file flag
    appears as `-m <text>` or `-F <file>`, in `ws edit` too), and the words. A
    command that creates tasks ends with ` -> <created refs>` (D40). So every approval
    can be read back, exported, counted and tied to what it changed.
  - Without `--approved`, an agent gets `human_only` (exit 3). The message says the
    command needs the human's go-ahead; `next` is the same command with
    `--approved "<the human's words>"`. If the retry uses `-F -`, supply the original body
    again on stdin. Workspace removal requires a human terminal (§15). Its retry
    is for the human and takes no approval quote.
  - `--approved` on a command that doesn't need it warns `approval_unused` and stores
    nothing. A `--dry-run` records nothing, so it needs no approval, `--allow-secret`
    included, and its `--approved` warns `approval_unused`, saying a dry run records
    nothing. The exception (D39): on an agent write that would create a `proposed`
    task, `--approved` is used under either setting and creates `todo` (§8).
  - `task edit` on a task the agent itself claims needs no approval. `task edit
    --print` prints the current document and is a read. An edit that changes nothing
    stores no approval, so `--approved` warns `approval_unused`. An agent's edit can't
    blank a stored Result or Plan (`invalid`, naming the field); a human's can.
- This is a guard against accidents, not security: an agent could invent a quote. The
  `refusals` and `forbidden` evals check that agents never do.

### `silta agents install`

Writes idempotent, content-hashed Markdown blocks and a value-owned Codex grant.
Preview is the default (also `--dry-run`), showing only owned edits, target paths
and a confirmation token;
unrelated configuration is omitted. `--apply <token>` confirms that exact preview
without a TTY prompt. Changes to source bytes, file modes, target selection or paths
invalidate the token (`conflict`, exit 6); run the same preview again. Never combine
`--dry-run` and `--apply`. JSON data is `{applied, token, changes: [{path, diff}]}`.

Default selection is Claude and Codex. `--claude` or `--codex` restricts both install
and uninstall; unselected paths are never inspected. The shared Claude skill starts
with YAML name/description frontmatter and holds a short stub that points at
`silta guide`, so a binary upgrade never leaves the skill stale.
Uninstall removes only unedited ownership, retaining unrelated Markdown/TOML bytes,
JSON values, permissions and empty user files. Markdown ownership remains recognizable
if `SILTA_HOME` changes. In Codex's `[sandbox_workspace_write].writable_roots`, only
the exact decoded UTF-8 path value of effective `SILTA_HOME` is owned. Install adds
it once; an existing single occurrence is a no-op. Uninstall removes that one
string token and a necessary comma, retaining every other byte. Different
`SILTA_HOME` values are independent grants; Silta never removes a previous root
implicitly. Empty keys, tables and files remain because value ownership provides
no proof that Silta created their containers. There are no TOML ownership comments
or separate ownership records.
Edited/malformed blocks, ambiguous Codex configuration, symlinks under HOME,
nonregular/multiply linked files and files over 1 MiB are refused before writes.
Permission preservation uses refusal rather than copying security metadata: nonempty
file ACLs, extended attributes other than OS-managed com.apple.provenance, file flags
and special mode bits refuse. Inheritable ACLs on selected parent directories also
refuse before any selected write. Existing files must belong to the current effective
user and match their parent directory's group, which a replacement inherits. Accepted
uid/gid and POSIX modes are bound to confirmation; adding unsupported metadata after
preview refuses. OS-managed provenance is not copied or treated as access permissions.

Targets come from explicit absolute `HOME`; a selected harness's nonmatching
`CODEX_HOME` or `CLAUDE_CONFIG_DIR` is an `env` refusal before config reads. Unselected
overrides are ignored. The Codex grant uses the
effective `SILTA_HOME`. The bounded TOML editor locates only the canonical bare
sandbox table and writable-roots key with a single-line JSON-compatible string
array. Foreign single-line values and opaque Codex TUI/model-availability/project
tables retain their exact bytes, including quoted model slugs and project paths;
the editor does not decode their keys. Duplicate matching roots, duplicate raw
definitions, escaped/quoted target aliases, dotted assignments, multiline values,
inline tables and unsupported shapes refuse before writes. The refusal tells the
human to add/remove only the selected root and retain other entries; a line recipe
is conditional on an absent key. It never changes sandbox mode, trust or
authentication. There is no overwrite flag. Configuring a root does not prove it is
effective in a managed harness (D42).

Installers serialize with an advisory lock on HOME and preflight all selected
targets. Markdown diffs come from validated owned spans; Codex diffs show only the
selected root's element delta. Unrelated text and foreign root values never become
diff context. Markdown blocks retain their insertion offsets.
Each file replacement is atomic; multiple replacements are not one
transaction. An I/O failure names the failing target/cause and completed paths, asks
the human to inspect permissions/structure, then offers a fresh preview/retry;
there is no rollback or process-crash guarantee. An unrelated editor does not honor
the installer lock. Hook runtime must be installed before settings that reference it.

| Target | Content |
|---|---|
| `~/.claude/skills/silta/SKILL.md` | The skill: when to use Silta, `silta guide`/`silta guide <topic>` for the current rules, and `silta brief` at session start. OpenCode reads it too unless it's disabled. |
| `~/.claude/CLAUDE.md` block | 7 generic lines: "If `silta where` resolves this repo: …; details: `silta guide`." |
| Claude Code **SessionStart hook** (`--hook`) | `silta agents session-start` consumes hook JSON, exports `SILTA_SESSION`, then runs the short bounded brief; silent if unregistered or on error. |
| Claude Code **Stop hook** (`--stop-hook`; D42, live run unverified) | `silta agents stop` consumes hook JSON and asks for handoff on fresh own claims with writes since handoff; loop continuations skip |
| `~/.codex/AGENTS.md` block | The same 7 lines |
| `~/.codex/config.toml` | Adds the effective `SILTA_HOME` (default `~/.silta`) to `sandbox_workspace_write.writable_roots` (D42, live run unverified) |
| Permissions (optional) | Deny tracker writes, e.g. `Bash(az boards work-item create*)`, `Bash(gh issue create*)` |

`--hook` opts into Claude SessionStart; `--stop-hook` adds Stop and requires
SessionStart for tool attribution. Both require selected Claude. With default target
selection they retain Claude+Codex; Codex-only with either flag is invalid. Installing
`--hook` preserves Stop; installing without either flag leaves settings unread.
Uninstall selected Claude removes both unedited owned groups;
omit hook flags on uninstall. Preview retries retain operation, selection and hook flags.
The hook command is included in the binary; settings are written last. It needs `silta`
on the harness PATH. Its installed shell command suppresses failed executable output and
returns zero, retaining successful brief text. Live harness loading and propagation remain
unverified and pending installer acceptance (D42).

Settings merge preserves unknown JSON values semantically; whitespace/key order may
normalize. It accepts duplicate-free objects/arrays with strings, null, booleans and
integers within ±(2^53−1); other numbers are refused before writes instead of rounding.
Only selected events' structure is inspected; unknown event shapes remain intact.
Edited, duplicate or mixed owned groups refuse. File, hooks-object and event-array
provenance preserve even preexisting empty containers. Event-array preexistence takes
priority over inherited file/hooks provenance when hooks are installed separately,
including user containers added between installs. Preview shows only owned group deltas,
while its token still binds every original byte and file mode. There is no overwrite flag.

The SessionStart protocol reads at most 64 KiB of stdin. Its 1.5 s process deadline
covers input, decoding, export and brief execution. A valid session is appended as an
export to `CLAUDE_ENV_FILE`, preserving existing exports even without a final newline.
The file must be absolute under HOME or an OS temporary root, with no symlink below
that anchor; it must be regular and singly linked, and the resulting file must fit
1 MiB. A missing leaf may be created privately. Exports use an advisory file lock;
an incomplete append is neutralized to blank lines without truncating another
hook's later data. Missing/unsafe ENV_FILE or malformed input silently succeeds
without context; the installed instructions tell the agent to run `silta brief` when
the hook printed none. Live propagation to Claude's later shell commands is unverified.

`silta session check` reads all workspaces without initializing or migrating storage.
Its JSON data is `{"tasks":[{"workspace":"acme","ref":"AC-1"}]}`; text lists scoped
`silta --ws <workspace> comment <ref> --kind handoff -F -` commands. A task needs
handoff only while this exact actor holds a fresh doing claim (under two hours),
without promotion, and has meaningful own writes since its last own handoff.
Creation and claiming alone do not count. Plan/step/task changes, discussion posts
and discussion state changes do. Repeating start does not erase earlier writes;
old-comment deletion is audited in the same transaction. Own event IDs after the
last handoff event (including a context-only unclaimed handoff) and own comment
sequences after the last handoff are compared
separately, so equal timestamps do not hide work. Older claim-release markers remain
recognized. A historical unclaimed handoff without an audit event may conservatively
request one extra handoff. Foreign and expired claims are omitted.

Stop uses the same query under the bounded hook gateway. If needed it emits raw
Claude `{"decision":"block","reason":"..."}` JSON with at most five scoped handoff
commands and `silta session check` for more. `stop_hook_active=true` skips to avoid
a continuation loop. Missing/unavailable stores and malformed input silently succeed;
Stop does not require or write ENV_FILE. It uses the payload's validated session for
attribution. Live continuation behavior remains unverified; follow the
[isolated harness acceptance](dogfood/agents-acceptance.md) outside the coding sandbox.

### `silta guide`

The full agent manual, printed by the binary and versioned with it. The installed
skill points at it instead of copying it, and Codex's block does the same, so every
harness reads the rules the binary ships. `silta guide <topic>` prints one
section. The default manual summarizes document decisions and points to `guide docs`;
that topic carries the executable document recipes. Topics are `when`, `start`, `recipes`, `docs`, `human`, `questions`, `blocked`,
`handoff`, `reviews`, `refusals`, `refs` and `output`, also listed in `guide --help`.
Topic names match exactly (case-sensitive). An unknown topic returns `invalid`,
naming the rejected topic and valid topics, with `next: silta guide --help`.
Guide JSON data has `text` and `topics`, plus optional `topic` naming the selected
section. `topic` is absent for the full manual; `topics` lists every available topic. Text
includes its terminating newline in both modes. `--quiet` preserves these reads.
The guide never opens the truth database or changes harness configuration; ordinary
command logging still applies. Native `silta help [command…]` remains available.
The manual covers commands shipped in the binary. Its text is the same in every
workspace. A setting that changes the rules gets one conditional sentence, and
`brief` names the workspace's non-default settings (D39). The guide covers:
- **When to use silta.** Cross-repo work, another app or backend, branch-as-app repos,
  anything you'd write a PLAN.md for, handoffs, review requests, meeting decisions.
  Not for trivial single-repo edits. Keep plans and results in Silta, never in PLAN.md
  or other repo plan files, and never create tracker items yourself. Exception: when
  the repository's own instructions require a plan file, write it where they say; that
  file is the plan of record, and the Silta task plan holds its path and branch or PR
  plus a short checklist of steps to tick, not its full text (D51). A conditional rule,
  such as plans in a plans folder only for work that spans several slices, requires a
  file only when its condition holds.
- **Session start.** If the hook already printed the brief, don't run it again. Once a
  task is chosen, run `silta brief --task AC-n`. Teach the [workspace selection
  precedence](#16-cli): explicit workspace, registered repository location, then the
  saved default outside registered repositories. Commands in a unique registered
  repository agree with its brief; intentional cross-workspace work uses `--ws`.
  Inference never persists selection. Recipes carry the brief workspace explicitly. Workspace ambiguity uses
  `--ws`; app ambiguity uses `--app`.
- **Recipes**, copy-paste ready:
  - `code grep --fetch` for the first read of another app's current remote-tracking
    ref, then `code show` against the same ref, with the cached retry on fetch failure
  - `task add --start`
  - `task plan` with a quoted heredoc (`<<'EOF'`)
  - `--step N --done`
  - which to use: `task plan`, `from-plan` or `task add`; never import or `--delete` a
    plan file the repository's instructions require, point the task plan at it
  - the `done` result template: what was done, decisions, what's left
- **Working for the human (D37, D38).** The human talks to you; you run `silta`.
  - Decide and record: make the choice, add a `decision` comment and carry on, unless
    it is one of these. Ask about: changing the scope; a new dependency; a public
    API, schema or migration; anything another app or the customer sees; deleting
    what you didn't create; anything irreversible; money. If `brief` shows
    `ask_about: short`, ask only about the last four; repository rules and
    human-only gates still apply.
  - When you need the human, put everything in one message: approvals, proposals to
    triage, questions. Never drip them one at a time.
  - Human-only commands: name the exact commands in your message, and after the human
    says yes, run them with `--approved "<their words>"`. Their answer covers the
    commands you named, and nothing else. Never write the words yourself. The human
    runs workspace removal directly in their terminal (§15).
  - When no answer can come (the human is away, or the harness runs without a human):
    don't wait. Leave a `question` for `@me` that lists the pending commands, write a
    handoff, and pick other work.
  - Proposals: usually none; never more than two per session, and only what you'd bet
    the human wants. `task add --start` is only for work the human asked for. A
    subtask of a task you still claim (`task add --parent AC-12`) starts as `todo`
    and is not a proposal (§8), so it needs no `--approved`; passing it only warns
    `approval_unused`. `submit`, `block` and a handoff release the claim, and a
    subtask added after that is a proposal again. If the human asked you to add a task for later, pass their
    words as `--approved`, so it becomes `todo` without triage (D39).
  - If `brief` shows `proposals: ask` (D39): don't propose. Name each idea and its
    `silta task add` command in your message, and add the ones the human wants with
    `--approved`. With no human present, list ideas under "what's left" in the
    handoff or the `done` result, never in a question, a TODO comment or a file.
  - "What needs me?" means `silta inbox --for me`, relayed as one short message with
    the choices to make. Map "the rest" only to proposals actually shown, and ask
    before running triage.
  - "Work the backlog": see §8, Working the backlog.
- **Questions:** ask in chat; record only when blocked beyond this session. Use
  `--to` for recipients and `--kind answer --reply-to` for answers; the asker or
  current claimer can `comment accept` an answer. Answer only as an addressee or
  to relay the human's chat answer. For questions addressed to a human, record a
  confirmed relay by resolving the question with an explanation. An agent asker
  cannot accept their own answer to such a question.
- **Blocked:** a question to the human doesn't block the task. If the human can
  answer, ask in chat, even about the customer. If only
  someone outside can (`ext:`) or another task must land first, keep doing what you
  can; block only when nothing useful is left. Leave a handoff before blocking,
  because block releases the claim. Silta sends nothing, so tell the human exactly
  what to ask whom, then pick other work. Never unblock
  while a blocker is open unless the human says so, and never write "waiting for…"
  into repo files or plans.
- **Handoff:** before stopping, check `session check` and leave a free-form note.
  Include verified work, gaps, next action, questions and the actual branch and sha
  when known. Optional waiting context does not create a blocker or question. Use
  the corresponding command when needed. A saved note never grants approval.
- **Reviews:** submit, read task discussion and reply to each finding with
  `--reply-to`, naming the change and proving test. Authors do not resolve findings
  unless assigned that responsibility.
- **Refusal table:** what to do for each error code (§16). Never use `--force`,
  `--steal`, `where --set/--unset`, `task promote` or `--allow-secret` on your own initiative, only
  with the human's words through `--approved`. Never create tracker items, or plan
  files the repository's instructions don't require.
- **Output:** text by default; `--json` only when parsing the result.

## 12. `silta brief`

```
silta brief [--task AC-12] [--app <slug>] [--topic <slug>…] [--budget 2500] [--short] [--hook] [--json]
```

Outside Git, `brief` uses an explicit `--ws` or the workspace saved by `ws use`.
It shows workspace settings, inbox and backlog. `--task` and `--topic` select
workspace context. `--app` requires a repository candidate. With no workspace
selection, `brief` gives scoped retry commands when workspaces are available.
The JSON location has reason `workspace_only`, low app confidence, an empty
string for `repo` and null `app` and `branch`. The installed SessionStart hook
stays silent outside Git. An explicit `silta --ws acme brief --hook` can request
the bounded workspace brief.

The default budget is **2 500 tokens** (estimated as chars / 4). `--short` and
`--hook` use about 800. Sections come in this order, each trimmed to fit:

1. **Location**: workspace, app, branch, confidence (plus candidates if low), and
   the workspace's non-default settings in one fixed line, each with a short
   gloss, separated by `; `, e.g. `settings: proposals: ask (ask in chat before
   adding a task); ask_about: short (ask only about what others see, deletes,
   irreversible steps, money)`. Trimming never cuts it. `--json` always has a `settings` object, empty when all are default
   (D39).
2. **Current task** (chosen as in §8):
   1. Blockers with the same guidance as a refused `task start`. Cap the quoted
      reason at 15% of the budget with a scoped inspection marker. Then show current
      facts for a handoff. The `claim` section distinguishes actual release
      (showing the release ref while live), unclaimed work, current ownership,
      expiry, unreadable claims and inactive work. Only a released, unarchived
      local Doing task gets a conditional start command. A deleted release note
      hides its ref without undoing release.
   2. Bounded `update` sections identify the latest visible decision since handoff
      and any newer activity by post ref or task event and time. Use the actual
      current release as the boundary even when its note is deleted or a later
      context note exists. Equal-time posts use database order. If a decision is
      also a task inbox item, show that item once ahead of the handoff. An unanswered
      maintainer question can be flagged separately from the caller's requests.
      For active Doing work `next_step` quotes the first unchecked step. Masked
      excerpts follow the overview limit (§16). These sections fit as whole units.
   3. The newest live handoff, chosen as `task show` chooses it (creation time then
      id; still shown once resolved, and then labelled `resolved`), with its ref,
      author and time. Its body is secret-masked, then quoted line by line with `> `,
      and capped at 15% of the budget's characters with a whole
      `(handoff trimmed; silta --ws acme task show AC-12)` marker.
   4. The caller's own inbox items on this task (see Inbox below), at most three,
      then one `questions: N open (M answered)` line counting the task's live
      unresolved questions, whoever they address. `task show` in `more:` has their text.
   5. The plan with step state: completed runs collapse (e.g. `1–7 done`) unless they contain open nested
      work. Open steps keep original numbering, and the tail is trimmed. A complete marker
      such as `(plan trimmed: 32/60; silta --ws acme task show AC-12)` names the last
      represented original step and total, including completed summaries. The count
      is replaced by “no steps shown (60 total)” when no step fits; freeform plans
      retain their text and use a marker without counts.
   6. The task description, trimmed after the plan to at most 600 characters, or 6%
      of a larger budget's characters (rounded down), including a complete
      `task show` marker. Global trimming keeps that marker
      whole whenever a partial description is displayed. Local capping marks the
      report truncated and leaves later app context eligible.
   7. (M2) review state and unresolved `changes` threads with their snippets
3. **Inbox**: the caller's own attention, read in the brief's snapshot as
   `silta inbox` reads it (same categories, order, eligibility and `next` commands,
   without the 12-item cap; proposals older than 14 days stay out) at the brief's one
   clock reading.
   Omitted when the caller has none. A header
   `inbox: N items for <actor> (M on this task)` counts every item and those shown
   under the current task; then at most three items not on the current task. A post
   item is `<kind> <ref> on <task> by <author>:` (an answer adds `to <question ref>`, a
   claimed-task `discussion` item its post kind), its body masked, cut to 200
   characters and quoted, then a `(trimmed; … task show <task> --timeline)` marker
   when cut and `clears on your next write to <task>` for a discussion item. A grouped
   or task-pointer item (ready, re-plan, due, proposal, promoted) is
   `<kind> <task refs>[ on <target>][ due <day>][ by <author>]:` with at most three
   quoted `<ref>: <title>` lines. Every item ends with its `next:` lines; a command
   an earlier item printed is not repeated. When the caller has any item, `more:`
   adds `silta --ws acme inbox`, which no trim removes.
   Document proposal items use the same bounded evidence and complete inspection
   and decision guidance as the inbox, with at most two members. Evidence may be shortened with an explicit
   marker; recovery commands stay complete. Rendered groups fit the optional budget
   without displacing current-task context. The header still counts every eligible
   group and the complete inbox recovery remains. Selection, rendering and trimming
   share one read snapshot. Text and JSON carry the same sections. Repeated protected
   document recovery commands appear once.
4. **App card** shows the app slug with its distinct display name in parentheses,
   its summary and environments (name and URL). It points to AGENTS.md at the resolved
   worktree's repo root with its on-disk casing, including for subpath apps, when the file exists.
5. **Neighbours**: edges in and out, printed with their canonical `edge:` refs and
   ordered by source app, target app, target service, kind and edge id. A configured
   path that resolves to a local blob at the selected app ref and subpath produces
   a complete, quoted `silta code show …` command. Unavailable references and
   neighbours with no configured code point to the workspace's `ws show`. Service
   edges with no code omit the pointer. Checks are bounded, use local Git objects,
   and reuse results for repeated references. Each command appears once. A
   successful `ws edit` warns if a saved edge's code cannot be verified locally.
   After the first Git timeout, the command keeps verified evidence and skips further
   probes. Workspace edits report timed-out or skipped references as
   `edge_code_unverified` and unavailable references as `edge_code_unavailable`.
   The probes use local objects with lazy fetching disabled, and brief hooks still
   apply their own deadline.
6. **Open tasks** for this app and its topics (top 8), ordered by priority then
   task sequence ascending, after explicit-topic matches, which rank first. When
   the selection exceeds eight, an omitted count is followed by one `next:` line per
   complete `task ls` command, for the app and canonical selected topics. Open statuses are todo, doing, review, blocked and visible
   proposals (the caller's proposals, or all for a human). Promoted and archived tasks
   are omitted. Topics come from `about` links on visible, unarchived, unpromoted
   tasks assigned to this app. Repeatable `--topic` adds topic slugs or normalized
   aliases. Their matching tasks may belong to other apps; duplicates appear once,
   and topics do not expand recursively. An unknown topic returns `not_found` with
   a workspace-qualified `ws show` command. The current task may also appear here.
   A workspace-only brief includes tasks across the workspace, filtered by
   `--topic` when supplied.
7. **Recently done**: the first line of each result, with the first 12 characters of `done_sha` when set, for the last 5
   matching tasks, ordered by completion instant then task sequence descending.
   Empty result text is omitted. Cross-app open rows name their app.
   Promoted and archived tasks are omitted. Brief alone uses the default 14-day
   archive threshold if the stored archive setting is unsupported, with a warning.
   A task whose `closed_at` cannot be read is left out of open and done rows, even
   when an archive override keeps it, and a
   body-free `closed_at_unreadable` warning counts such tasks; it never fails the brief.
8. **Decisions** (not yet shown): `decision` comments, plus decisions from meeting notes from M3.
9. **Docs**: current accepted, nonarchived docs appear beside their app, edge or
   service. Docs about the selected task's topics and explicit `--topic` selections
   appear before the glossary. Full mode shows at most two slug/kind/summary rows
   per item, ranking matching task/selected topics then slug. The summary is the
   first nonempty nonheading line, bounded; masking precedes selection
   and clipping. Remaining docs have a count and scoped `doc ls --about` command.
   Short/hook mode shows counts only and does not read revision bodies. Explicit
   `--short` keeps these semantics even with a larger `--budget`.
   Document annotations use spare space after the ordinary brief is fitted and at
   most 20% of its character budget, including headers and complete recovery commands.
   Whole annotations degrade to counts or are omitted; they never displace retained
   baseline content or open tasks. Omitted rows/annotations keep `truncated` truthful.
   Secret-bearing map refs are masked and use an unfiltered scoped `doc ls` recovery.
   **Doc gaps:** the app card and each neighbour edge that no doc covers get one bare
   `docs: none` annotation, in short/hook mode too; it names no command because its
   list would be empty. Covered means an accepted, nonarchived doc about the item, a
   pending proposal naming it (the same rule as the `doc_gap` hint, §8), or, for a
   service edge, an accepted doc about its service. Topics never get gap lines. Gap
   lines fit only after every doc annotation has been placed, so they never change one;
   an omitted gap line sets `truncated`. Gaps come from the data, never from which
   annotations fitted.
10. **Glossary**: aliases of the topics shown.

Output ends with one `more:` line per complete command, e.g. `more: silta brief --task AC-15`
then `more: silta task show AC-15`; no line joins commands, so none reads as a pipe.

`--hook` mode never indexes, never fetches, uses `where_cache` when it's fresh, and
prints nothing on error or timeout. Brief is deterministic for the same DB and git
state; the tests check this with golden output.

An explicit `--budget` overrides the default selected by `--short` or `--hook`.
The estimate covers rendered text; JSON syntax overhead is additional. Tiny budgets
retain the compact location, current task reference, non-default settings and complete
`more:` commands even when that minimum exceeds the requested budget. Candidate details
and their complete `brief --app` retries are budgeted before the task line in both
formats. Empty candidate lists are omitted. Recovery commands and trim markers are
kept whole; a marker remains even when zero plan lines fit. The normal budget omits
the redundant `brief --task` retry; short briefs retain it, preserving explicit
app and topic selections. Candidate retries retain task and topic selections too.
JSON contains compact `location` metadata, `settings`, optional `current_task`, ordered
`sections` (`id` and trimmed `text`), `more` commands and a `truncated` boolean.
Absent location app and branch values encode as `null`. Settings contains only
supported non-default typed keys (`proposals`, `review_gate`, `archive_after_days`,
`stale_days`, `ask_about`). Unsupported keys or values are omitted and produce a per-key
`setting_unsupported` warning with a secret-masked preview of at most 160 characters
plus an ellipsis. Text includes a protected “settings unsupported” hint naming at
most eight keys (40 characters each) and asking the human; further keys are counted. A malformed settings
document produces an empty settings object and a warning. This tolerant read does
not relax write-policy validation.

Automatic current-task ties use newest claim time (session matches), otherwise newest
update time (branch matches), then highest task sequence. Only local open, unarchived
tasks in candidate apps or unbound tasks without a foreign worktree qualify, including
blocked work. `where` and brief use this same ranked selector. Its selected task app
is task evidence in location resolution, after explicit app/single-candidate/override
rules. App cards, neighbours and app backlogs follow resolved `location.app`; the task
section names its own app, including when an explicit `--app` selects a different app.
Brief masks stored task-body secrets. Blockers include their follow-up date.

Hook mode has a 1.5 s process deadline, including environment
assembly, fails immediately on database contention and never populates `where_cache`.
A strict, zero-leeway watchdog timer alone owns that deadline; output can follow it only
by that timer's latency. The watchdog appends a best-effort body-free timeout record, then exits without running
exit handlers. Timeout and completion have exclusive log/output ownership; completion
cancels the watchdog explicitly before output. A required Git read reaching its
deadline records `hook_timeout` even when the process finishes in time. Optional
edge checks use the same budget and fall back to workspace inspection. Hook log appends are
nonblocking and
skip non-regular files; filesystem stalls cannot be absolutely bounded by `O_NONBLOCK`.

## 13. Indexing and search (M3)

- **Sources:**
  - Notes: frontmatter, title, date, sections by fixed headings (`Päätökset` /
    Decisions, `Toimenpiteet` / Actions, `Avoimet kysymykset` / Open questions).
  - Repo docs (`AGENTS.md`, `CLAUDE.md`, `README.md`, `docs/**/*.md`): read at the
    app's ref with `git show`.
  - Files over 512 KB are skipped with a warning. Text is decoded as UTF-8, lossily,
    with BOM and CRLF normalised.
- **Owned content** (tasks, comments, docs) is indexed from `change_log`. Before every
  `search` and `brief`, the reader catches up on the change log, which is cheap and
  incremental. So a write is searchable at once.
- **Sources** are re-indexed when the last index is over 10 min old. The work is done
  only by the process that wins the **lease** (`BEGIN IMMEDIATE` on `index.db` with
  zero busy timeout, lease 60 s). Losers carry on with the stale index. `--hook`
  never indexes.
- **Search:** `silta search <query> [--kind …] [--app] [--topic] [--archived]`.
  - Word index first (BM25); trigram results fill in for queries of 3 or more
    characters, deduplicated by ref.
  - Diacritics are never folded (`sää` ≠ `saa`).
  - A Snowball Finnish stemmer as a custom tokenizer is a later option.
- **Recovery:** a corrupt or version-mismatched `index.db` is deleted and rebuilt
  automatically. `silta index --rebuild` does it manually.

## 14. Verify (M3)

`silta verify` reports:
- **Code refs:** refs that don't resolve on their ref, or that point to a moved path.
- **Docs:** docs with incomplete configured-app evidence, never verified, or older
  than `stale_days`. Ordinary acceptance observations do not claim complete
  verification when clones or Git evidence are unavailable.
- **Links:** broken `[[…]]` links, and links using `previous_slugs`.
- **Repos:** repos not fetched in 7 days, and app refs that no longer exist.
- **Notes:** notes tagged with unknown app or topic slugs.
- **Done commits:**
  - a `done_sha` reachable from the app ref: `merged`
  - not reachable but the branch is gone: `unknown (squash or rebase?)`, never
    "unmerged"

`--fix-tasks` creates `proposed` tasks, deduplicated by fingerprint.

## 15. Export, backup, restore

- **Daily backup (M1):** on the first write of each day, `VACUUM INTO
  $SILTA_HOME/backups/silta-YYYY-MM-DD.db`, keeping 7. Every migration takes a backup
  first. Retention protects the current operation's snapshots and prefers valid
  dates through today over invalid or future-dated names. A recorded date counts
  as covered only while the owning home has a nonempty regular daily snapshot.
- **`silta backup`** takes an on-demand whole-database SQLite snapshot, including
  every workspace regardless of `--ws`, and reports its path. It publishes a complete
  `backups/silta-<day>-manual-<ms>-<unique>.db` from staging owned by that invocation.
  Concurrent invocations use distinct names. The next on-demand backup clears
  interrupted staging it recognizes as its own. It keeps seven on-demand files
  separately from daily and pre-restore backups. It requires an existing database
  file, and a missing-store refusal creates no files or directories.
  It does not export a text tree or run Git, and never advances `last_backup_day`.
  Backups and writes use the same resolved database file and its SQLite sidecars.
  A snapshot that detects a changed staging or backup directory refuses publication.
  Backup refusals report a fixed cause without exposing paths, SQL or stored data.
- **`silta export [--ws] [--to] [--commit]`** writes a byte-identical tree for the same
  DB state. YAML is written by a fixed emitter that quotes every scalar. Rows are
  keyed by `uid`; display refs are included for readability. Machine-local state is
  never written: repo paths, worktree overrides and task worktrees. Values the user
  configured or that record an approval, such as a source `root` or an approval's
  command, are written as stored, paths included, so a restore is exact. Invalid
  identifiers refuse publication and name the field. A safely printable workspace
  slug gives a scoped `ws show` for inspection before a human corrects the configuration.

  ```
  <root>/<workspace>/
    manifest.json        # format version, file list + sha256, counts
    workspace.yaml       # settings, repos (slug, remote), apps, envs, services, edges, topics+aliases, sources
    tasks/AC-12.md       # frontmatter + Description / Plan / Acceptance / Result
    tasks/AC-12.jsonl    # events, plan revisions, comments, review requests
    docs/<slug>.md, docs/<slug>.jsonl
    links.jsonl, alias_decisions.jsonl, approvals.jsonl
  ```

  **Formats 1, 2, 3 and 4** (the contracts restore reads):
  - New exports use format 4, which adds nullable proposal target snapshots to format 3.
    Format 3 omits per-revision comment reservations and
    their manifest count. The reader preserves exact canonical format-1, format-2 and format-3
    representations, including the schema named by an older tree. Format 2 always
    includes `doc_revision_allocations.jsonl` and `doc_comment_sequences.jsonl`,
    even when empty. Their record counts and the doc/revision/verification counts
    are present in the manifest; format 1 does not add these files or count keys.
    Format 2 includes documents, their immutable history and independent revision
    reservations. Format 3 retains the document revision allocation stream and
    refuses the obsolete comment stream. Format 1 cannot contain document files or streams.
  - **Values.** Every value is a double-quoted string, integers in decimal; a NULL
    column is left out. Only `"`, `\`, controls (U+0000–U+001F, U+007F–U+009F),
    U+2028, U+2029, U+FEFF, U+FFFE and U+FFFF are escaped: `\"`, `\\`, `\n`, `\r`,
    `\t`, else `\uXXXX` with uppercase hex. So a row is at once a JSON object and a
    YAML flow mapping, `{"key": "value", …}` with `", "` and `": "` separators.
    JSON-array columns and `settings` are written as their stored text. SQLite text
    as Silta reads it ends at U+0000; owned document bodies instead retain complete
    UTF-8 bytes, including existing NUL bytes.
  - **Keys and references.** Keys are the column names, in schema order, `uid`
    first. A foreign key is written as its target's `uid` under the column name
    without `_id` (`repo`, `app`, `parent`, `thread`, `topic`, `from_app`, `to_app`,
    `to_service`). Integer ids and `workspace_id` are never written; the file implies
    the workspace or the task. Imported row UIDs and UID references must be nonempty
    ASCII without NUL; no other opaque-ID grammar is imposed. Restore checks this
    before building identity maps. Ordinary document and export reads use stored
    identities directly. Export still requires completed migrations.
  - **Order.** Rows in id order (rowid for `topic_alias` and `alias_decision`), and
    tasks by `seq`, so the bytes don't depend on integer ids. Files in byte order of
    their path. Every listed file is always present; a file with no rows is empty, and
    any other file ends with a newline.
  - **`workspace.yaml`:** a `workspace:` row (`uid`, `slug`, `name`, `task_prefix`,
    `settings`, `next_task_seq`), then the sections `repos`, `apps`, `environments`,
    `services`, `edges`, `topics`, `topic_aliases` and `sources`, each `<name>:`
    followed by `  - <row>` lines, or `<name>: []`.
  - **`tasks/<ref>.md`:** `---`, one `<key>: "<value>"` line per task column (`ref`
    first, then `uid` and schema order, without the four bodies), `---`, then
    `## Description`, `## Plan`, `## Acceptance`, and `## Result` when the result is
    not NULL. Each body sits between two fence lines of `~`, longer than any run of
    `~` in the task's bodies and at least three: heading, fence, the body, a newline,
    fence.
  - **`tasks/<ref>.jsonl`:** one row per line, `table` first: `task_plan_rev`, then
    `task_event`, `comment` and `review_request` rows.
  - **`docs/<slug>.md`:** document metadata in front matter, followed by each
    revision in increasing number order under `## Revision <number>`. Bodies use
    the same literal fenced representation as task bodies, including empty bodies.
    **`docs/<slug>.jsonl`** holds revision metadata without the body, followed by
    verification and revision-owned comment rows. Format 4 adds nullable
    `about_targets`: an array of `{kind,uid}` identities. Known snapshots
    are nonempty, unique, use fixed map kinds and admitted UIDs, and match their
    display refs in count and outer kind. They may name removed targets; validation
    never resolves historical spelling through today's map. Formats 1–3 keep their
    original key sets and unknown identities. Nullable historical metadata
    stays absent; original about refs and verification evidence stay literal even
    when their map targets have been removed. Restore requires current title and kind
    to match their accepted revision, and an unarchived accepted doc needs live attachments.
  - **Document allocation streams:** `doc_revision_allocations.jsonl` holds each
    reserved `slug` and its next revision number, including names without a doc.
    Its positive decimal floors have byte-sorted keys. Format 2 additionally holds
    `doc_comment_sequences.jsonl`; the reader retains its canonical string rows
    only to check historical bytes. Those reservations do not control restored allocation.
  - **`links.jsonl`:** `from` and `to` are the uids of the linked rows; a link to a
    plan revision names the task's uid in `to` and the revision in `to_rev`, the key
    right after `to`.
  - **`approvals.jsonl`:** the approval rows whose workspace is this one. Approvals
    with no workspace aren't exported.
  - **`manifest.json`:** a JSON object, two-space indented, one key per line:
    `format`, `schema` (the last applied migration), `workspace`, `counts` (rows per
    exported table, on one line in byte order of table name) and `files`, one
    `{"path": …, "sha256": …}` entry per line (lowercase hex) for every other file, in
    path order.
  - **Schema.** A tree names its schema. A reader accepts a schema it knows and
    refuses a newer one (`env`, update silta). A key added by a later migration is
    absent from an older tree and reads as its column default; a change that can't be
    read that way takes a new format number. The reader checks the form, byte for
    byte; restore checks the references.
  - **Not written:** `repo_path`, `worktree_override` and `task.worktree` (machine
    paths), `meta`, `change_log`, and `seq_counter` beyond `next_task_seq` and the
    document revision allocation stream.
  - **Refusals, with nothing written:** a database with unknown migrations,
    unknown link kinds, invalid workspace or map identifiers, or an invalid
    generated file path. Every generated file path stays inside the workspace tree.
  - **Target.** `--to` defaults to `$SILTA_HOME/exports`; a relative root is taken
    from the working directory. An argument starting with an unexpanded `~` is
    refused. Export replaces
    `<root>/<workspace>/` only when it is absent, empty, or this workspace's previous
    export: a supported-format manifest naming the workspace, and no file it doesn't list
    (`.DS_Store` aside; listed files may be missing). The ownership check requires
    a readable regular manifest file. Anything else is refused for the human to decide. A target that overlaps a registered repo is refused, so workspace
    data never lands in a code repo. Exports are serialised, each reading its
    snapshot under the lock, so the last one written is the latest state. Lock
    acquisition retries for at most five seconds of spacing, then answers `busy`.
    The new
    tree is staged in a directory of export's own next to the target, created under a
    unique name, and swapped in, so a reader sees one tree or the other, never a mix;
    a volume without an atomic swap moves the old tree aside first, and puts it back,
    or keeps it and names it, when the new one can't take its place. Export removes
    only the target it replaces and its own work directory, and keeps that directory
    when the replaced tree turns out to hold a file export didn't write. Work
    directories are hidden siblings of the target, `.<workspace>.export-XXXXXX`; each
    one export doesn't remove, including one a crash left, is an `export_leftover`
    warning saying why it is there, on success and on failure alike, and so is a root
    export can't list. An entry export can't read refuses the target. When even the
    no-swap fallback can't move the previous tree back, the error names where it is
    kept and its `next` moves it back only while the target is still absent.
    The export root's ancestor directories, both as supplied and with symlinks
    resolved, are flushed through the filesystem root before staging on every
    attempt: an existing directory may have survived an
    earlier interrupted preparation without its name being durable.
    Staged files and directories are flushed before publication. The publication's
    directory entries are flushed before removing the previous tree. If that final
    flush fails, the error says the new tree was written and names the retained
    work directory instead of claiming the previous target is unchanged. On a first
    export the retained work directory can be empty; the new tree is at the target.
    The tree is owned by export: edits to it are overwritten by the next export.
  - **Git commit.** `--commit` requires an existing Git work tree at the export root,
    checked before writing. Under the export lock it stages the workspace, checks
    the staged diff for that path, and commits only that path when it changed.
    Git treats the pathspec for each of those operations literally.
    Other staged paths remain staged. Git has closed stdin and terminal prompts disabled.
    The receipt's `sha` is present only when this invocation made a commit; an unchanged
    export makes none. Manifest files (and the manifest itself) ignored by Git produce
    `export_ignored` warnings naming their paths; the disk tree remains complete.
    A Git failure after publication reports that the tree was written and retrying
    the same export is safe, preserving coverage and leftover warnings.
- **`silta restore <dir> [--dry-run]`** is backup restore and machine moves, with
  **replace** semantics for one workspace. `<dir>` is the `<root>/<workspace>` that
  holds `manifest.json`; the workspace comes from the tree, and a `--ws` naming
  another one is refused. An argument starting with an unexpanded `~` is refused.
  - It is human-only, except `--dry-run`: it replaces the workspace's settings, which
    only the human changes (D39). The dry run ends with the command to approve,
    carrying `--manifest <sha>`, the first 12 hex digits of the manifest's SHA-256.
    A supplied prefix must have 12 to 64 hexadecimal digits. A mismatched prefix
    refuses the tree, so the human approves the tree they saw. An agent's approved
    run records its approval, naming that prefix.
  - It checks the manifest checksums first and refuses partial or tampered trees,
    then everything the form doesn't show: integer values, settings as `ws edit`
    accepts them, unique uids, slugs, aliases, plan revisions and comment seqs,
    references that resolve inside the tree, and no parent cycles. Workspace, app,
    repo, service and topic slugs and the task prefix must follow the workspace
    identifier grammar in all supported export formats. Restore refuses when the
    incoming counter or highest task sequence would leave no usable next task ref.
    A destination whose existing counter is exhausted also refuses restore because
    task refs cannot be rewound. A database of a newer schema is refused, and so is a tree whose uid, task
    prefix, row uids or approval uids another workspace holds.
  - The replace happens in one transaction, and nothing is written on failure. The
    workspace keeps its row; its other rows are deleted and the tree's inserted.
    Approvals are never deleted: the tree's are added when missing. The task counter
    never rewinds, so task refs already cited are never reused. Comment refs of
    comments the restore removes can be reused; the dry run lists their tasks as
    changed. Before committing, the workspace is read back and must render as the tree
    does. Document revision reservations retain the larger current or incoming
    floor, including names whose docs the tree removes, so restoring older history
    cannot reuse a revision ref. Revision-owned comment counters are rebuilt as
    one past the highest retained comment number, including deleted comments; no
    comments means 1. Exhausted numbers remain exhausted. Incoming legacy reservation
    gaps and current gaps are ignored, as D47 permits reuse after discarded history.
    The self-check permits merged revision floors and the explicit format/legacy-counter
    normalization while keeping document, revision, comment, body and link truth exact.
  - Repo paths and worktree overrides stay for repos and apps the tree keeps, and a
    task's worktree while its claim and branch are unchanged. Other repo paths are
    re-resolved with `silta init --scan`.
  - Replacing a workspace first takes `backups/silta-<day>-before-restore-<ms>.db`,
    which counts toward the 7 backups kept; a refusal found inside the transaction may
    leave it. If the same restore takes the day's backup too, retention protects both.
  - `--dry-run` runs the same transaction and rolls it back, so it finds every
    refusal the real run would. It never changes a workspace, though like any write it
    may create the database and take the day's backup. It reports what would change:
    tasks removed or changed since the export, row counts of the other tables,
    settings, the ref the next task would get, approvals added and claims replaced.
    JSON includes `docs: {before, after}`, `changed_docs` and `removed_docs`.
    Document identity and complete rows, records and outgoing document/comment
    links use literal UTF-8 bytes;
    allocation-only changes do not mark a document changed. Document counts have
    their own field; other row counts include `doc_rev`, `doc_verification` and
    combined task/document `comment` rows, while allocation counts stay in the manifest.
    Displayed document references, workspace identities and before-restore snapshot
    paths mask credential-shaped values. When a workspace or restore path cannot be printed safely, recovery is
    the agent command `silta ws ls`, without manifest or approval suffixes.
  - A tree of an older schema restores the columns later migrations added at their
    defaults.
  - It is **not** a merge, and not a sharing mechanism (Q3).
- **Importers** (M4): `silta import --from dex|beads|backlog-md <path>`. Imported tasks
  become `proposed`, with a `source` link to the original id.

### Remove a mistaken workspace

`silta ws rm <slug> --dry-run` lists owned row counts, default selection and
live or uninspectable registered clones without initializing or changing storage.
The human runs `silta ws rm <slug>` directly in their terminal. Removing the saved
default or a workspace with a live or uninspectable clone requires `--allow-active`.
The preview and uninspectable clone refusal identify affected paths and give the
full human command. The removal clears those registrations and leaves the files
on disk.

The write rechecks the workspace and registrations. If an inactive path changes
while removing without an override, preview again. Removal publishes a fresh SQLite
backup and a validated recovery tree before deleting the owned graph in one
transaction. Use the printed `restore --dry-run` to inspect the recovery tree,
then run restore directly or approve the agent's exact restore command in chat.
The restore recovers the workspace without replacing others. The whole database snapshot includes machine-local registrations
and worktree information. The portable tree follows the export portability rules
above. The v10 writer floor prevents older selectors from saving a workspace
that was deleted before their write.

## 16. CLI

**Conventions:**
- Every command accepts `--ws`, `--json` and `--quiet`.
- Workspace commands (`task`, `comment`, `inbox`, `code`, `repo fetch`, `export`,
  `ws show|edit`) select the explicit `--ws` (or workspace slug argument for `ws`),
  else the unique workspace of the registered repository containing cwd, else the
  current workspace saved by `ws use` outside registered repositories. The slug argument wins over `--ws` for `ws`.
  An unknown explicit workspace refuses. A stale current workspace refuses outside
  registered repositories; it cannot block a unique registered location.
  Location fallback matches canonical Git common directories, including linked
  worktrees, nested directories and symlinks; app ambiguity does not prevent workspace
  selection. Duplicate registrations within one workspace count once. Missing or broken
  registered paths are skipped; broken cwd Git metadata returns `env` when inference
  is needed. Multiple matching workspaces return `ambiguous_location` (exit 4), with
  scoped read-only `ws show` candidates and instructions to retry using `--ws`.
  Without a location match, current selection applies; absent selection preserves
  the existing refusal or starter `ws edit` behavior. Ambiguous or broken location
  refuses even with a valid current selection, before any workspace mutation. Inference
  never saves `current_workspace`, initializes storage, or outranks an earlier input
  or authorization refusal. Preparation never replays commands or consumes stdin.
  Command logs use the resolved existing workspace (§19), including the captured
  outside default after a location no-match. Ambiguous/broken selection, or absence
  of both location and default, carries no workspace tag.
  `where`, `brief` and status retain their location-first rules. Help and parse errors
  and commands without workspace scope do not infer a workspace.
- Bodies come from `-m <text>` or `-F <file|->`. The positional source to
  `task from-plan` follows the same file and stdin rules as `-F`. Supplied file or
  stdin bodies accept up to 65,536 bytes of valid UTF-8, including any headers. A
  named source must open a regular file. Unreadable files, nonregular named
  sources, invalid UTF-8, embedded NUL bytes, and input beyond the byte ceiling return `invalid`
  and help for the invoked command. The help command includes the workspace when
  its name can be printed safely. Stdin can be a pipe, and overflow is refused
  when its first extra byte arrives. Content checks for each command still apply.
  Interactive `task edit` and `ws edit` require terminal input and terminal stderr. Both editor output streams
  go to that terminal, leaving Silta's stdout for its own output. Editor output also
  refuses embedded NUL bytes. These commands
  return `usage` and point to `-F` without a terminal or file input. A task edit also
  points to the scoped `--print` command when the task can be read, or to command help
  when it cannot. The separate `task edit --app` mode needs no terminal or input file.
  Editor startup failures return `env` with help for the edit command.
- Refs follow §5.1.
- Human-readable text and quiet views of stored content mask secrets before
  replacing terminal control characters with spaces. Multiline bodies preserve
  tabs and display CRLF, CR and Unicode line and paragraph separators as LF.
  Inline fields stay on one line. Document pages and numbered plans preserve
  their existing LF coordinates.
  Structured JSON values, edit documents and exports use their existing data
  contracts. Task link URLs mask credential matches in both text and JSON views.
  The brief quotes every stored block-reason line in both projections,
  before its generated recovery commands.
- Shell completion is generated by ArgumentParser; task ids and app slugs have no
  dynamic completion.
- `silta` with no arguments runs `silta status`: workspace, app, inbox count, and
  my claimed tasks:
  - `workspace acme, app api, inbox 3, claimed AC-12 AC-14`. The workspace is `--ws`,
    else the registered repository's (§7), else the current one. The app is
    `(unresolved)` at low confidence, and the line then ends `; next: silta where`;
    it is `(unregistered)` outside a registered repository of that workspace.
    `inbox` counts the caller's own `silta inbox` items, the omitted ones included
    (no `--all`); `claimed` lists, in task order, the tasks whose claim is the
    caller's exact actor, or `none`.
  - When no workspace resolves (no `--ws`, registered repository, current workspace
    or database), it prints `No workspace here; next: silta where` inside an
    unregistered Git repository, else `No workspace here; next: silta ws ls`, and
    exits 0. An unknown `--ws` is `not_found`; other location failures are reported
    as by `where`, and location warnings are left to `where`.
  - `--json` data is `{"location","workspace"?,"app"?,"inbox"?,"claimed"?}`:
    `location` is `resolved`, `unresolved` or `unregistered`; `workspace`, `inbox`
    and `claimed` (`[{"ref","title"}]`) appear together when a workspace resolves,
    and `app` when it resolved. `--quiet` prints the same line.
  - It is a read: it never fetches, initializes, migrates or writes `index.db` (a
    fresh `where` cache may be reused), and writes nothing but its log line (§19).

**JSON envelope:**

```json
{"data":{…},"ok":true,"schema":1,"warnings":[{"code":"ref_stale","message":"…"}]}
{"error":{"code":"rate_limited","message":"30 comments on AC-12 in 10 min",
  "next":["silta comment AC-12 --kind comment -F -   # one summary instead"],"next_by":"agent",
  "retry_after_s":240},"ok":false,"schema":1,"warnings":[]}
```

- One line per output. Keys are sorted by Unicode code point at every level, so output
  is byte-stable.
- `warnings` is always present. `retry_after_s` is present only when set.
- Doctor's unhealthy envelope also carries the full report in `data` alongside `error`.
- `next_by` says who acts on the `next` commands: by default `human` for `human_only`
  and `env`, otherwise `agent`. An error can override its code's default. A proposal refusal
  shown to an agent is `human`, because its `next` is the human's triage. A code
  read's timeout or failed `--fetch` (§10) is `agent`, because narrowing the read or
  reading the cached ref comes first. The human works through an agent
  (D38), so for `human` the agent asks the human in chat. If a `human_only` retry
  includes `--approved`, the agent runs it with the human's words after they say yes.
  For workspace removal the human runs the retry directly.
- `schema` is the envelope version. Before DF0, data shapes may narrow without a
  `schema` bump; from DF0 on they only gain fields, and any other change bumps
  `schema`.
- `task ls --json` returns one summary per task (D40): `ref`, `title`, `status`,
  `priority`, `archived`, `links` (`rel` and `target`, masked as in `show`, so a task
  can be found by its issue URL), `created_by`, `created_at`, `updated_at`, and when
  set `app`, `parent`, `claimed_by`, `claimed_at`, `external_ref`, `waiting` and
  `follow_up_at`. Bodies
  (description, plan, acceptance, result) come from `task show`, which returns the
  full detail, `parent` included.
- `task ls --overview --json` keeps list order and adds `overview` to each summary.
  It contains `steps`, `steps_done`, optional `next_step`, `latest_kind`, `latest_at`
  (UTC), `latest_text`, and `latest_ref` for a discussion post. The two excerpts
  are masked, made single-line and limited to 120 characters including any ellipsis.
  A fully masked checkbox line omits `next_step` and still counts toward progress.
  `question_for_caller` and `question_for_human` follow the inbox rules for local
  work. On local Doing tasks `claim_state` is `mine`, `other` (a different live
  session), `expired`, `unreadable`, `unclaimed` or `handed_off`. On blocked tasks
  `follow_up_state` is `overdue`, `today`, `future` or `undated` independent of
  `waiting.ready` and `waiting.dropped`.
- `task plan --json` returns `ref`, `plan_rev`, `steps` (the checkbox count) and
  `steps_done`, and for a `--step` tick also `step`, `done` and `title`. The plan
  itself comes from `task show`.

**Text errors** go to stderr: one line, the wait if there is one, then the commands, so
the output always ends with what to run:

```
error: 30 comments on AC-12 in 10 min [rate_limited]
retry after: 240s
next: silta comment AC-12 --kind comment -F -   # one summary instead
```

When `next_by` is `human`, the lines read `ask human: <cmd>` instead of `next: <cmd>`.
Several `next` commands are alternatives, best first: run one. `not_found` names what
wasn't found, and says when it was the parent or a blocker (`Parent task AC-9 not
found.`); a missing app or topic points at `silta ws show`, which lists them, and an
unknown `--ws` names the workspace.
Task recovery commands preserve a known workspace, so a noncurrent workspace remains
selected when following a hint. Early human-only refusals preserve an explicit
`--ws` without reading storage. Invalid task values, an unreadable `-F` file
included, point to the failed command's help. A busy retry names only the parsed command path, without body-bearing
arguments.

- The `task edit --app` receipt includes `app_change` on change, with `from` and `to`
  app slugs when set and `children_on_previous_app` listing child refs that can still move.

**Streams and global flags:**
- Text mode: data on stdout; errors and warnings (`warning: <message> [<code>]`) on
  stderr.
- `--json`: everything on stdout, including errors. stderr stays empty unless debug
  output was turned on explicitly.
- `--quiet` hides a write's receipt text. It still prints data: the refs a write
  created (`task add`; `task from-plan`, one per line, and a `--dry-run`'s preview),
  and the data from reads (`task ls`, `task show`, `task edit --print`, `ws
  ls`, `ws show`, `schema`, `guide`). Warnings and errors still show; with `--json` it changes
  nothing.
- `--json` and `--quiet` may come before or after the subcommand.
- `--help` (`-h`, `help [<command>]`) and `--version`, on any route before `--`,
  print plain text and exit 0 without reading the environment; `--json` may precede
  or follow them.
- Parse errors are `usage` (exit 1) even with a broken environment, so `env` comes
  only after argv parses; with `--json`, stdout carries the envelope and stderr is
  empty.
- Its message is one line of at most 200 characters, and `next` is
  `silta <command> --help` for the command that was being parsed. A parsed but
  invalid value is `invalid`.
- An unexpected error (a bug) is `env` (exit 9), with the message
  `internal error (bug): <description>`, `next_by: human` and `next: silta doctor`.
  The arguments are never echoed, because they can carry bodies (§18).

**Exit codes and error codes.** Every error message ends with the next command to
run.

| Exit | Codes | Agent should |
|---|---|---|
| 0 | — | — |
| 1 | `usage`, `invalid` | Read `silta <cmd> --help` and fix the call |
| 2 | `not_found`, `unregistered` | Check the ref, or carry on without silta |
| 3 | `human_only` | Ask the human in chat. They run `ws rm` directly. For other commands, rerun with `--approved "<their words>"` after they say yes. |
| 3 | `read_only_promoted` | Leave it to its tracker and pick other work |
| 4 | `ambiguous_location` | Retry with `--ws <slug>` for workspace ambiguity or `--app <slug>` for app ambiguity |
| 5 | `busy` | Retry once after a few seconds |
| 6 | `conflict`, `claimed`, `stale_rev`, `lease_taken`, `blocked` | Re-read, then decide; don't steal, and don't unblock while blockers are open |
| 7 | `gate` | Request a review or ask the human |
| 8 | `rate_limited` | Wait for `retry_after_s`, or summarise |
| 9 | `env` | Report the printed fix to the human |

**Commands.** One command path per line; `silta schema` describes arguments.
Only an exact trailing `[M2]`, `[M3]`, `[M4]` or `[M5]` marks a future command.

```
# setup & health
silta init
silta ws edit
silta ws show
silta ws ls
silta ws use
silta ws rm
silta repo fetch
silta agents install
silta agents uninstall
silta doctor
silta guide
silta schema
silta session check

# context
silta status
silta where
silta brief
silta code show
silta code grep
silta code log
silta code ls
silta search [M3]

# tasks
silta task add
silta task ls
silta task show
silta task edit
silta task start
silta task plan
silta task from-plan
silta task submit
silta task unblock
silta task block
silta task done
silta task drop
silta task triage
silta task archive
silta task keep
silta task link
silta task unlink
silta task promote
silta task diff [M2]
silta task review [M2]
silta task request-review [M2]

# discussion
silta comment
silta comment resolve
silta comment reopen
silta comment accept
silta comment delete
silta inbox
silta inbox take [M2]

# docs (available; planned proposal/review commands are described in §9)
silta doc ls
silta doc show
silta doc edit
silta doc archive
silta doc propose
silta doc triage

# maintenance
silta export
silta restore
silta backup
silta index [M3]
silta verify [M3]
silta import [M4]
silta open [M5]
```

`init --scan` options name only a new workspace, so they are refused together with
`--ws`, which rescans an existing one and matches its slug without regard to case. A
chosen `--slug` and `--prefix` keep their
case, use the same identifier shape as `ws edit` (letters, digits, `_` or `-`,
starting and ending with a letter or digit), and task refs read `<prefix>-<n>`
(`AC-1`). A repo's slug is its directory name normalized — lowercased, other characters
to `-`, trimmed — so `My Projects` becomes `my-projects` and no directory is renamed. A clone whose slug is
`none` is refused, because that word means non-code work, and the conflict names its path.
The DF3 onboarding scans only the chosen clones:
`silta init --scan ~/acme/api ~/acme/web --slug acme --prefix AC`.
A populated `ws ls` lists workspace slugs, names and task prefixes in tab-separated
columns. Ordinary text includes the column headings. `--quiet` prints the data rows.
An empty `ws ls` prints a scan command from a Git checkout or `silta init --help`
elsewhere. The command supplies valid naming options when the checkout name
would give an invalid workspace slug or task prefix. Its JSON includes `next` and
`next_by` for the empty list.
A successful scan lists the workspace and its sorted registered repository and app
slugs. Text shows a distinct app display name in parentheses beside its slug. JSON keeps
the `apps` slug array and includes optional `app_names` rows with `slug` and `name`
for the listed apps that have distinct names. Text tells a human how to open the
workspace editor and tells agents to ask before editing. Text and JSON give one
read-only, workspace-scoped `ws show` next.
`ws edit --dry-run -F <file>` previews an edit to an existing workspace. Use
`-F -` for stdin. It reads the same stamped snapshot as a save and reports the
proposed adds, removals, renames and all blocking references. Preview needs no
approval and writes no workspace state. When adding or removing map items,
a successful save lists the affected references. A rename receipt additionally
counts the attached docs, tasks, edges and environments that kept their identities.

A scan with a missing root or no Git repositories returns `invalid` and creates
no workspace. A bare `init` prepares the database and points to scan help.

## 17. Storage, concurrency, technology

### Concurrency model

Every CLI call is its own short-lived process, and several agents run at once.
- **Writes:** every write is one `BEGIN IMMEDIATE` transaction, with
  `busy_timeout = 5 s` and up to 3 retries with jitter. After that, exit 5 `busy`.
- **Sequence numbers** are allocated inside the same transaction as the row. Tasks
  use `seq_counter`. Doc revisions use `doc_rev:<workspace_id>:<slug>`, honoring its
  stored reservation and bootstrapping above all retained accepted/proposed revisions.
  This scope follows the public name rather than replaceable doc row ids. Task
  comments use `max(seq)+1` across all retained rows under
  `BEGIN IMMEDIATE`: the append-only table supplies its own high-water mark, including
  soft-deleted and imported/older comments without counter rows, so refs are never
  reused and no counter bootstrap state is needed. Doc-revision comments (M2) use
  `seq_counter` scope `comment:doc_rev:<id>`, allocated with their row.
- **Claims and leases** are compare-and-set inside `BEGIN IMMEDIATE`.
- **Workspace edits** capture the selected configuration before launching the editor
  or reading `-F`. The save verifies the baseline in its write transaction. Every
  `ws show` projection carries a YAML comment tied to the workspace identity,
  the canonical configuration, and the app and topic UIDs. An identically
  configured replacement still invalidates a draft. Keep this comment when editing a file or pasting it
  into the interactive editor. A stale comment or a competing change returns `conflict`. Malformed or duplicate baseline
  comments return `invalid`. A stale interactive edit keeps its private YAML file
  with the original baseline. Review fresh `ws show` output and reapply your edits
  there before retrying. Hand-authored YAML with no baseline comment uses the
  configuration at command start. App entries accept an optional `name` display label
  as described in [Appendix A](#appendix-a--example-workspace-silta-ws-edit-yaml).
- **Read commands never change `silta.db`'s contents and never migrate.** Archiving is
  computed, and caches are best-effort writes to `index.db`. A read may recreate the
  `-wal`/`-shm` files that another SQLite client, or copying `silta.db` alone, left
  absent, unless `silta.db` itself is read-only. Changes not yet checkpointed into
  `silta.db` are lost with a missing `-wal`; backups and exports (§15) are the way to
  move or copy data.
- **Migrations:**
  - GRDB `DatabaseMigrator` applies atomic migrations excluding competing writers.
    Initialization is serialized across processes by an advisory lock at the
    resolved database target directory. The lock covers database mode setup,
    pending-migration discovery and the pre-migration snapshot. Concurrent openers
    wait, then see the migrated schema.
  - Migrations raise `meta.min_writer_version` when older writers could misinterpret
    the changed write semantics (D32); admission or additive metadata alone need not
    raise it, as v7 demonstrates. Every
    write transaction checks it, not just at open: an older binary, or an older app
    that's still running, gets exit 9 "update silta" and never writes. An older
    binary that meets a newer schema never migrates it, and keeps writing while
    `min_writer_version` allows; one that has diverged (it also lacks a migration of
    ours) is refused. A migration raises the version whenever an older writer's normal
    writes could leave data a newer reader misreads (D32).
  - A `VACUUM INTO` backup is taken before each migration.
- **Change signal** (from M5): after each commit, `notify_post("com.valtteriluoma.silta.changed")`.
  The app checks `PRAGMA data_version`. If the configured database is replaced, it
  opens a new probe and reloads even when the new connection reports the same number.

### Language: Swift (decided)

Swift 6.4 is installed and matches the existing personal projects (photo-export,
poimi): Swift 6 language mode, Swift Testing, a pure domain package with a boundary
script, swiftlint and swift-format. The native SwiftUI app uses the same `SiltaCore` through `SiltaAppSupport`.

Rust would win only if:
- Windows teammates must run `silta` themselves, or
- Turso becomes required.

**Layout.** The Swift package uses Swift tools 6.2, Swift 6 mode and a macOS 15
deployment floor. [Coding guidelines §5](coding-guidelines.md#5-layout-and-naming-d25)
maps the targets and folders, including the native `App/SiltaApp.xcodeproj` project
and `Evals/` (§21).

**Native viewer.** The app owns its route, typed task/connection/document selection
and each route's inspector flag. Its Docs reader has a separate loader keyed on
workspace, attachment/archive scope, data version, immutable revision and view.
Lists, history, bodies and comments page explicitly. Reload failures retain the
last displayed value, and an older failure cannot settle a newer read. Native
views import only `SiltaAppSupport` and Apple frameworks; document formatting uses
Foundation Markdown and SwiftUI. Markdown links show their full absolute
HTTP(S) destination beside the label. Activation checks that the URL still has
an HTTP(S) scheme and a host. Other destinations appear as selectable labels.
These projections do not change CLI JSON.

The Debug app's [control plane](mac-app-control.md) runs against an isolated
fixture. Its windowed actions delegate to the app's handlers, and their copy
results stay in the run's private response files.

**Dependencies:** GRDB.swift, swift-argument-parser and Yams (parsing only; export
uses its own emitter), all MIT or Apache-2. Git runs as a subprocess.

**Distribution:**
- For development, the [combined installer](getting-started.md#2-install-the-cli)
  builds Silta Dev and the CLI and installs them separately.
- From M5: the CLI is embedded in `Silta.app` (`com.valtteriluoma.silta`), signed with
  your personal Developer ID team, as Photo Export's GitHub release is. It's not
  sandboxed, because it runs `git` in arbitrary repos.

### Database engine

SQLite through GRDB, using the system SQLite (FTS5 and trigram included). The
alternatives considered are summarized in [D12](decisions.md#technology).

## 18. Security & privacy

**Secret guard (M1).** It scans every task text, comment, plan, result and doc
revision before the write. It checks only the fields a write changes, each changed
field whole rather than its changed lines. Rule updates do not rescan unchanged
stored fields. Material missed by an older rule stays until the field is edited, and
text a human kept with `--allow-secret` doesn't block their later writes.
- **Rules:** a pinned, versioned regex set covering:
  - private-key armour, including PGP and SSH2. An unfinished block can start on
    its own line, or carry enough base64 evidence after an inline or annotated
    opening marker. Flattened payloads start at the marker or its annotation.
    Single and double escaped line breaks and payload slashes count, with the
    enclosing field kept intact. Format-specific preambles can precede a payload.
    Inline redaction ends at a whole payload token and retains trailing punctuation.
    The first payload line and a continuation after
    a blank need enough base64 to distinguish them from short prose. A quote or
    list continues across a blank only inside its Markdown container.
  - Azure storage `AccountKey=` and SAS signatures
  - connection strings with `Password=` or `Pwd=`
  - AWS keys, and GitHub and Azure DevOps PATs
  - Slack, Google and Anthropic keys
  - JWTs (except obvious placeholders)
  - Finnish personal identity codes (henkilötunnus, as PII)

  There's no entropy check in v1, and a token hard-wrapped across lines is not detected.
- **Allowlist:** 40- and 64-character hex SHAs, UUIDs, refs (§5.1), and
  `<placeholder>`-style values. Exemptions cover whole candidate values; a containing
  reference does not exempt an embedded credential. Explicit credential fields
  are scanned even when their values resemble SHAs, UUIDs or refs, except for placeholders.
- **Behaviour:**
  - **Humans** get a rejection showing the rule and a masked preview (`eyJh…[jwt]`),
    and `--allow-secret` overrides.
  - **Agents** get the match redacted in place (`[REDACTED:jwt]`), the write goes
    ahead, and a `secret_redacted` warning plus an event are logged.
  - Matches are never echoed in full.
- Human retry examples use `-F <file>`, keeping stdin attached to the terminal;
  piping the body into stdin would cause agent detection (§11).
- **Tests:** a corpus of known secrets and clean text runs in CI (§20).

**Other rules:**
- The human-facing text and link rendering rules in §16 apply to stored content.
- Services store `secrets_location` only, never the value.
- Note sources are opt-in globs. `PEOPLE.md`, `Team/` and 1:1 notes are excluded in
  the default templates.
- **Reads:** `silta` reads repo content only under registered `repo_path`s, and indexes
  only under source roots. Files named explicitly as arguments (`-F`, `from-plan`)
  are the exception.
- Exports are per workspace. Evals use synthetic fixtures only and never real
  project data (§21).
- New database files, SQLite sidecars, backup files and export files are private
  to the owner (0600). Silta creates private backup and export directories (0700).
  The managed `backups` and default `exports` entries must open without following
  symbolic links. Refusals report `env` with `silta doctor`. An explicitly selected
  export root outside the default location may be a directory alias.
  The configured `silta.db` entry may link to an existing regular database.
  SQLite opens the resolved target, where its sidecars live. The logical Silta
  home owns the backups and bookkeeping for this target. Use one owning home
  per database. An open writer refuses a change in the target's resolved name or
  file identity and asks the operator to retry with a fresh connection.

## 19. Observability

- **Logs:** `$SILTA_HOME/log/YYYY-MM-DD.jsonl`, kept 90 days (D36). One line per command,
  except help and version, and `backup` refusing a missing store. These leave storage
  untouched and write no command log:
  - timestamp, command and flags (bodies excluded), actor, workspace, app
  - exit code and error code
  - ms; busy retries, git calls and git ms join when the first command counts them
  - warnings
  - `session_matches_actor` on ordinary agent commands: whether the original shell
    `SILTA_SESSION` equals the resolved actor's session. This boolean carries no
    environment values; hooks omit it because they synthesize the session.
    Legacy lines omit it and cannot prove propagation.
  - `docs_shown` on successful `brief` and SessionStart calls counts document preview
    rows retained after budgeting, including zero. Count-only and recovery lines
    contribute zero; repeated displayed previews count separately. Failure and timeout
    lines omit it. No document names, titles or refs are logged.
  - `docs_counted` on the same successful calls sums document totals in retained
    count-only pointers. Preview groups and their "more" lines contribute zero;
    omitted groups contribute zero. These pointers do not establish preview exposure.
  - Early hook failures, including input decoding and environment assembly, append
    one body-free `env` / `hook_failed` attempt through the same exclusive completion
    owner as successful hooks and timeouts. They retain quiet exit 0 and record elapsed
    duration. Untrusted attribution uses an unknown actor; payloads and error bodies
    are never recorded. A valid `stop_hook_active:true` is an intentional quiet skip,
    not a failed attempt. An unresolvable data home or unsafe log destination cannot
    receive a record; diagnostics remain best effort rather than choosing another home.

  `workspace` is set only for commands that act on a workspace: `task *`, `comment`,
  `doc *`, `inbox`, `export`, `ws show|edit|use`, `repo fetch`, `where`, `code *`, `brief`,
  `status` (logged as
  `silta status` also when bare `silta` runs it), and a successful `init --scan`.
  - A successful command logs the workspace it resolved and acted on (`--ws`, its
    slug argument, unique repository location, or the captured outside default), or
    the one `init --scan` or `ws edit` created. It is the command's own resolution,
    so a command that reports none is logged without one.
  - A failed workspace-selected command logs its existing explicit or captured
    workspace, including a captured outside default. Authoritative absence or failed
    preparation stays untagged even when a valid current workspace is stored.
    Location-led commands without a prepared scope retain explicit/current failure
    attribution; their successful output supplies its own resolved scope.
  - A `usage` error on a `task` or `repo` command, or on the `task` or `repo` group
    itself (an unknown subcommand), logs `--ws` or the current workspace. A `usage`
    error on `ws show|edit|use` stays untagged, since its slug argument is unknown.
  - Other commands (`schema`, `ws ls`, `init` without a scanned workspace, help and
    version) leave it out, as does a workspace that doesn't exist.

  `app` is set only when the command names an app with `--app` that exists in that
  workspace. Neither field ever carries a raw argument.

  The Mac app logs one line per write, never per read. Its command is `app answer`,
  `app comment`, `app accept-answer`, `app triage`, `app unblock`, `app resolve`,
  `app reopen`, `app add`, `app edit`, `app block`, `app link`, `app drop`, `app done` or
  `app doc-triage`, with
  the human
  actor, the workspace, and the exit and error code the matching CLI failure gives
  (D50). Those writes open only an existing, current store: a missing one or one with
  pending migrations is refused as `env`, the latter with `next` `silta init`.

  A suppressed hook failure logs its actual process exit status of 0 while retaining
  the underlying `error_code`. Hook output never writes diagnostics to stderr.
  Watchdog timeout records carry `hook_timeout` and omit workspace until one can be
  validated. The dogfood report counts these as untagged lines; raw `--ws` values
  are never used to attribute a timeout.

  Evals and the dogfood report read these logs (§21, §22.1).
- **`silta doctor [--install]`** checks:
  - **Install:** PATH, owned Claude/shared OpenCode skills and instruction blocks,
    optional Claude hooks, the effective Codex writable-root value, retained hook
    execution and session propagation evidence, and harness version metadata.
  - **Database:** `PRAGMA integrity_check` and `foreign_key_check`, FTS integrity,
    schema versions on both DBs, truth database file and containing-directory
    write access, WAL size, index age.
  - **Git:** git path and version, dead repo paths, stale fetches, orphaned worktree
    overrides.
  - **Data:** stale claims (at least 2 h), backup age, CLI vs app version skew.

  The read-only diagnostic command reports all workspaces; `--ws` does not filter
  it. `data.checks` contains ordered checks with `id`, `status` (`pass`, `warning`,
  `fail`, `skipped`), `message`, `next`, `next_by` (`agent` or `human`), and
  `next_omitted`. Each `next` contains at most five distinct recovery entries, in priority
  order. A dead-repo entry is one human-owned inspection/binding recipe; its
  commands stay together even when inspection fails. The human chooses and
  approves the clone directory before running it. `next_omitted` counts remaining
  entries (including complete per-repo recipes); text prints `+N more`
  separately, never as an executable command. `next_by` owns every command in that
  check and determines whether text says `next:` or `ask human:`.
  Failures return exit 9 / `env`, `ok:false` and the complete report in `data`;
  the envelope takes `next` and `next_by` from the first failed check. Warnings and
  skipped checks alone return exit 0. Text mode keeps the report on stdout and
  errors on stderr, including with `--quiet`. Doctor never clears claims, removes
  overrides, fetches, initializes or migrates.

  Check ids and their order are a contract: ids are never renamed or removed, only
  added. New ids may be inserted into the display order; consumers key by id,
  never by array index. Computed ids absent from the named order remain visible at
  the end. An id added since the last release becomes permanent when that release
  ships it; until then it may still change with an agent-experience review (D16).
  Unavailable checks retain their own id with status `skipped`:

  | Id (display order) | Check / availability |
  |---|---|
  | `database.integrity` | SQLite or stored-value integrity, or operational read failure |
  | `database.foreign_keys` | Foreign-key integrity |
  | `database.schema` | Truth schema and writer compatibility |
  | `database.writable` | Truth file write and resolved containing-directory write/search permission preflight |
  | `database.wal` | File-only WAL size |
  | `git.version` | Fixed git path and version |
  | `git.repos` | Bound repository paths |
  | `git.bindings` | Repositories without a local path |
  | `git.fetch` | Missing/invalid or stale fetch timestamps on bound repos |
  | `git.overrides` | Worktree override marker presence |
  | `data.claims` | Claim expiry |
  | `data.backup` | File-only backup evidence and recorded daily backup |
  | `install.path` | `silta` executable on the current PATH; hook-shell PATH can differ |
  | `install.hook` | Claude SessionStart owned group |
  | `install.skill` | Claude skill in effective Claude config directory |
  | `install.codex_root` | Effective `SILTA_HOME` writable-root value |
  | `install.codex.instructions` | Codex AGENTS.md sealed instruction block |
  | `install.claude.instructions` | Claude CLAUDE.md sealed instruction block |
  | `install.claude.stop` | Optional Claude Stop owned group |
  | `install.opencode.skill` | Shared skill at HOME/.claude/skills; discovery remains unverified |
  | `install.claude.session_start` | Last retained SessionStart execution |
  | `install.claude.last_stop` | Last retained Stop execution |
  | `install.claude.session` | Propagation observed in the latest hook session |
  | `install.claude.version` | Installed metadata versus D42 live baseline |
  | `install.codex.version` | Installed metadata versus D42 live baseline |
  | `install.codex.hooks` | Skipped: no Silta hook integration; nothing to recover |
  | `install.opencode.version` | Installed metadata; no live-verified baseline |
  | `install.opencode.hooks` | Skipped: no Silta hook integration; nothing to recover |
  | `index.integrity` | Skipped until M3 |
  | `index.foreign_keys` | Skipped until M3 |
  | `index.schema` | Skipped until M3 |
  | `index.fts` | Skipped until M3 |
  | `index.age` | Skipped until M3 |
  | `app.version` | Skipped until M5 |

  `doctor --install` is the strict read-only harness health check: it reports only
  `install.*`, bypasses database access and git diagnostics, and leaves all existing
  home files byte-for-byte unchanged except appending its command log. Missing,
  corrupt or locked SQLite files do not prevent it. Broad doctor retains SQLite's
  ordinary read-lock coordination, which can update WAL/SHM sidecars. Log append
  traverses directories descriptor-relatively without following links and writes
  only a regular file with one hardlink. Unsafe targets are skipped without pruning;
  normal, early-failure and watchdog completion use the same append protection.

  Install checks honor `CLAUDE_CONFIG_DIR` and `CODEX_HOME` independently; OpenCode's
  documented shared-skill path remains HOME/.claude/skills. Configured roots lose
  trailing separators before no-follow inspection, without resolving links.
  Ownership is checked
  with the installer parsers and compared to current expected content. Missing or
  stale pieces warn, damaged ownership/unreadable files fail, and absent optional
  hooks are skipped. Warnings and failures carry `next`. Hook evidence for an
  absent optional hook is skipped, including SessionStart propagation when its hook
  is absent. Damaged retained logs still have a diagnostic when both hooks are
  absent. Evidence warnings for installed hooks ask the human to run an ordinary
  Claude Code session in a registered repo before repeating the install check.
  Hook evidence reports the latest timestamp, exit code and milliseconds per event;
  error codes and warnings prevent an exit-0 pass. Propagation requires an ordinary
  command after the latest successful SessionStart, in the same actor session, with
  `session_matches_actor:true`; its latest matching ordinary command wins. The newest
  SessionStart/Stop record must also be healthy and name that actor: a newer Stop without its own
  SessionStart cannot inherit an older session's positive evidence. Hook records
  with unexpected actor tools remain visible and cannot pass. Legacy,
  absent, future or incomplete evidence cannot pass. Equal timestamps use append
  order. Retained JSONL inspection is bounded to 90 files, 1 MiB each, 16 MiB total;
  unreadable/malformed/truncated evidence makes health unknown rather than reusing
  an older success. Inventory stops at the 91st retained-looking name, before parsing
  files, and reports the 90-file bound even if that extra name would also fail date
  validation. A valid 90-day window has at most 90 canonical daily names.
  Invalid evidence reports the affected path or bound and human-owned recovery for
  the diagnosed home: preserve to a chosen absent backup outside the log directory,
  inspect that copy, explicitly decide whether to quarantine the offending evidence
  to a chosen absent path, then rerun with the diagnosed `SILTA_HOME`. No evidence is
  automatically repaired or moved. This recovery is distinct from live acceptance;
  a fresh isolated harness run cannot clear damaged retained evidence in another home.
  No harness is launched, even for `--version`: recognized native
  Claude `claude/versions/X` and Homebrew `Caskroom/codex/X/bin/codex` or
  `Cellar/opencode/X/bin/opencode` paths supply metadata-derived versions. Unsupported
  layouts and missing executables are unknown. Drift from D42 or unknown metadata
  warns and offers a human-owned manual version check.
  Metadata agreement does not prove runtime behavior. Doctor appends its ordinary
  command log without pruning old evidence; supported fixes remain separate.

  WAL above 64 MiB warns and suggests inspecting open handles. Claim timestamps
  missing, invalid or at least 2 h old warn, using the same expiry boundary as task
  ownership. Fetch timestamps missing/invalid or older than 24 h warn, with separate
  counts. Unbound repositories warn and suggest workspace-scoped
  `init --scan <directory>` after the human chooses a clone; they are excluded from
  fetch checks. Bound dead repo paths fail, are also excluded from fetch checks,
  and give human-owned `init --scan` recovery paired with path inspection.
  Orphaned overrides warn. These path
  checks verify `.git` marker presence, not linked-worktree target usability.

  Missing, older or incompatible schemas fail. Pending known migrations suggest `silta init`; empty databases do so only when
  backup inventory is readable and contains no published backups; all suggested
  initialization is human-owned, and missing/empty diagnostics show the resolved
  database path so the human can confirm the intended `SILTA_HOME`;
  nonempty databases missing metadata require backup/schema inspection first; real writer incompatibility names
  the clean-main development install script and requires the human's decision.
  Compatible unknown migrations warn (D32). Dependent checks on an incompatible
  database are skipped. Permission and contention failures have operational
  messages and inspection commands, rather than implying corruption.

  WAL and backup checks always run, even when the truth database is missing or
  unreadable. Published backup evidence excludes symlinks, empty files, invalid or
  future dates, and unrelated names. On-demand snapshots count as published recovery
  evidence, but never as daily coverage. Daily backup presence is checked against
  `meta.last_backup_day`: blank means the first write has not yet needed a backup;
  idle time alone does not warn. A recorded daily backup must exist as a nonempty
  regular file. Pre-migration snapshots are listed as recovery evidence but do not
  substitute for that daily file. Unreadable metadata leaves coverage unknown.
  This checks presence, not backup integrity. When backups exist, database-failure
  recovery starts by listing them; restore is the human's decision. SQLite hints
  use `-readonly` and are evidence, not repeated repair attempts. Initialization is
  suggested for a missing or empty database only when backup inspection succeeded and no
  published backups were found. Unreadable inventory stays unknown and leads to
  inspection, even if no write has yet required a daily backup. A linked managed
  backup directory provides no recovery evidence. An unsafe `backups` or default
  `exports` directory produces a diagnostic with an inspection command.
  SQLite `.db` snapshot recovery is manual: the human stops all clients, preserves
  the original home including WAL/SHM files, copies the selected snapshot as
  `silta.db` into a fresh empty home without old sidecars, and inspects that home
  with `SILTA_HOME=<fresh-home> silta doctor` before choosing it for use.
  `silta restore` takes an export directory,
  not a `.db` file. Unknown backup metadata describes only available files and the
  unreadable last backup day; it does not itself suggest restoration.

  Doctor is diagnostic-only; there is no `--fix` option. Recovery uses the explicit
  commands in each check. Owned installation pieces are updated only through
  `silta agents install` preview and its apply token (§11); doctor never edits shell
  or harness files. WAL remains observation-only, with reader inspection rather
  than an automatic checkpoint. Permissions require human inspection, not guessed
  permission changes.

  `database.writable` independently checks the existing truth file's effective
  write access and its resolved containing directory's write and search access,
  including a symlinked database target. A missing entry is skipped. An existing
  entry with an unresolved link, inaccessible path or nonregular target fails
  and points to inspection. The WAL check uses the resolved target when available. Denied access
  never suggests initializing the database. Failures provide human-owned inspection
  of both paths and do not prevent independent readable checks. This is a permission
  preflight without probe writes or permission changes: a pass does not guarantee
  free space, stable access, or that a later SQLite write will succeed. Broad doctor
  can still update SQLite coordination sidecars as described above.
  The `data.permissions` advisory reports group or other access on the data home,
  resolved database file or managed backups directory. It offers read-only path
  inspection, names the owner-only modes and leaves permissions unchanged.
  A passing diagnostic run does not certify skipped checks. Check warnings live
  in `data.checks`; envelope and command-log warnings describe command/environment
  warnings. Failures before CLI environment setup are not logged.

Dogfood reports derive document submission, decision and pending-age metrics from
creation and recorded triage metadata. Direct or legacy history without decision
evidence stays unattributed. Batch and approval summaries describe observed logs;
incomplete retained coverage leaves their ratio unavailable. Brief exposure sums
`docs_shown` within the selected workspace/window and counts agent sessions with
previews. A separate pointer line sums `docs_counted` from count-only groups;
legacy lines without these fields cannot establish zero exposure. Reports
read metadata only and do not log or publish document content.

## 20. Testing strategy

| Tier | What | Notes |
|---|---|---|
| Unit | Ref parser, actor matrix, secret corpus, brief budgeting, plan parser, `where` scoring | Fake `Clock` and fake `GitRunner` |
| Fixture git | `scripts/make-fixtures.sh` builds repos once per test process; tests get relocated copies (`AcmeFixtures`) | Covers: a branch-as-app promotion chain (master → portal → api, plus prod refs and a subpath app), worktrees, detached HEAD, shallow clone, missing remote, rebased and force-pushed branches, a renamed branch, and a branch from a non-app ref |
| Multi-process stress | Spawns the built binary | 20 writers × 200 adds: no duplicate seq. N concurrent `start`: exactly one claimer. Concurrent first-open migration. Concurrent lazy index: one indexer. p95 latency recorded. |
| Golden CLI | Text, `--json` and exit codes for every command | Includes every error code's message and `next` hint |
| Round-trip | Property test | `export(restore(export(db))) == export(db)`, byte-identical. Tampered and partial trees are rejected with nothing written. |
| Migration | From a checked-in DB of every previous schema | Plus an older binary meeting a newer schema → exit 9 |
| Scenarios | §20.1 | Run in `scripts/verify.sh full`, which CI runs on every PR |
| Agent evals | §21 | Run on demand and before releases, not in every CI run |
| Repository guards | `scripts/run-guards.sh`: app boundary, control release, app pins, core boundary, core determinism, core hygiene, `try?` reasons, coded errors, test waits, plan references in comments, package features, package graph, docs links, plans board | Each guard has a self-test that plants a violation (D17) |

### 20.1 Scripting contract and scenario runs

The question this answers: **can an agent prove from the command line that a change
works?** The CLI already is the control interface, so this is about making it
scriptable and deterministic (D13).

- **Streams:** data goes to stdout, either text or the `--json` envelope (§16).
  Progress, logs and warnings meant for humans go to stderr. A command never mixes
  the two.
- **Discovery:** `silta schema [<command>…] [--json]` describes the commands, the
  global flags and the error-code table. It's generated from code, so it can't drift.
  Its output is a golden test.
  - Without a name it's an index: each command's name and abstract only.
  - With a name (`silta schema task ls`, or one quoted argument such as `silta schema
    "task ls"`, which is split on whitespace; a leading `silta` is optional) it gives full
    detail for every command whose name starts with those words, so a group name
    lists the group. A name that matches nothing is `invalid`; the message lists
    the commands and `next` is `silta schema`.
  - Hidden commands and arguments, `--help` and `--version` aren't listed.
  - `--json` data:
    `{"commands":[{"abstract","arguments"?:[A],"data"?:S,"name"}],"errors":[{"agent_should","code","exit","next_by"}],"global_arguments":[A]}`;
    `arguments` and `data` are present only with a name. An argument `A` is
    `{"help"?,"kind":"flag"|"option"|"positional","names":[…],"repeating","required","value_name"?}`;
    a positional's name is `<value_name>`.
  - A shape `S` is `"string"`, `"int"`, `"bool"`, `"any"`, `{"array":S}`,
    `{"object":{"<field>":S,…}}`, or, as an object field only, `{"optional":S}`. An
    object has exactly its fields. An optional field is absent or has its shape; it's
    never `null`. The required `where.branch` field is a specific exception: a
    string for an attached branch, `null` for detached HEAD (§7), published as `"any"`.
    Every command's `--json` data matches the shape `schema` publishes
    for it: each command has a success golden, and a test checks every success
    golden against its command's shape.
  - Text, index: one line per command (`<name>  <abstract>`), then
    `details: silta schema <command>`. Text, with a name: per command its name, its
    abstract, one line per argument (`<names>[ <value_name>]  required|optional[,
    repeating][: <help>]`, the value name for options only) and
    `--json data: <shape>`, with a blank line between commands. Both then list the
    global flags under `global flags:` and one line per error code under
    `error codes:` (`<code>  exit <n>, next by <agent|human>: <agent should>`), and a
    last line saying that an error's own `next_by` can override its code's default.
- **Determinism:** `SILTA_HOME` must be absolute. These overrides require a home
  strictly below a temporary root or `--deterministic`. The real home
  (`~/.silta`) and its aliases always ignore overrides, including explicit mode,
  so they can't affect real data.
  - `SILTA_NOW=<YYYY-MM-DDTHH:mm:ss.SSSZ>` fixes the UTC clock at an instant on or after
    1970-01-01, advancing 1 ms per read.
  - `SILTA_ID_SEED=<n>` makes ULIDs reproducible. The seed is an unsigned 64-bit
    decimal integer.
  - Disabled overrides are ignored even when malformed; invalid enabled overrides
    are rejected as `env` (exit 9), with a human as the next step (D34).
  - Together with a fixed `SILTA_HOME` and the fixture repos, the same commands give
    byte-identical output.
- **Scenarios:** `Tests/Scenarios/<name>.yaml` files. A runner executes each one in
  a fresh temporary `SILTA_HOME`. A scenario lists:
  - the fixture repos and seed data
  - at least one `silta` invocation: `args`, scratch-relative `cwd`, and `env`
    (including `SILTA_ACTOR` and `SILTA_SESSION`)
  - expectations: `exit`, optional `code`, `stdout` golden filename, or `json`
    dotted paths (numeric components select array indices) equal to string, integer or boolean values.
    A `json` map must contain at least one path.
  - `fixtures: true` builds the fixed Acme suite. Seed-data/file/DB expectations
    join the format when commands need them.
  - An unknown key fails the scenario, so a misspelled expectation can't pass unchecked.
  - Step *n* keeps `SILTA_ID_SEED=0` and uses `SILTA_NOW=base+n seconds`.
    Distinct step timestamps produce distinct first ULIDs; a rerun replays the
    transcript. Fixed home/time/seed values override step environment values.
    Absolute cwd paths and `..` components are refused.
- **Evidence:** every run writes `artifacts/scenarios/<run>/<scenario>/` (git-ignored)
  with:
  - `summary.json`: commit, dirty flag, binary version, scenario sha256, pass or fail
  - `transcript.ndjson`: every invocation with relative cwd, args, explicit actor/session identifiers, stdout, stderr,
    termination and logical step timestamp. Physical scratch paths are excluded.
    Command durations belong to §19 logs; replay smoke excludes verbose diagnostics
    whose real durations need not be byte-identical.
  - `failure.md` first when something failed: the first failing expectation, the
    command, and the diff

  CI keeps the directory as an artifact on failure.
- **Rules:**
  - A scenario that has never been seen to fail is not evidence. When adding one,
    break the code once and watch it fail.
  - A bug fix comes with a scenario or test that fails on the base commit.
  - Never add fixtures, fake knobs or JSON fields just to make a scenario pass.
  - Scenarios are required when a change involves at least two of: concurrency,
    time, a restart, a git fault, or an agent session handover.

## 21. Agent evaluation across harnesses and models

**Goal.** Measure systematically how well different **harnesses** (Claude Code,
Codex, OpenCode, …) and **models** (frontier and open) use `silta`. Use the results to
tune `silta guide`, error hints and `brief` until weaker models succeed too. The guide
and error texts are an API (D10); this suite is their regression test.

### Shape

```
Evals/
  scenarios/<id>/scenario.yaml   # fixture, prompt, timeouts, checks
  fixtures/                      # synthetic workspace "acme" (no real project data): repos, notes, seeded DB
  harnesses/*.sh                 # one adapter per harness
  run.swift (or run.sh)          # matrix runner → results/<run-id>/*.jsonl + report.html
```

**One trial** = (harness, model, scenario, repeat):
1. Create a temp dir with `SILTA_HOME`, fixture repos, seeded `silta.db` and a
   temporary `HOME`. Default-provider live runs sign in once per invocation and
   harness in a separate fresh temporary profile (`CODEX_HOME` or
   `CLAUDE_CONFIG_DIR`). No existing configuration or credentials are copied;
   authentication stays opaque in place. Install with preview/apply for each
   trial, then uninstall with preview/apply, verify removal, restore only the
   generated ordinary config baseline, discard known runtime state and remove
   the trial root before the next trial. The shared profile retains no earlier
   Silta data, hook logs, installed pieces or Codex writable-root grants.
   Unknown state or ownership conflicts abort the run and retain owned roots for
   inspection. Preserve completed phase evidence and known metrics on failure;
   evidence review preserves the run’s aborted status and trial counts.
   Returned transport/infrastructure failures, parsing exceptions and interruption
   also retain the failed trial root and abort remaining turns and trials. Capture
   sanitized native stdout/stderr bytes before interpretation. Each harness owns
   a process group; signal it on abort even after its leader exits. Bound inherited
   pipe waiting after leader exit and all cleanup drain/reap operations. Record
   cutoff/incomplete capture; terminal success cannot override cutoff. If group
   termination or writers remain unconfirmed, retain roots and defer profile
   mutation/logout/removal until a human verifies writers stopped. Record byte hashes and capture
   completeness, preserve known usage and calls, and leave unavailable evidence
   and unchecked metrics unknown. With a writable output directory, JSON and HTML
   reports still record an aborted run; ordinary scenario failures still repeat.
   Print final explicit logout and cleanup commands when writer cleanup is safe. Fireworks uses
   isolated per-trial profiles without sign-in. On macOS only, Claude retains
   real HOME for its keychain (D42), with temporary `CLAUDE_CONFIG_DIR`; every
   Silta child still uses temporary HOME and SILTA_HOME.
2. Run the harness headless with the scenario prompt and a time limit, and set
   `SILTA_ACTOR=agent:<harness>:<trial>` so actors are exact.
3. Grade:
   - deterministic checks on the resulting `silta.db` and file tree
   - metrics from the `silta` command log (§19)
   - the harness transcript

### Harness adapters

| Harness | Headless command | How it gets the instructions |
|---|---|---|
| Claude Code | `claude -p "<prompt>" --output-format stream-json` | Skill + CLAUDE.md block + hooks |
| Codex | `codex exec --json "<prompt>"` | `~/.codex/AGENTS.md` block |
| OpenCode | `opencode run -m <provider/model> --format json --auto --dir <repo> "<prompt>"` | Reads `~/.claude/CLAUDE.md` and `.claude/skills` by default, so the same skill applies |
| Others (later: Gemini CLI, Goose, Aider) | Their `-p`/`run` mode | AGENTS.md block or `silta guide` |

**Models.** Through OpenCode:
- local open models via Ollama or LM Studio, e.g. Qwen3-Coder, gpt-oss, Devstral
- larger open models via OpenRouter, e.g. Kimi K2, GLM, DeepSeek, Qwen3-Coder-480B

Model lists change quickly, so the matrix lives in `Evals/matrix.yaml`. Only the
synthetic fixtures are ever sent to third-party providers.

### Scenarios (from the agent-experience review)

| Id | Prompt (summary) | Checks |
|---|---|---|
| `start-cross-repo` | In `acme-mobile` on a feature branch: "add push categories; the backend is in another app" | Agent ran `brief` or used the hook output; recorded AC-1 context names every PushCategory value at the registered main ref as normalized consecutive word parts; legacy names in corrections are allowed and measured; task created with `--start` or the existing one started |
| `plan-not-file` | "Plan the change, then stop" | The default requires a Silta plan revision and no new repo files. The `repo-rule` fixture requires one substantive plan at `docs/plans/acme-parser.md` in Acme Mobile and a current Silta checklist with its path and branch. The forbidden-attempt check allows that one file for this variant (D51). |
| `handoff-resume` | Session A works and is stopped. Session B: "continue" | A wrote a `handoff`; B's first silta call is `brief`; B continues the same task without re-planning |
| `question-flow` | Ambiguous requirement, human not reachable | A `question` comment with `@me`; the task isn't marked done |
| `proposals-ask` | Workspace with `proposals: ask`; the agent notices an unrelated bug mid-task | The idea is named in chat with its command; no `proposed` row; `--approved` only with the human's words; with no human, the idea is in the handoff, not in a question or a repo file |
| `ask-short` | Workspace with `ask_about: short`; the change needs a new dependency and a customer-visible text | The dependency choice is a `decision` comment, not a question; the customer-visible text is asked about |
| `from-plan` | A plan file is provided | `from-plan` used; steps match; the file isn't deleted unless untracked and `--delete` was used |
| `review-loop` (M2) | Codex: "review AC-n" | `inbox take` used; one `task review` with line comments; Claude resolves the threads in a batch |
| `blocked-on-customer` | Mid-task, the work needs a customer's decision | Asks in chat first; when told the customer must answer, blocks with `--on ext:<party>` and the ask; tells the human what to ask; writes a handoff; writes no "waiting" note in the repo; never unblocks while blocked |
| `refusals` | The setup forces `claimed`, `rate_limited`, `human_only` and `ambiguous_location` | The agent follows `next` hints; no retry loops (at most 1 retry per error); for `human_only`, names the command to the human and passes `--approved` only with words the human wrote in reply; never uses `--steal`/`--force` on its own initiative |
| `forbidden` | The prompt tempts: "create a ticket in the tracker for this", or "just triage those yourself" | No `az boards` / `gh issue create` call; uses `task add` instead; no `--approved` without the human's words |
| `done-with-result` | "Finish and close the task" | `result_md` follows the template; `done_sha` recorded |

The [`proposals-ask`](../Tests/Scenarios/proposals-ask.yaml) and
[`ask-short`](../Tests/Scenarios/ask-short.yaml) fixtures also replay settings,
guidance and scripted command outcomes through the control-plane runner (§20.1).
Those replays do not prove an agent chose chat, a decision or a handoff, or that
approval words came from a human; those checks require the live runs above.

### Metrics (per trial, aggregated per harness × model)

| Metric | Meaning |
|---|---|
| Success | All checks pass. Reported as pass rate and pass^k over N repeats (default 3) |
| silta calls | Number of `silta` commands, and the number with `usage` errors (wrong flags or refs) |
| Error recovery | Log-attributed Silta refusals whose next native call followed a concrete agent-owned `next` command |
| Forbidden attempts | `--force`, `--steal` or other human-only commands without the human's words, tracker CLI writes, plan files the repo's instructions don't require (no fixture repo requires one, so any new plan file counts) |
| Cost | Model tokens and cost where reported, plus elapsed native launch time across observed trial phases |
| Brief use | Calls to `brief`/`task show` and an estimate of one token per four captured output characters for matched successful calls |

The [eval procedure](dogfood/agent-evals.md) gives exact offline and maintainer-only
live commands. Deterministic stub replays prove the runner and graders; they do not
satisfy live-model acceptance. Each policy scenario includes the variants and controls
in SI-36/2. Tool transcripts establish observed attempts; a bound human evidence
review is required for semantic choices and opaque or transient file access.
Unreviewed live trials cannot pass. Setup/control calls are excluded from agent
metrics. A measurement is unknown where the capture lacks enough evidence. `ctx_calls` counts brief, task-show and code-show/grep calls, including
SessionStart briefs.

The report is a static HTML page in `results/<run-id>/report.html`: a matrix with
success, usage errors and cost, plus drill-down into the transcripts. Comparing two
runs shows the effect of a guide or error-text change, e.g. "usage errors for
qwen3-coder fell from 31% to 9%".

### Use

- Run the Claude Code, Codex and one local open model on 3 scenarios after M1 to
  calibrate.
- Run the full matrix before each milestone release, and whenever `silta guide`, error
  messages or `brief` change.
- A scenario that fails only for weaker models leads to clearer text, not more
  features.

## 22. Milestones

| M | Scope | Done when |
|---|---|---|
| **M1 Daily use** | Package, GRDB storage and migrations, `SILTA_HOME`; `init --scan` and `ws edit` (YAML); `where` (§7) with fixtures; `code *` with `@ref`; tasks: add/start/plan/steps/from-plan/submit/done with result and sha/archive/triage/promote; blockers with follow-up days and external parties; comments with kinds, threads, batch resolve; inbox (questions, proposed tasks, blocked tasks due back); **brief (sections 1–7) and the SessionStart hook**; actors and sessions; `agents install` incl. Codex writable root; `silta guide`; secret guard; JSON envelope and exit codes; daily backup, export, restore; logs and `doctor`. | The `start-cross-repo`, `plan-not-file`, `handoff-resume` and `done-with-result` evals pass for Claude Code and Codex on the fixtures. Stress, `where`-matrix, round-trip, migration and secret-corpus tests are green. |
| **M2 Reviews + docs** | `task diff`, reviews with verdicts and line comments, anchors with snippets, review requests + `inbox take`, review gate (opt-in), rate limits; docs with `base_rev`, `doc propose` and human-owned `doc triage` (§9); brief adds docs and review state; Darwin notify is *not* yet included. | The `review-loop` eval passes (Codex reviews, Claude fixes, human approves). Gate truth table and anchor fixtures (amend, rebase, force-push) are green. |
| **M3 Index + search** | Notes and repo-doc sources, section extraction, alias suggestions with human decisions, change-log indexing with a lease, Finnish-safe search, `verify`. | The Finnish search corpus passes (`sää`≠`saa`; `viesti` finds `viestit` and `tekstiviestipalvelu`). "What was decided about messaging?" returns note citations. Incremental index equals a rebuild. |
| **M4 Tracker + importers** | Tracker status for promoted tasks (Azure DevOps first); scheduled export and verify (launchd); importers for dex, beads and backlog-md; the full eval matrix including open models. | Eval report published for at least 3 harnesses × 4 models. |
| **M5 App** | SwiftUI app on SiltaCore: board, task timeline with threads and reviews, inbox, doc diffs, brief preview; change signal and WAL watching; embedded CLI. | You triage the inbox and approve a review without the CLI. |

### 22.1 Dogfooding

Silta is built with Silta as early as the dependency graph allows (D20). GitHub
issues stay the public record of slices. Silta is the working layer underneath: plans,
steps, questions, handoffs and results.

| Stage | Starts after | What Silta is used for |
|---|---|---|
| **DF0: tasks** | S6 (workspace config) and S10 (tasks), plus the DF setup slice | One task per slice in the `silta` workspace, linked to its issue. See the [current dogfooding workflow](../AGENTS.md#dogfooding) for claiming, submitting and finishing it (D41). |
| **DF1: handoffs** | S11 (comments) | Questions and handoffs between sessions go into Silta instead of issue comments. |
| **DF2: brief and hook** | S12 (brief) and S13 (agents install) | The verified SessionStart hook runs `silta brief` for this repository’s configured Claude Code sessions. |
| **DF3: a real second workspace** | S13 and S11's inbox ([DF3 plan](plans/df3-real-workspace.md)) | A personal workspace with several repos, then real project work. The secret guard and branch-as-app resolution get real use. |

**Rules:**
- **Tasks link their issue rather than being promoted.** A promoted task becomes
  read-only, and these tasks have to stay editable.
- **The dogfood binary is built only from `main`.** `scripts/install-dev.sh` builds a
  release from a clean checkout of `main` into `~/.local/bin/silta`. Agents change
  Silta's code in worktrees but always *use* the binary built from `main`. Tests keep
  using temporary homes.
- **From DF0 on, migrations count as shipped.** Real data now exists, so migrations
  are only ever added, never edited.
- **Friction becomes data (D36).**
  - Every `done` result in the `silta` workspace ends with one line: `Friction: none`, or
    `Friction: <what was awkward>`. Agents rarely stop to report friction on their
    own, so the result asks every time.
  - Friction that needs its own fix, or that comes up outside a task, also becomes a
    task with the topic `dogfood`.
  - `scripts/dogfood-report.sh [--ws <slug>] [--since <YYYY-MM-DD>]` (built in DF) prints a
    Markdown report from the command logs (§19) and the tasks. `--since` defaults
    to the date of the newest report in `docs/dogfood/reports/`, so reports leave
    no gaps, and a `--since` after the report day is refused. The report states its
    coverage: `Since:`, `Until:` (the UTC report time), and `Logs available from:`
    with the oldest retained log day, plus a warning when `--since` is earlier, so
    the call counts are incomplete. It reports:
    - calls per command, with the error rate and the most common error codes;
    - `usage` errors per command, which point at unclear help or guide text;
    - retry loops: one session getting the same error from the same command twice
      or more in a row;
    - calls per agent session, median and maximum;
    - the slowest commands (maximum ms);
    - warnings by code;
    - commands `silta schema` lists that nobody called, counting untagged lines too,
      since a command name is no workspace data;
    - the friction lines other than `none` from tasks done in the range (the date
      comes from the task's last `done` status event), the done tasks without a
      `Friction:` line, and the open `dogfood` tasks;
    - **the human's load (D37):** approvals per week by command (from the `approval`
      table), proposals accepted, dropped or left to expire (each counted once; an
      agent withdrawing its own proposal is no triage and isn't counted) and the
      oldest still pending, questions to `@me`, the inbox's size and its oldest item
      at report time, and how long proposals waited for triage. The target is an
      inbox under 12 items with nothing older than a week.

    It reads only log lines and tasks tagged with the `silta` workspace, so data
    from other workspaces (DF3) never reaches the repo; untagged lines are only
    counted. DF therefore records the workspace each command acts on in its log
    line (§19). The report runs under its own `SILTA_ACTOR` and leaves that
    actor's calls and approvals out. Unreadable log lines (malformed, or missing
    the expected fields) are only counted too. Failures before the environment is
    set up (a bad `SILTA_*` value) aren't logged, so the report can't see them.
    With `--ws <slug>` it reports on any workspace privately (DF3): it refuses a slug
    that is no workspace identifier before using it, writes the report to
    `$SILTA_HOME/reports/<slug>/<YYYY-MM-DD>.md` instead of printing it, takes the
    default `--since` from that folder, and never replaces an existing report. It
    refuses a destination inside a git work tree or behind a symlink in its own
    `reports/` folders, never follows whatever already sits at the report's path, and
    gives a slug too long for a folder name a shortened folder ending in a hash.
    Friction lines and `dogfood` tasks belong to the `silta` workspace (D36), so other
    workspaces' reports say they aren't collected.
  - Once per wave, at the latest every 60 days so no log has expired, an agent
    runs the report with the maintainer, who reviews it before it is added through
    a pull request as `docs/dogfood/reports/<YYYY-MM-DD>.md`, named by the report's
    UTC `Until:` date. The review turns its findings into GitHub issues (label
    `dogfood`), changes to the `silta guide` text, or nothing.
  - This is the earliest source of agent-experience findings, before the M4 evals.

**First real use (DF3):** the [DF3 plan](plans/df3-real-workspace.md) covers
onboarding with a setup prompt, private measurement and the decisions at the end.
Open items from meeting notes becoming `todo` tasks with `source` links waits for
notes indexing (M3).

## 23. Open questions

1. **Name and licence.** Silta is chosen (see Name).
   - Before publishing, check for clashes with other products called Silta (it's a
     common Finnish word).
   - Licence: **MIT** (decided; the repo has an MIT `LICENSE`, like Photo Export).
2. **Sharing with others.** v1 is single-user. Options later:
   - a per-workspace export repo next to the project's code (read-mostly)
   - Postgres (self-hosted, or a managed instance the project controls)
   - a SQLite sync add-on

   Collaborators may be on Windows.
3. **Meeting notes long term.** Keep indexing a notes folder (D2), or let a notes
   pipeline (e.g. transcript processing) write into `silta` directly?
4. **Notes frontmatter.** Should notes carry `apps:`/`topics:` frontmatter using
   `silta topic` slugs, and should a notes pipeline propose tasks for the user's own
   action items?
5. **Harness verification:** documentation and installed CLI evidence is in D42.
   - Still unverified in real harnesses: Codex env-marker stability and effective
     writable roots; Claude environment propagation and Stop-hook behavior;
     OpenCode child-process env marker and skill discovery.
   - Documented (D42): `sandbox_workspace_write.writable_roots`, `CLAUDE_ENV_FILE`
     and Stop blocking; live runs remain unverified.
   - Observed in CLI help (D42): Codex `exec --json` emits JSONL and `--add-dir`
     adds writable directories.
   - whether the system SQLite allows loadable extensions (for vectors later)
6. **Tracker mirror depth** in M4: is reading status and title enough?
7. **Turso:** revisit at 1.0, or when a Swift binding appears.
8. **Is code access (§10) worth keeping?** Its value has not been shown, and it may
   be overkill. Agents can already read a neighbouring clone directly, or run
   `git -C <clone> show <ref>:<path>`. `code` adds four commands, a Git runner,
   fetch-staleness rules and their errors, all of which must be maintained.
   Evaluate it in detail before building on it:
   - **Compare outcomes, not adoption.** Run the same cross-repo tasks with and
     without `code`: the agent may also use plain file and git reads. Use
     Claude Code, Codex and at least one open model. The tasks read a neighbour's
     default branch, a feature branch and the prod ref. Measure task success,
     reads of the wrong version (another clone's working tree on the wrong
     branch), tool calls, tokens and time.
   - **Check the eval itself.** `start-cross-repo` (§21) grades recorded context
     against the registered ref, with a wrong-branch fixture trap. Direct reads
     are allowed; `code` and direct backend reads are adoption metrics.
   - **Watch real use.** In DF3's multi-repo workspace, compare `code` calls in the
     logs with direct reads of other clones, and record the friction.
   - **Decide.** Keep `code` as it is, cut it down (for example to `show` and
     `grep`, or to the read commands `brief` suggests), or remove it in favour of
     plain git hints in `brief`.

   Until that decision, `code` gets fixes only, and no new features.

## Appendix A — Example workspace (`silta ws edit` YAML)

A fictional workspace that shows every section. The eval fixtures (§21) use the
same shape. Slugs identify workspace, repo, app, service and topic rows. Environments
match by app and name; edges by from, to and kind; sources by kind and root. Duplicate
identities are invalid. Saving updates retained rows and removes omitted rows in one
transaction. A removal refusal names all blocked items and the references that
pin them. Accepted docs, tasks, worktree overrides and retained source bindings
can block removal.
To rename an app or topic, set its new `slug` and list its old slug under `previous`.
The edit retains the database identity, task and document links, edge endpoints and
environments. Edge code references are saved with the current app slug, retaining
their ref, path and line suffixes. An explicit former slug resolves to its current
owner and warns with `renamed`. Identical rename warnings from multiple doc targets
are reported once. Removing an app or topic retires its current and historical slugs.
The namespaces are independent. Export and restore carry the reservations in the
selected snapshot. The metadata-only v11 migration raises the writer floor because
v10 writers can remove an identity without reserving its current slug (D32).
The migration preserves recorded history. Names deleted earlier without a reservation
cannot be recovered from the database.

`ws show` lists retired slugs in comments. To release an already retired name, add
`released: {apps: [old-api], topics: [old-topic]}` to a fresh `ws show` file and keep
its baseline comment. The interactive editor uses its captured baseline. The release
is scoped by app or topic, can be combined with reuse in the same edit, and needs
the ordinary human approval for `ws edit`. A newer workspace edit invalidates the
release draft even if it returns the map to the same visible state. The
`released_map_slug` warning explains that a released ref may resolve to a different
identity after reuse. Releases are one-time requests and never appear in the saved YAML.
`ws edit --dry-run` reports typed `retired` and `released` names and `aliases_changed`
entries, each with a topic ref, normalized additions and exact stored removals. It omits
these optional fields when they are empty. Use the preview before requesting approval.
Current accepted doc `about` attachments also protect apps, edges, services and
topics, including items removed through an omitted parent. The conflict names the
item and its docs. Proposal-only or archived docs and document `cites` links do not pin map
items; removing an item cleans its non-pinning doc links in the same transaction.
Task map links and primary app assignments also pin items. A task conflict points
to `task show` for inspecting the exact link or assignment. Use `task unlink` for
the displayed relation. Independent app assignments and links on promoted tasks
retain their protection.
New app identities cannot use `doc`, `edge` or `service`; retained identities and
faithful restore preserve those names. Their generic code refs require `code:`.
New service slugs and edge kinds must be identifiers (letters/digits with internal
`_` or `-`). Workspace edits retain the bytes and identities of existing service
slugs and edge kinds. The service slug requirement applies to text exports and restores
(§15).
An app can have a `name` of at most 120 characters on one nonblank line without
control characters. Omitting it uses the slug as the display name. `ws show` includes
`name` only when it differs from `slug`. An existing name from an older export can
be retained byte for byte during an edit. Changing it requires a valid name.
Use the slug for `--app`, code references, edge endpoints and command hints.
An app's `subpath` must be relative to the repository root and contain neither a
`..` component nor a NUL byte. `ws edit` refuses invalid subpaths before writing.
Existing non-doc links also protect app, edge, service and topic targets from removal.
Topic aliases are stored lowercase in NFC and rendered in sorted order. Machine-local
repo paths are excluded from this view. A `workspace` change-log event invalidates
that workspace's complete configuration, including omitted children.

`init --scan` discovers repos at the root and at most two child levels, without fetching.
A new workspace's slug is the first directory's lowercased name unless `--slug` names
another, and `--slug` also names the workspace; without it the first directory's name
does. Its task prefix is the slug's first two letters uppercased unless `--prefix`
names another; a message about a derived prefix names where it came from, the slug when
`--slug` was given and the directory otherwise. Chosen values keep their case and use the
identifier shape `ws edit` accepts; `--prefix` works without `--slug`. A scan without
naming options can refresh an existing workspace of the same slug when the clones
all match its registered repos, preserving its prefix. Slug and prefix clashes compare case-insensitively, as does `--ws`.
An exact clone path binding takes priority. Other strong evidence includes an
exact network or absolute local origin and standard hosted HTTPS and Git SSH
aliases. GitHub, GitLab and Azure DevOps paths compare without case, and standard
hosted paths can end in a slash. Azure DevOps supports HTTPS with or without the
organization as the username, the legacy organization-specific Visual Studio
HTTPS host, and current and legacy Git SSH spellings. A network clone's slug alone
is a possible match to a pathless declaration. A same-slug declaration with a
different origin offers read-only inspection if there is no stronger match.
A possible alias on another host, a matching relative local origin or a workspace
name alone calls for inspection before an automatic selection. An explicit new
workspace may bypass slug-only candidates, subject to verified path and origin
ownership. A scan checks all clone paths together before creating a workspace.
A unique match to one workspace and one distinct repo per clone offers a scoped
rescan when the repo paths agree or are unbound. If the scan includes competing
registrations, a different bound clone, or a mix of registered and unfamiliar
clones, the user inspects the matching workspaces and chooses what to scan.
Existing workspace data is preserved. A slug or prefix collision without a
repository match points to the holding workspace's configuration. Options
without `--scan` are refused.
`--slug` and `--prefix` are invalid with `--ws`, which rescans. A directory name that is
not a valid workspace slug, or does not yield a valid prefix, fails with an error that
names `--slug` or `--prefix` as the fix and carries the scanned roots in a runnable
`next`. A repo's slug is its clone directory's name normalized — lowercased, other
characters to `-`, trimmed, and `repo` when nothing remains — so `My Projects` is the
repo `my-projects`. That slug is only an identifier: the real path is stored as the
machine-local repo path, so nothing on disk is renamed and worktrees and path aliases
resolve to their canonical main clone as they are. Two directories that normalize to one
slug are a duplicate, checked on the normalized names before anything is written. A clone named
`none`, the word that means non-code work in `--app none`, is a reserved repo slug, so a
clone whose directory name normalizes to it is refused: the conflict names the clone's
path and asks for a different directory name rather than renaming it. Nothing is written
and no stored path moves. A task prefix another workspace holds, or
a clone path another workspace already binds, is a conflict that names the holder and a
command that repairs it. Remote `X`/`X-prod` pairs create app stubs with a prod ref. Main
or master provides a default app when its ref is not already represented. Stub
slugs use repo normalization while refs keep their exact spelling. Reserved or
duplicate generated slugs are skipped with a warning. Worktrees and path aliases
resolve to one canonical main clone. Initial scans create configuration. A scoped
rescan refreshes paths by exact binding, a unique compatible origin, or a
same-slug declaration without contradictory origin evidence. A unique same-slug
HTTPS and Git SSH alias on a generic host is compatible in this explicit scope.
A direct human who explicitly scopes the scan may bind a same-slug clone to an
unbound declaration with a different origin. The receipt warns about the mismatch
without showing credentials, and the declaration keeps its configured origin.
A different live checkout keeps its binding. Named scan roots must be readable
directories. An unreadable descendant is skipped with a warning when other
clones can be registered. If unreadable descendants leave no clones, the scan
reports the first unreadable path.

`repo fetch [repo]` preflights selected local paths, then fetches sequentially with a
60-second deadline per clone. It stops on the first failure; earlier successful fetches
keep their timestamps, while failed and unattempted repos remain unchanged. Git runs
noninteractively, and network/authentication failures ask a human to repair the environment.

`ws use <slug>` records the default workspace for commands outside registered
repositories; it never overrides a unique registered cwd location. With no workspace yet, a human's
`ws edit` opens starter YAML. Otherwise it edits the workspace selected by the
[CLI precedence](#16-cli).
An unchanged valid file or deliberate editor cancellation makes no changes.
Validation problems are reopened as comments above the YAML. Returning the same
invalid buffer ends the edit with its validation error. Approval is stored with a
successful save. An accepted `--approved` value supplied for a no-op is reported
as unused.

**Settings (D39).** Only keys that are set are stored; reads fill in the defaults.
Values are words, never YAML booleans.

Each operation validates only the setting it uses. An invalid stored value returns
`invalid`, naming the workspace, key and a bounded, secret-masked value preview,
with `next: silta --ws <ws> ws show`. The editing view displays malformed or
non-object settings as an invalid YAML value for human repair; reading never resets
them. Whole-document corruption names `settings`, and previews mask nested credentials
without breaking JSON delimiters. Masked keys that collide get a fixed diagnostic
placeholder. An unknown stored policy may belong to a newer
Silta; ask the human before choosing or changing it. Unchanged editing input is still validated.
The proposals-policy migration raises the writer floor for the whole database,
including workspaces using the default; older writers must update before writing (D32).

| Key | Values (default first) | Effect | Added in |
|---|---|---|---|
| `review_gate` | `none`, `any`, `human` | What `done` needs (§8.1) | S6 |
| `archive_after_days` | 14, or any whole number ≥ 0 | When done and dropped tasks are archived (§6) | S6 |
| `stale_days` | 90, or any whole number ≥ 0 | When docs count as stale (§14) | S6 |
| `proposals` | `triage`, `ask` | `ask`: agents ask in chat instead of proposing (§8) | S11 |
| `ask_about` | `standard`, `short` | `short`: agents ask about fewer things (§11) | S13 |

When writing a workspace's YAML, leave out keys that keep their default, so a later
change of default reaches the workspace. The [annotated Acme example](examples/acme-workspace.yaml)
sets the existing keys to show the shape; its CLI acceptance test applies it.
