#!/usr/bin/env bats
# wait-workers.bats — scripts/wait-workers.sh with a stubbed herdr: which
# event ends the wait, and what must not end it.

# common_setup (helpers.bash) assigns repo_root, t and stub_bin
# shellcheck disable=SC2154
load helpers

setup() {
  common_setup
  inbox="${t}/inbox"
  mkdir -p "${inbox}"
  # state-<pane> holds the agent status (no file: herdr does not know the
  # pane), screen-<pane> what `agent read` shows
  cat > "${stub_bin}/herdr" <<EOF
#!/usr/bin/env bash
case "\$1 \$2" in
  "agent get")
    [[ -f "${t}/state-\$3" ]] || exit 1
    printf '{"result":{"agent":{"agent_status":"%s"}}}\n' "\$(cat "${t}/state-\$3")" ;;
  "agent read") cat "${t}/screen-\$3" 2>/dev/null || true ;;
  *) exit 1 ;;
esac
EOF
  chmod +x "${stub_bin}/herdr"
  wait_workers="${repo_root}/scripts/wait-workers.sh"
}

teardown() {
  common_teardown
}

@test "messages are printed in order and moved to read/" {
  echo "second" > "${inbox}/p2-2.md"
  echo "first" > "${inbox}/p1-1.md"
  out="$("${wait_workers}" --inbox "${inbox}" --timeout 0 --poll 0)"
  expect_eq "output" "${out}" $'EVENT message\n=== p1-1.md\nfirst\n\n=== p2-2.md\nsecond'
  expect_file "moved" "${inbox}/read/p1-1.md" exists
  expect_file "not left behind" "${inbox}/p1-1.md" absent
}

@test "a message that is still being written is not read" {
  echo "half" > "${inbox}/p1-1.tmp"
  out="$("${wait_workers}" --inbox "${inbox}" --timeout 0 --poll 0)"
  expect_eq "timeout" "${out}" "EVENT timeout"
  expect_file "kept" "${inbox}/p1-1.tmp" exists
}

@test "a message already in read/ does not end the next wait" {
  mkdir -p "${inbox}/read"
  echo "old" > "${inbox}/read/p1-1.md"
  out="$("${wait_workers}" --inbox "${inbox}" --timeout 0 --poll 0)"
  expect_eq "timeout" "${out}" "EVENT timeout"
}

@test "a missing inbox is created" {
  "${wait_workers}" --inbox "${t}/new/inbox" --timeout 0 --poll 0
  expect_file "created" "${t}/new/inbox" exists
}

@test "an idle, done or blocked worker ends the wait after --quiet" {
  echo idle > "${t}/state-w1:p1"
  out="$("${wait_workers}" --quiet 0 --timeout 5 --poll 0 w1:p1)"
  expect_eq "idle" "${out}" "EVENT stopped w1:p1"
  echo "done" > "${t}/state-w1:p1"
  out="$("${wait_workers}" --quiet 0 --timeout 5 --poll 0 w1:p1)"
  expect_eq "done" "${out}" "EVENT stopped w1:p1"
  echo blocked > "${t}/state-w1:p1"
  out="$("${wait_workers}" --quiet 0 --timeout 5 --poll 0 w1:p1)"
  expect_eq "blocked" "${out}" "EVENT blocked w1:p1"
}

@test "a worker idle for less than --quiet does not end the wait" {
  echo idle > "${t}/state-w1:p1"
  out="$("${wait_workers}" --quiet 60 --timeout 0 --poll 0 w1:p1)"
  expect_eq "timeout" "${out}" "EVENT timeout"
}

@test "a working worker, or one with background shells, is busy" {
  echo working > "${t}/state-w1:p1"
  echo "done" > "${t}/state-w1:p2"
  echo "Brewed for 9s · done 20:04 · 2 shells still running" > "${t}/screen-w1:p2"
  echo idle > "${t}/state-w1:p3"
  echo "auto mode on · 9 background tasks" > "${t}/screen-w1:p3"
  out="$("${wait_workers}" --quiet 0 --timeout 0 --poll 0 w1:p1 w1:p2 w1:p3)"
  expect_eq "timeout" "${out}" "EVENT timeout"
}

@test "the second pane is watched too" {
  echo working > "${t}/state-w1:p1"
  echo idle > "${t}/state-w1:p2"
  out="$("${wait_workers}" --quiet 0 --timeout 5 --poll 0 w1:p1 w1:p2)"
  expect_eq "second pane" "${out}" "EVENT stopped w1:p2"
}

@test "a closed pane ends the wait, one failed call does not" {
  out="$("${wait_workers}" --timeout 5 --poll 0 w9:p9)"
  expect_eq "gone" "${out}" "EVENT gone w9:p9"
  out="$("${wait_workers}" --timeout 0 --poll 0 w9:p9)"
  expect_eq "first failure" "${out}" "EVENT timeout"
}

@test "usage errors exit 1" {
  run "${wait_workers}"
  expect_rc "nothing to watch" "${status}" nz
  expect_grep "explains" "${output}" "give --inbox or a pane id"
  run "${wait_workers}" --timeout soon w1:p1
  expect_rc "not a number" "${status}" nz
  run "${wait_workers}" --inbox
  expect_rc "missing value" "${status}" nz
  run "${wait_workers}" --nope
  expect_rc "unknown option" "${status}" nz
}
