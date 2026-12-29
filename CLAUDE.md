# claudes

`claudes` is a public Mac command-line tool that runs several Claude Desktop accounts side by
side. Each account gets a small launcher app with its own colored Dock icon and its own data
folder, all running the one installed Claude.app. `claudes update` downloads, checks and installs
new Claude versions, then reopens the accounts. It is written in bash, with a few Swift helpers.

The repo is public: keep personal details, account names and machine-specific paths out of it.

## Branches

Start from a fresh worktree cut from `origin/main`:

```bash
git fetch origin
git worktree add ../claudes-<topic> -b <topic> origin/main
```

Changes reach `main` through a pull request on GitHub. The repo has no CI, so run the tests
before opening one.

The `claudes` command and the background update helper run the files of the checkout they were
set up from, so editing that checkout changes what runs on the Mac. Work in a separate worktree.

## Run it

Run the worktree's copy as `./bin/claudes`. It needs macOS and Claude Desktop; building a launcher
also needs the Xcode Command Line Tools (`xcode-select --install`).

Commands that change nothing:

```bash
./bin/claudes --help
./bin/claudes watch status
./bin/claudes update --dry-run
```

`update --dry-run` quits, opens and writes nothing. It may ask Anthropic's update service for the
newest version, and it takes a CPU sample (20 seconds) of open accounts.

`list` and `doctor` are not quite read-only: both create the instances file (`CLAUDES_CONFIG`) if
it is missing, and `doctor` also checks for a new release and saves the answer in the state folder.

There is no dry run for `add`, `remove`, `rainbow`, `watch on|off` or `install.sh`.

## Test it

```bash
brew install bats-core      # once
bats tests/                 # everything
bats tests/procs.bats       # one file
```

The tests run on macOS (they use `plutil`, `PlistBuddy` and BSD `stat` and `date`). Run one test
run at a time.

## Safety

A coding session on this Mac may itself be running inside one of the Claude copies this tool
quits. Treat these as commands that change the real Mac, and run them only when asked to:

| Command | What it does to the real Mac |
|---|---|
| `add` | Quits the copy using that profile, replaces `Claude <LETTER>.app` in `/Applications`, rewrites that letter's row in the instances file (`CLAUDES_CONFIG`), restarts the Dock, opens the new app. |
| `rainbow` | Does the same for R, O, Y, G, B, I and V. An existing launcher with one of those letters is replaced and points at `Claude-Acct-<LETTER>`, whatever profile it used before. |
| `remove` | Quits that copy, deletes its launcher and its row in the instances file. With `--purge`, also deletes its data folder (login and history), and refuses, deleting nothing, while any process still uses that folder, or unless the letter has exactly one row with a safe profile name that no other row uses. A delete that does not finish leaves `<profile>~purging` and the row; the same command finishes it. |
| `update` | Quits every open account, replaces `/Applications/Claude.app`, reopens the accounts. With nothing new to install it can still open accounts that an earlier update closed. |
| `watch on`, `watch off` | Adds or removes a launchd helper that runs `update` every 5 minutes, using this checkout's `bin/claudes`. |
| `install.sh`, `egg` | Point a command on `PATH` at this checkout. |

`update` refuses to run inside Claude (`inside_claude_copy`). `add`, `remove` and `rainbow` have no
such check, so they can end the session that runs them.

Tests must never touch real Claude processes, `/Applications`, launchd or the real Library folders:

- Point every path at a temp folder with its `CLAUDES_*` variable (list in `tests/README.md`; the
  instances file is `CLAUDES_CONFIG`).
- Put stub `ps`, `kill`, `launchctl`, `curl` and so on first on `PATH`, or replace the wrapper
  functions (`claudes_open`, `claudes_sleep`, `claudes_now`, `claudes_notify`).
- `lib/instance.sh`, and `list` and `remove` in `bin/claudes`, use `$HOME/Library` directly, and
  `instance.sh` also calls `open`, `killall Dock` and `lsregister` (by its full path, so a stub on
  `PATH` does not catch it). A test that reaches them needs a temp `HOME` and stand-ins for those calls.

## Writing code here

- Scripts run under macOS's `/bin/bash` with `set -euo pipefail`. `lib/*.sh` files are sourced,
  never executed.
- Signal processes through `_procs_signal`, and open apps in the update flow through
  `claudes_open`, so that tests can stand in for them.
- `tests/seam.bats` lists the functions the libs expect from each other. Keep it in step.

## Map

| File | What it does | Tests (`tests/`) |
|---|---|---|
| `bin/claudes` | Entry point: loads the libs, `add`, `list`, `remove`, `rainbow`, `doctor`, `egg`, dispatch | `seam.bats`, `remove.bats`, end-to-end dry runs in `update.bats` |
| `lib/common.sh` | Paths, timing defaults, color and name checks, dependency check | `helpers.bats`, `seam.bats` |
| `lib/config.sh` | Reads and writes the list of instances | `remove.bats` |
| `lib/instance.sh` | Builds and removes a launcher app | removing only, in `remove.bats` |
| `lib/procs.sh` | Finds and stops one account's processes | `procs.bats` |
| `lib/update_detect.sh` | Facts for the update flow: versions, Claude's installer state, which accounts are idle | `update_detect.bats` |
| `lib/release.sh` | Finds, downloads and verifies the newest Claude | `release.bats` |
| `lib/install.sh` | Installs the verified app, backs up, rolls back | `install.bats` |
| `lib/update.sh` | The `update` flow: wait, quit, install, reopen; lock and recovery; `doctor` report | `update.bats` |
| `lib/watch.sh` | `watch on`, `off`, `status` | `watch.bats` |
| `lib/recolor.swift` | Tints the Claude icon | none |
| `lib/seticon.swift` | Sets the Finder icon of a launcher | none |
| `lib/windows.swift` | Lists apps that have a full-screen window | none (stubbed in `update_detect.bats`) |

`install.sh` at the root links `bin/claudes` onto `PATH`.

## Read before changing

| Topic | Where |
|---|---|
| What users are told, commands, colors | `README.md` § Usage |
| The update flow, idle rules, timing variables | `README.md` § Updating |
| Files the tool keeps between runs | `README.md` § Where it keeps its notes |
| How launchers work | `README.md` § How it works |
| Writing tests | `tests/README.md` |
| Turning off Claude's own updater | `docs/block-claude-updates.mobileconfig` |
