#!/usr/bin/env bats
# prune-worktrees.bats — scripts/prune-worktrees.sh against a real base clone
# and worktrees, with a stubbed herdr whose `pane list` reports the cwds in
# $PANE_CWDS (one per line). Worktrees are aged by back-dating their .git file.

# common_setup (helpers.bash) assigns repo_root, t and stub_bin
# shellcheck disable=SC2154
load helpers

# add_wt <name> [old] — a detached worktree of the base clone at
# worktree/R/<name>; with `old`, created long before the age guard.
add_wt() {
  local wt="${lab}/worktree/R/$1"
  git -C "${base}" worktree add -q --detach "${wt}" main
  [[ "${2:-}" == old ]] && touch -t 202001010000 "${wt}/.git"
  printf '%s\n' "${wt}"
}

setup() {
  common_setup
  lab="${t}/lab"
  make_lab "${lab}"
  export WORKTREE_LAB_DIR="${lab}"
  base="${lab}/repos/R"
  git init -q -b main "${base}"
  git -C "${base}" -c user.email=t@t -c user.name=t commit -qm init --allow-empty

  export PANE_CWDS="${t}/orchestrator"
  cat > "${stub_bin}/herdr" <<'EOF'
#!/usr/bin/env bash
[[ "$1 $2" == "pane list" ]] || exit 1
[[ "${HERDR_STUB_PANES_FAIL:-0}" == 1 ]] && exit 1
if [[ "${HERDR_STUB_NO_PANES:-0}" == 1 ]]; then
  echo '{"result":{"panes":[]}}'
  exit 0
fi
jq -Rn '{result: {panes: [inputs | select(length > 0) | {pane_id: "p", cwd: ., foreground_cwd: .}]}}' <<< "${PANE_CWDS}"
EOF
  chmod +x "${stub_bin}/herdr"
  prune="${repo_root}/scripts/prune-worktrees.sh"
}

teardown() {
  common_teardown
}

@test "removes worker-less task worktrees, keeps used, new and non-task ones" {
  stale="$(add_wt task/stale old)"
  dirty="$(add_wt task/dirty old)"
  echo change > "${dirty}/uncommitted.txt"
  used="$(add_wt task/used old)"
  nested="$(add_wt task/nested old)"
  mkdir -p "${nested}/src/deep"
  fresh="$(add_wt task/fresh)"
  named="$(add_wt feat/topic old)"
  git -C "${base}" branch kept-branch main
  leftover="${lab}/worktree/R/task/leftover"
  mkdir -p "${leftover}/target"
  touch -t 202001010000 "${leftover}"
  PANE_CWDS="$(printf '%s\n' "${t}/orchestrator" "${used}" "${nested}/src/deep")"

  rc=0
  out="$("${prune}")" || rc=$?
  expect_rc "exit 0" "${rc}" 0
  expect_file "worker-less removed" "${stale}" absent
  expect_file "uncommitted changes do not keep it" "${dirty}" absent
  expect_file "leftover directory without .git removed" "${leftover}" absent
  expect_file "pane cwd keeps it" "${used}" exists
  expect_file "pane cwd inside keeps it" "${nested}" exists
  expect_file "younger than the age guard kept" "${fresh}" exists
  expect_file "non-task worktree never touched" "${named}" exists
  expect_grep "removal reported" "${out}" "Removed worktree: ${stale}"
  expect_grep "leftover reported" "${out}" "Removed worktree: ${leftover}"
  list="$(git -C "${base}" worktree list)"
  expect_not_grep "unregistered from the base clone" "${list}" "task/stale"
  expect_grep "used one still registered" "${list}" "task/used"
  expect_eq "branches kept" "$(git -C "${base}" branch --list kept-branch | tr -d ' *')" "kept-branch"
}

@test "--min-age 0 removes a worktree created just now" {
  fresh="$(add_wt task/fresh)"
  "${prune}" --min-age 0 > /dev/null
  expect_file "fresh removed with --min-age 0" "${fresh}" absent
}

@test "--dry-run lists and removes nothing" {
  stale="$(add_wt task/stale old)"
  out="$("${prune}" --dry-run)"
  expect_grep "listed" "${out}" "Would remove: ${stale}"
  expect_file "kept" "${stale}" exists
  expect_grep "still registered" "$(git -C "${base}" worktree list)" "task/stale"
}

@test "an unreadable or empty pane list removes nothing" {
  stale="$(add_wt task/stale old)"
  run env HERDR_STUB_PANES_FAIL=1 "${prune}"
  expect_rc "pane list fails -> exit 1" "${status}" nz
  expect_grep "explains" "${output}" "could not read herdr's panes; nothing removed"
  run env HERDR_STUB_NO_PANES=1 "${prune}"
  expect_rc "no panes -> exit 1" "${status}" nz
  expect_file "kept" "${stale}" exists
}

@test "a bad --min-age is refused" {
  run "${prune}" --min-age soon
  expect_rc "exit 1" "${status}" nz
  expect_grep "explains" "${output}" "--min-age must be a whole number"
}
