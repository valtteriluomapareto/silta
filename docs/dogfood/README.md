# Building Silta with Silta

Setup was completed with the maintainer on 2026-11-04, which started DF0. Rerun
these steps only for a new machine or a fresh `~/.silta`. The maintainer normally
works through an agent during repository dogfooding.

Follow the [development installer requirements](../getting-started.md#1-requirements).
The scripts use system `jq`. Issue import also needs `gh` 2.48 or later for
`gh api --slurp`.

## Setup with an agent

1. Work in the maintainer's main checkout, in a directory named `silta`:
   `init --scan` names the workspace after the directory. It must be a clean `main`
   that matches `origin/main`. Run `scripts/install-dev.sh`; it refuses anything
   else, prints the built commit and installs `silta` into `~/.local/bin`. Put
   `~/.local/bin` on PATH for these scripts.
2. From the repository root, run `silta init --scan "$PWD"`, then `silta ws ls`. It
   must list `silta`. If it lists another slug, stop and tell the maintainer: that
   workspace can't be renamed or removed. Show [workspace.yaml](workspace.yaml) to
   the maintainer and name the exact next command:
   `silta ws edit silta -F docs/dogfood/workspace.yaml`. After their yes, run it with
   `--approved "<their exact words>"`. Then run `silta ws use silta`. Local repo
   paths stay in the database and are absent from this YAML.
3. Run `scripts/dogfood-import-issues.sh`. It enumerates every open issue whose
   title starts with a slice id (`S7: …`), creates app-bound proposals and links
   their URLs. `DF:` issues are not imported. It skips issues a task already links,
   including archived tasks and proposals from other sessions. A failed `silta`
   call prints its error and next step; if linking fails after creation, run the
   printed repair before rerunning.
4. The import ends with a `Next:` line naming every imported proposal still waiting
   for triage. Show them in one batch with `silta --ws silta task ls --proposed`,
   name that `task triage --accept` command to the maintainer, ask once, and run it
   with their exact words in `--approved`. Never invent approval words or accept
   tasks they didn't name.
5. Check the setup in a fresh agent session using only `~/.local/bin/silta`, without
   touching a real slice (`done` is terminal):
   - `silta ws ls` lists `silta`;
     `silta --ws silta task ls --proposed --promoted --archived --json` lists the
     imported slices with their links, and `silta --ws silta task show <ref>` shows a
     slice's `url:` link.
   - Run the work loop on a scratch task:
     `silta --ws silta task add --start "DF setup check" --app silta`, then
     `silta --ws silta task plan <ref> -m "- [ ] Check the loop"`,
     `silta --ws silta task plan <ref> --step 1 --done` and
     `silta --ws silta task drop <ref> -m "Setup check only."`.

   Don't start slice work on a new machine until this check passes.

The workspace YAML sets no `proposals` setting (spec §8, D39), so the default
applies. `ask_about` also defaults to `standard`. Add either only after the maintainer chooses it;
`ws edit` is human-only. The import does not apply those policies itself.

## Work a slice

Follow the current stage's rules in [AGENTS.md](../../AGENTS.md#dogfooding). Since
DF1, questions, handoffs and review findings are `silta comment` threads on the
task; GitHub keeps the PR, its `Review:` pointer comment and the slice issue.

### Picking up work and handing it off

- For a named task, use `silta --ws silta brief --task <ref>` and inspect
  `silta --ws silta task show <ref>` before acting. For discovery, use
  `silta --ws silta task ls --overview`. Keep the existing priority rule when
  asked to work the backlog. A known task needs no extra overview read.
- Check current ownership, blockers and decisions against the quoted handoff.
  Resume available work from its worktree. Leave another session's claim alone.
  Update the plan as work proceeds so the next unchecked step stays useful.
- Before stopping, run `silta session check`. Follow `silta guide handoff` for
  what to write. Check the receipt. An unclaimed note already saved its context.
  Repeating it adds noise. A real blocker or question needs its own command so
  the Board shows it. No separate Board report is needed.

At the next friction review, compare seven complete UTC days before and after
installation, excluding the rollout day. Use the same workspace and exclude
the report actor in both windows. Count distinct agent identities, `task ls`,
`brief`, `task show` and `handoff_unclaimed` warnings. Record missing log days.
Treat detail reads per active identity as a workload indicator. A worktree
identity can span sessions, and intentional inspections are useful.

The log omits `--overview`, `--task` and task identifiers. Verify specific choices
with isolated two-agent replays. Use explicit friction reports to distinguish
deliberate context notes, attempted releases and unknowns. Check for duplicate
work, stale decisions, claim conflicts and repeated notes. Keep private workspace
counts outside the repository. No new logging, hook or scheduled job is needed.

## Drive Codex from another agent

A coordinating agent can run Codex itself instead of asking the maintainer to paste
prompts:

1. Create Codex's worktree outside the repository, e.g.
   `git worktree add --detach ~/.codex/worktrees/<slice>/silta origin/main`. Tell Codex
   to create each branch with `git switch -c codex/<name> --no-track origin/main`:
   tracking a remote branch writes `.git/config`, which the sandbox refuses, and the
   switch then stops halfway. Codex pushes with `git push origin HEAD` and opens PRs
   with `--head`, so no upstream is needed.
2. Start Codex with `scripts/dogfood-codex.sh start <worktree> <log> <<'EOF'`, giving
   the slice prompt on stdin. Run it in the background: it returns when Codex's turn
   ends, then prints the thread id and Codex's last message.
3. That return is the signal, not polling. Check `silta --ws silta task show <ref>`:
   `review` means a PR is ready, and Codex's last message says what it did or needs.
   Review the PR, post each finding as a Silta thread on the task and a `Review:`
   pointer comment on the PR (see Reviews in AGENTS.md).
4. Send each review round to the same session, telling it to answer the open
   threads in `task show`, with
   `scripts/dogfood-codex.sh resume <worktree> <thread> <log> <<'EOF'`. It runs in the
   same worktree, so Silta sees the same actor and session.
5. After the merge, run `scripts/dogfood-finish.sh <ref> <pr>`, then
   `scripts/install-dev.sh`.

What the script fixes:
- **Identity.** It removes the caller's agent markers, session variables and tokens,
  and sets `SILTA_ACTOR=agent:codex`, so Silta records `agent:codex:<session>`.
- **Sandbox.** Codex runs with `approval_policy=never` in a workspace-write sandbox
  with network access. It may write its worktree, `SILTA_HOME` (default `~/.silta`),
  the repository's git objects, refs and logs, and its own worktree's git directory.
  It can't write git hooks or config, which would run outside the sandbox, so it
  pushes with `git push origin HEAD`, not `-u`. `scripts/verify.sh` turns off
  SwiftPM's and SwiftLint's own sandbox and cache when `CODEX_SANDBOX` is set.
- **Approvals.** Codex has no chat with the maintainer, and approval words relayed in a
  prompt never count (D38). So Codex never runs human-only commands in this mode: it
  stops and names them in its last message. The coordinating agent asks the maintainer
  in chat and runs them itself with `--approved "<their exact words>"`. A command that
  acts on Codex's own claim, such as `task start --steal`, runs from Codex's worktree
  with `SILTA_ACTOR=agent:codex`, so the claim stays Codex's.
- **Git setup.** After each run the script checks the worktree's `config.worktree` and
  git links. If Codex added any setting outside `codex.*`, or changed a link, it exits
  70: don't run git in that worktree, because git would read that setting outside the
  sandbox. Inspect it, then delete the worktree and run `git worktree prune`.
- **Interrupted git operations.** `packed-refs.lock` permission errors in Codex runs
  are expected noise: the repository's common git dir is outside the sandbox. If a run
  stops inside a cherry-pick, revert, merge, rebase or am, the script reports the
  leftover markers on stderr and the `--quit` commands that clear them outside the
  sandbox; run those before the next resume.
- **Split slices.** When a slice ships in parts, Codex starts and submits the part's
  subtask, and `dogfood-finish.sh` runs on that subtask. A subtask links no issue, so
  the slice issue stays open until its own task is done.

Driven runs use `gpt-6.1-sol` at `high` effort, set in the script, whatever the
maintainer's own Codex configuration says. With
`DOGFOOD_MODEL=fireworks:<model id>` and `FIREWORKS_API_KEY` set, the run uses that
Fireworks model through Codex's Responses API support instead, in the same sandbox;
Codex's shell commands never see the key. Verified with
`accounts/fireworks/models/deepseek-v4p1-flash-1017`.

## Review friction

Once per wave, and at least every 60 days, an agent runs
`scripts/dogfood-report.sh` with the maintainer. It prints Markdown from the `silta`
workspace and excludes its own actor's calls and approvals.

- **Range.** `--since YYYY-MM-DD` is inclusive in UTC. Without it, the newest
  date-named file in [reports](reports/README.md) supplies the date; without a
  prior report, all retained logs and task history are considered. `Until:` is the
  UTC report time. Logs are kept 90 days: `Logs available from:` names the oldest
  one, and a warning says when `--since` is earlier, so the call counts are
  incomplete. The first report always shows that warning, because it starts at
  1970-01-01. Task and approval history is complete. A `--since` after the report
  day is refused.
- **Log lines.** Lines tagged with another workspace are omitted. Untagged lines
  and unreadable lines (malformed, or missing the expected fields) are only counted;
  untagged lines also count toward "Unused commands", since a command name is no
  workspace data. The report runs as `agent:silta:dogfood-report`, whichever tool
  runs it.
  Failures before CLI environment setup are not logged and cannot appear here.
- **Repeated failures** means adjacent failures within the selected Silta stream for
  one agent actor/session.
- **Human load.** Approvals per ISO week and command. Task proposals are accepted,
  dropped, or left untriaged past 14 days, each counted once; an agent withdrawing
  its own proposal is not triage and isn't counted; the oldest pending
  proposal shows what still waits. The first report's numbers are mostly the setup
  triage. The report reads the current human inbox for the selected workspace.
  It counts all eligible questions addressed to `@me` and every eligible inbox
  group. Task and document proposals use the normal 14-day window. Archived
  documents are excluded. A document proposal group ages from its oldest eligible
  revision. The oldest age is unknown if an eligible inbox item lacks a timestamp.
  These inbox measurements describe the report time, regardless of `--since`.

The report also measures document proposal decisions and observed brief exposure.

**Private report (DF3).** `scripts/dogfood-report.sh --ws <slug>` reports on any
workspace, `silta` included, and keeps it on this machine:

- It refuses a slug that is no workspace identifier (letters, digits, `_` or `-`,
  starting and ending with a letter or digit) before reading anything.
- It writes `$SILTA_HOME/reports/<slug>/<Until date>.md` (file `0600`, any folder it
  creates `0700`) and prints only that path. A slug longer than 255 bytes, too long
  for a folder name, gets a folder named by its first 200 characters, a `.` and a
  hash.
- It refuses to write when that folder, followed through symlinks, is inside a git
  work tree (any parent holds a `.git` entry), even where the repository ignores the
  database: set `SILTA_HOME` outside every repository. It checks before reading and
  again on the resolved folder just before writing. `reports/` and
  `reports/<slug>/` must be real directories, not symlinks, and the report is
  published with `link(2)`, which refuses anything already at its path (a file, a
  directory or a symlink) instead of following it. Without `--since`, the newest report in that
  folder supplies the date. It never replaces a report: a second run on the same day
  is refused, so move the earlier one away first if you mean to regenerate it.
- Outside `silta`, the friction section says it isn't collected: the `Friction:` line
  and `dogfood` tasks are this workspace's rules (D36).
- Untagged log lines count in every workspace's report, as above; they hold only
  command names and counts.

Never copy a private report into a repository, an issue or a PR. What may leave the
machine is a summary written by hand from it
([DF3 plan](../plans/df3-real-workspace.md#data-and-privacy)).

**The `silta` report.** Without `--ws`, generate into a temporary file **outside**
the reports directory, so a newly created filename cannot change the default range.
Document metrics use proposal creation and recorded decision times separately.
Direct edits and legacy decisions without triage evidence remain unattributed.
Batch counts and approval ratios describe retained workspace logs, with missing
coverage shown as unavailable; they do not infer a durable batch/member identity.
Brief exposure counts observed agent sessions and retained preview occurrences;
older logs without `docs_shown` leave exposure unknown. No doc content is collected.

Review it with the maintainer, then add it as `docs/dogfood/reports/<Until date>.md`
through a PR. Decide whether findings need an issue, guide correction or no change.
Without `--ws` the script neither saves a report nor creates issues.
