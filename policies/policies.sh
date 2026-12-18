#!/usr/bin/env bash
# Compares the organization's Actions policies with the JSON files here, or writes them.
set -euo pipefail

action=${1:-}
if [[ $# -ne 1 || ! $action =~ ^(diff|apply)$ ]]; then
  echo "Usage: $0 diff|apply" >&2
  exit 2
fi

dir=$(cd "$(dirname "$0")" && pwd)

normalise() {
  jq -S '{name, enforcement, conditions, rules}' "$@"
}

for file in "$dir"/*.json; do
  path=$(jq -er '"orgs/\(.source)/actions/policies/\(.id | numbers)"' "$file")
  wanted=$(normalise "$file")
  name=$(jq -r .name <<<"$wanted")
  current=$(gh api "$path" | normalise)

  if [[ $current == "$wanted" ]]; then
    echo "ok       $name"
  elif [[ $action == diff ]]; then
    echo "differs  $name"
    diff -U2 <(echo "$current") <(echo "$wanted") | tail -n +3 | sed 's/^/   /' || true
  else
    gh api --silent -X PUT "$path" --input - <<<"$wanted"
    echo "updated  $name"
  fi
done
