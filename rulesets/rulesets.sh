#!/usr/bin/env bash
# Compares the rulesets of every repository in repos.json with the JSON files here, or writes them.
set -euo pipefail

usage() {
  echo "Usage: $0 diff|apply [repository...]" >&2
  exit 2
}

dir=$(cd "$(dirname "$0")" && pwd)
action=${1:-}
[[ $action == diff || $action == apply ]] || usage
shift

owner=$(jq -r .owner "$dir/repos.json")
if (($# == 0)); then
  # shellcheck disable=SC2046 # repository names hold no spaces
  set -- $(jq -r '.repos | keys[]' "$dir/repos.json")
fi

# GitHub returns rules, checks and bypass actors in any order, and fields that cannot be written.
normalise() {
  jq -S '{name, target, enforcement, conditions,
    bypass_actors: (.bypass_actors | sort_by(.actor_type, .actor_id)),
    rules: (.rules | sort_by(.type) | map(
      if .type == "required_status_checks"
      then .parameters.required_status_checks |= sort_by(.context) else . end))}' "$@"
}

for repo in "$@"; do
  files=$(jq -r --arg repo "$repo" '.repos[$repo] // empty | .rulesets[], (select(.checks) | "tests")' "$dir/repos.json")
  if [[ -z $files ]]; then
    echo "$repo is not in repos.json" >&2
    exit 1
  fi

  echo "== $owner/$repo"
  existing=$(gh api --paginate "repos/$owner/$repo/rulesets?includes_parents=false" --jq '.[] | [.id, .name] | @tsv')
  wanted_names=''

  for file in $files; do
    wanted=$(normalise "$dir/$file.json")
    # 15368 is GitHub Actions: no other app can report the check.
    if [[ $file == tests ]]; then
      wanted=$(jq -S --arg repo "$repo" --slurpfile config "$dir/repos.json" \
        '.rules[0].parameters.required_status_checks = [$config[0].repos[$repo].checks[] | {context: ., integration_id: 15368}]' <<<"$wanted" | normalise)
    fi
    name=$(jq -er .name <<<"$wanted") || { echo "$file.json is empty or has no name" >&2; exit 1; }
    wanted_names+="$name"$'\n'
    id=$(awk -F'\t' -v name="$name" '$2 == name { print $1; exit }' <<<"$existing")

    current=''
    if [[ -n $id ]]; then
      current=$(gh api "repos/$owner/$repo/rulesets/$id" | normalise)
    fi
    if [[ $current == "$wanted" ]]; then
      echo "   ok       $name"
      continue
    fi

    if [[ $action == diff ]]; then
      [[ -n $id ]] && echo "   differs  $name" || echo "   missing  $name"
      if [[ -n $id ]]; then
        diff -U2 <(echo "$current") <(echo "$wanted") | tail -n +3 | sed 's/^/      /' || true
      fi
    elif [[ -n $id ]]; then
      gh api --silent -X PUT "repos/$owner/$repo/rulesets/$id" --input - <<<"$wanted"
      echo "   updated  $name"
    else
      gh api --silent -X POST "repos/$owner/$repo/rulesets" --input - <<<"$wanted"
      echo "   created  $name"
    fi
  done

  while IFS=$'\t' read -r _ name; do
    if [[ -n $name ]] && ! grep -qxF -- "$name" <<<"$wanted_names"; then
      echo "   extra    $name (not in repos.json, left alone)"
    fi
  done <<<"$existing"
done
