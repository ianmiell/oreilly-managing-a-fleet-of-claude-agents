#!/usr/bin/env bash
#
# three-worktrees.sh: a practice repo for the "three worktrees, one merge" exercise.
#
# Builds a small demo project (logtool) in its own git repo, with a local
# "origin". You start the three agents and merge their work yourself; the
# steps are in README.md. 'check' then tells you whether you've finished.
#
# Usage:
#   ./three-worktrees.sh setup   [--dir DIR]
#   ./three-worktrees.sh check   [--dir DIR]
#   ./three-worktrees.sh cleanup [--dir DIR] [--yes]
#
#   setup     build the demo repo in DIR (default: ./worktrees-demo)
#   check     is all three agents' work on main, with nothing left over?
#   cleanup   stop and remove this exercise's agents, then delete DIR
#
# Requires: git, python3, make, jq, and Claude Code (signed in).

set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
TEMPLATE="$SCRIPT_DIR/../clear-the-board/demo-project"
MARKER=".three-worktrees"

DIR="worktrees-demo"
YES=0

die() { echo "error: $*" >&2; exit 1; }
need() { command -v "$1" >/dev/null 2>&1 || die "$1 is not installed (needed for $2)"; }
usage() { sed -n '9,18p' "$0" | sed -E 's/^# ?//'; }

exercise_sessions() {
    # This exercise's sessions: anything started under the demo repo.
    claude agents --json --all --cwd "$REPO"
}

# --- commands ----------------------------------------------------------------

cmd_setup() {
    need git "the demo repo"
    need python3 "the demo project's tests"
    need make "the makefile task"
    need claude "the agents"
    need jq "the check and cleanup commands"
    [[ -d $TEMPLATE ]] || die "can't find $TEMPLATE; run this script from a clone of the course repo"
    [[ -e $DIR ]] && die "$DIR already exists. Run '$0 cleanup --dir $DIR' first, or choose another --dir."

    echo "Building the demo repo in $DIR"
    mkdir -p "$DIR"
    touch "$DIR/$MARKER"
    git init -q --bare -b main "$DIR/origin.git"
    cp -R "$TEMPLATE" "$REPO"
    find "$REPO" -name __pycache__ -prune -exec rm -rf {} +

    # Project settings, committed so that every worktree gets them: agents may
    # edit files, commit and run the tests. Anything else stops and asks you.
    mkdir -p "$REPO/.claude"
    cat >"$REPO/.claude/settings.json" <<'EOF'
{
  "permissions": {
    "defaultMode": "acceptEdits",
    "allow": [
      "Bash(git status *)",
      "Bash(git diff *)",
      "Bash(git log *)",
      "Bash(git add *)",
      "Bash(git commit *)",
      "Bash(python3 -m unittest *)",
      "Bash(python3 -m logtool *)"
    ]
  }
}
EOF
    (
        cd "$REPO"
        git init -q -b main
        # The agents commit, so the repo needs an identity if you have no global one.
        if ! git config user.email >/dev/null; then
            git config user.name "Fleet exercise"
            git config user.email "fleet-exercise@example.invalid"
        fi
        git add -A
        git commit -q -m "logtool 0.1"
        git remote add origin "$DIR/origin.git"
        git push -q -u origin main
    )
    cat <<EOF

Ready. Background agents only start in a folder you've trusted, so first open Claude Code there
once, accept the trust prompt, and type /exit:

    cd $REPO
    claude

Then carry on from "Start three agents" in README.md.
EOF
}

FAILED=0

# report "what should be true" COMMAND...: run the command, print ok or NOT YET.
report() {
    local what=$1
    shift
    if "$@" >/dev/null 2>&1; then
        echo "  ok       $what"
    else
        echo "  NOT YET  $what"
        FAILED=1
    fi
}

on_main() { [[ $(git -C "$REPO" branch --show-current) == main ]]; }
nothing_uncommitted() { local out; out=$(git -C "$REPO" status --porcelain) && [[ -z $out ]]; }
tests_pass() { (cd "$REPO" && python3 -m unittest -q); }
parser_tests_added() {
    # The demo project starts with one test, for parse_line only.
    grep -rq parse_duration "$REPO/tests" && grep -rq parse_level "$REPO/tests"
}
json_works() { (cd "$REPO" && python3 -m logtool stats --json sample.log | jq -e '.ERROR == 4'); }
make_test_works() { make -C "$REPO" test; }
one_worktree() { [[ $(git -C "$REPO" worktree list --porcelain | grep -c '^worktree ') == 1 ]]; }
no_agent_branches() { local out; out=$(git -C "$REPO" branch --list 'worktree-*') && [[ -z $out ]]; }
no_agents() { [[ $(exercise_sessions | jq length) == 0 ]]; }

cmd_check() {
    need jq "reading the agent list"
    need claude "reading the agent list"
    [[ -d $REPO ]] || die "no demo repo at $REPO; run '$0 setup' first"

    echo "Three branches merged, nothing lost:"
    report "your checkout is on main" on_main
    report "nothing uncommitted in your checkout" nothing_uncommitted
    report "tests: parse_level and parse_duration are tested" parser_tests_added
    report "json: 'stats --json' prints the counts as JSON" json_works
    report "makefile: 'make test' works" make_test_works
    report "all the tests pass" tests_pass
    echo "Nothing left over:"
    report "'git worktree list' shows only your checkout" one_worktree
    report "no worktree-* branches" no_agent_branches
    report "no agents from this exercise on the board" no_agents
    echo
    if ((FAILED)); then
        echo "Not finished yet."
        exit 1
    fi
    echo "All done."
}

cmd_cleanup() {
    need jq "reading the agent list"
    need claude "removing the agents"
    [[ -d $DIR ]] || die "nothing to clean up at $DIR"
    [[ -f $DIR/$MARKER ]] || die "$DIR wasn't made by this script, so it won't be deleted"

    local ids=() id sessions
    if [[ -d $REPO ]]; then
        sessions=$(exercise_sessions) || die "couldn't list the agents, so nothing was deleted"
        while IFS= read -r id; do
            [[ -n $id ]] && ids+=("$id")
        done < <(jq -r '.[].id // empty' <<<"$sessions")
    fi

    echo "This stops and removes ${#ids[@]} agent(s) and deletes $DIR, including any work in it."
    if ((!YES)); then
        local answer
        read -r -p "Continue? [y/N] " answer
        [[ $answer == [yY]* ]] || { echo "Nothing changed."; exit 0; }
    fi

    local failed=()
    for id in ${ids[@]+"${ids[@]}"}; do
        claude stop "$id" >/dev/null 2>&1 || true
    done
    # The exercise's work is thrown away, so delete the worktrees first; then
    # 'claude rm' has no unpushed commits left to protect. --force twice, because
    # Claude Code locks the worktree of a running agent.
    if [[ -d $REPO ]]; then
        git -C "$REPO" worktree list --porcelain | sed -n 's/^worktree //p' | tail -n +2 |
            while IFS= read -r tree; do git -C "$REPO" worktree remove --force --force "$tree" || true; done
    fi
    for id in ${ids[@]+"${ids[@]}"}; do
        claude rm "$id" >/dev/null 2>&1 || failed+=("$id")
    done
    rm -rf "$DIR"
    echo "Deleted $DIR."
    if ((${#failed[@]})); then
        echo "Couldn't remove these sessions; run 'claude rm <id>' on each to see why: ${failed[*]}" >&2
        exit 1
    fi
}

# --- arguments ---------------------------------------------------------------

[[ $# -gt 0 ]] || { usage; exit 1; }
COMMAND=$1
shift
while [[ $# -gt 0 ]]; do
    case $1 in
        --dir) DIR=${2:?--dir needs a value}; shift 2 ;;
        --yes | -y) YES=1; shift ;;
        -h | --help) usage; exit 0 ;;
        *) die "unknown option: $1 (try --help)" ;;
    esac
done

case $DIR in
    /*) ;;
    *) DIR="$PWD/$DIR" ;;
esac
DIR=${DIR%/}
REPO="$DIR/logtool"

case $COMMAND in
    setup) cmd_setup ;;
    check) cmd_check ;;
    cleanup) cmd_cleanup ;;
    -h | --help | help) usage ;;
    *) die "unknown command: $COMMAND (try --help)" ;;
esac
