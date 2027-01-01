# Exercise: three worktrees, one merge

Start three Claude Code agents on the same repo at once, each in its own git worktree, then bring
their work back to `main` one branch at a time.

The goal: three branches merged, nothing lost, nothing left over. Allow 10 minutes, plus a couple
to set up.

## What you need

- Claude Code, signed in (tested with 2.1.358)
- git, make, Python 3 (standard library only) and [jq](https://jqlang.org/)

**Cost:** three short agents. Add `--model sonnet` to each `claude --bg` command to make it cheaper.

## Set up

From a clone of this repo:

```sh
cd exercises/three-worktrees
./three-worktrees.sh setup
```

This builds a small Python project, `logtool`, in `./worktrees-demo/logtool`, as a git repo with its
own local `origin`. Nothing you do there touches the course repo or GitHub.

Background agents only start in a folder you've trusted, so open Claude Code there once, accept the
trust prompt, and type `/exit`:

```sh
cd worktrees-demo/logtool
claude
```

Stay in `worktrees-demo/logtool` for the rest of the exercise.

Would you rather use a small repo of your own? See [Using your own repo](#using-your-own-repo).

## 1. Start three agents

The three tasks touch different files, so the branches shouldn't conflict:

| Agent      | Task                             | Files                                       |
|------------|----------------------------------|---------------------------------------------|
| `tests`    | Add tests for `parser.py`        | `tests/test_parser.py`                      |
| `json`     | Add a `--json` option to `stats` | `logtool/cli.py`, `tests/test_stats_json.py` |
| `makefile` | Add a `Makefile`                 | `Makefile`                                  |

Each prompt says which files are in scope and how the agent knows it's done:

```sh
claude --bg -w tests -n tests "Add unittest tests for parse_level, parse_duration and is_error in logtool/parser.py. Only change tests/test_parser.py. Done when 'python3 -m unittest' passes. Commit your work."

claude --bg -w json -n json "Add a --json option to the stats command that prints the counts as one JSON object, level to count. Only change logtool/cli.py, and put a test in a new file, tests/test_stats_json.py. Done when 'python3 -m unittest' passes. Commit your work."

claude --bg -w makefile -n makefile "Add a Makefile with two targets: test, which runs 'python3 -m unittest', and lint, which runs scripts/lint.sh. Only add the Makefile; leave any lint warnings alone. Done when 'make test' passes. Commit your work."
```

`--bg` runs the agent in the background, `-w` gives it a worktree (`.claude/worktrees/<name>`, on
branch `worktree-<name>`), and `-n` names it on the board.

## 2. Watch them

```sh
claude agents
```

The agents may edit files, commit and run the tests without asking (see `.claude/settings.json`).
Anything else stops and asks you, so expect one or two to show as `blocked`. Read what it wants to
run, then answer. From the terminal, `claude attach <name>` opens an agent, and ← takes you back to
the board.

Carry on when all three are `done`.

## 3. Review each one

See only what the branch changed (three dots), then run the tests in that agent's worktree, not in
your main checkout:

```sh
git diff main...worktree-tests
(cd .claude/worktrees/tests && python3 -m unittest)
```

Do the same for `json` and `makefile`. Check that each agent kept to its own files, and that it
committed everything: `git -C .claude/worktrees/<name> status --short` should print nothing.

## 4. Merge them one at a time

Merge the first:

```sh
git merge worktree-tests
```

`main` has moved, so rebase the second onto it, test the result, and merge:

```sh
git -C .claude/worktrees/json rebase main
(cd .claude/worktrees/json && python3 -m unittest)
git merge worktree-json
```

Then the third, in the same way:

```sh
git -C .claude/worktrees/makefile rebase main
(cd .claude/worktrees/makefile && make test)
git merge worktree-makefile
```

The rebase runs inside the worktree because a branch can be checked out in only one worktree at a
time. If it conflicts, run `git rebase --abort` there and give the job to that branch's agent:
`claude attach <name>`, then "rebase onto main and resolve the conflicts, keeping both features".

## 5. Clean up

Get the three ids from `claude agents --json --all --cwd .`, then remove each agent:

```sh
claude rm <id>
```

That removes the agent from the board, along with its worktree and its merged branch. If it refuses,
read why: there's work in that worktree that isn't on `main`.

Check that nothing's left:

```sh
git worktree list            # only your checkout
git branch                   # only main
```

## Have you finished?

From `exercises/three-worktrees` (`cd ../..` from the demo repo):

```sh
./three-worktrees.sh check
```

It checks that all three pieces of work are on `main`, the tests pass, and there are no worktrees,
branches or agents left over.

## If you have time: make them collide

Start two more agents whose tasks both change `main()` in `logtool/cli.py`:

```sh
claude --bg -w version -n version "Add __version__ = '0.2.0' to logtool/__init__.py and a --version option to logtool/cli.py. Done when 'python3 -m logtool --version' prints it. Commit your work."

claude --bg -w component -n component "Add a --component option to the errors command in logtool/cli.py that only prints entries from that component. Done when 'python3 -m logtool errors --component db sample.log' prints only db entries. Commit your work."
```

Merge one, then rebase the other. Did git sort it out, or did you get a conflict? Even when git
merges cleanly, run the tests again: two changes can merge without conflict and still not work
together.

These worktrees start from `origin/main`, not from your local `main`, so your merged work isn't in
them unless you run `git push` first (here, that goes to the local `origin`).

## Afterwards

From `exercises/three-worktrees`:

```sh
./three-worktrees.sh cleanup
```

stops and removes any of this exercise's agents that are left, and deletes `worktrees-demo/`.

## Using your own repo

Pick three tasks that touch different files, each with a clear "done". Then follow the steps above
with your own names and prompts. Before you start:

- Push or merge anything the agents need: new worktrees start from origin's default branch, so
  they won't have your unpushed commits.
- Add `.claude/worktrees/` to `.gitignore`.
- A worktree has only what git tracks: no `.env`, `node_modules/` or `.venv/`. Pick tasks that
  don't need them, or list the files to copy in `.worktreeinclude`.
- Expect more permission prompts, unless your settings already allow the commands your agents need.

`check` and `cleanup` only work on the demo repo.

## Questions to talk through

- Did anyone get a conflict? Which tasks caused it?
- Did an agent touch a file you didn't expect?
- Did you forget a branch or a worktree? How would you have noticed?
- Which took longer: the agents' work, or your reviewing and merging?
