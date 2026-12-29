#!/usr/bin/env bash
# Usage: wait-workers.sh [--inbox <dir>] [--timeout <s>] [--quiet <s>] [--poll <s>] [pane_id...]
#
# Blocks until something happens that the orchestrator has to look at, prints
# it and exits 0. Meant to run in the background, so that its exit wakes the
# orchestrator. The first line names the event:
#
#   EVENT message          one or more *.md files in the inbox; each is printed
#                          under `=== <file name>` and moved to <dir>/read/
#   EVENT gone <pane>      herdr no longer knows the agent in that pane
#   EVENT blocked <pane>   it has waited on a question or permission for --quiet
#   EVENT stopped <pane>   it has been idle or done for --quiet, with no
#                          background shell shown on its screen
#   EVENT timeout          nothing happened within --timeout
#
# Give --inbox, panes, or both. Defaults: --timeout 14400, --quiet 180,
# --poll 15. Writers create `<name>.tmp` in the inbox and rename it to
# `<name>.md`, so a half-written message is never read. A usage error exits 1.

readonly GONE_POLLS=3

usage_error() {
  echo "Error: $1 (see the header of scripts/wait-workers.sh)" >&2
  exit 1
}

need_number() { # <flag> <value>
  [[ "$2" =~ ^[0-9]+$ ]] || usage_error "$1 needs a number of seconds"
}

inbox_messages() { # <dir>
  find "$1" -maxdepth 1 -type f -name '*.md' | sort
}

print_messages() { # <dir>
  local file
  mkdir -p "$1/read"
  while IFS= read -r file; do
    printf '=== %s\n' "$(basename "${file}")"
    cat "${file}"
    echo
    mv "${file}" "$1/read/"
  done < <(inbox_messages "$1")
}

# pane_state <pane> — busy | blocked | stopped | gone. A worker whose turn has
# ended but whose status line still counts background shells is busy: they wake
# it when they finish.
pane_state() {
  local status screen
  status="$(herdr agent get "$1" 2>/dev/null | jq -r '.result.agent.agent_status // "gone"' 2>/dev/null)" || status=gone
  case "${status:-gone}" in
    gone) echo gone ;;
    blocked) echo blocked ;;
    idle | done)
      # read first, match then: with pipefail, grep -q closing the pipe early
      # would fail the pipeline and make a busy worker look stopped
      screen="$(herdr agent read "$1" --source visible 2>/dev/null)" || screen=""
      if tail -n 15 <<< "${screen}" | grep -E '[0-9]+ (shells?|background tasks?)' > /dev/null; then
        echo busy
      else
        echo stopped
      fi
      ;;
    *) echo busy ;;
  esac
}

main() {
  local inbox="" timeout=14400 quiet=180 poll=15
  local -a panes=()
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --inbox | --timeout | --quiet | --poll)
        [[ $# -ge 2 ]] || usage_error "$1 needs a value"
        case "$1" in
          --inbox) inbox="$2" ;;
          --timeout) need_number "$1" "$2"; timeout="$2" ;;
          --quiet) need_number "$1" "$2"; quiet="$2" ;;
          --poll) need_number "$1" "$2"; poll="$2" ;;
        esac
        shift 2
        ;;
      -*) usage_error "unknown option $1" ;;
      *) panes+=("$1"); shift ;;
    esac
  done
  [[ -n "${inbox}" || ${#panes[@]} -gt 0 ]] || usage_error "give --inbox or a pane id"
  if [[ -n "${inbox}" ]]; then
    mkdir -p "${inbox}"
  fi
  if [[ ${#panes[@]} -gt 0 ]]; then
    command -v herdr > /dev/null 2>&1 || usage_error "herdr not found on PATH"
  fi

  # per pane: the state seen last, since when, and for how many polls
  local -a last=() since=() count=()
  local start="${SECONDS}" i state
  while :; do
    if [[ -n "${inbox}" && -n "$(inbox_messages "${inbox}")" ]]; then
      echo "EVENT message"
      print_messages "${inbox}"
      return 0
    fi
    for ((i = 0; i < ${#panes[@]}; i++)); do
      state="$(pane_state "${panes[i]}")"
      if [[ "${state}" != "${last[i]:-}" ]]; then
        last[i]="${state}"
        since[i]="${SECONDS}"
        count[i]=0
      fi
      count[i]=$((count[i] + 1))
      # one failed call to herdr is not a closed pane
      if [[ "${state}" == gone && "${count[i]}" -ge "${GONE_POLLS}" ]] ||
        { [[ "${state}" == blocked || "${state}" == stopped ]] &&
          ((SECONDS - since[i] >= quiet)); }; then
        echo "EVENT ${state} ${panes[i]}"
        return 0
      fi
    done
    if ((SECONDS - start >= timeout)); then
      echo "EVENT timeout"
      return 0
    fi
    sleep "${poll}"
  done
}

# Run only when executed: tests source this file to call its functions.
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  set -euo pipefail
  main "$@"
fi
