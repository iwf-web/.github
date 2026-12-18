#!/usr/bin/env bash
# Compares the labels of every repository of the organization with labels.json, or writes them.
set -euo pipefail

usage() {
  echo "Usage: $0 diff|apply [repository...]" >&2
  exit 2
}

dir=$(cd "$(dirname "$0")" && pwd)
action=${1:-}
[[ $action == diff || $action == apply ]] || usage
shift

owner=iwf-web
if (($# == 0)); then
  # shellcheck disable=SC2046 # repository names hold no spaces
  set -- $(gh repo list "$owner" --limit 500 --no-archived --source --json name --jq '.[].name' | sort -f)
fi

for repo in "$@"; do
  echo "== $owner/$repo"
  existing=$(gh api --paginate "repos/$owner/$repo/labels?per_page=100" \
    --jq '.[] | {name, color: (.color | ascii_downcase), description: (.description // "")}' | jq -s .)
  ok=0

  while IFS= read -r wanted; do
    name=$(jq -r .name <<<"$wanted")
    # GitHub compares label names without upper and lower case.
    current=$(jq -cS --argjson wanted "$wanted" \
      'map(select((.name | ascii_downcase) == ($wanted.name | ascii_downcase)))[0] // empty' <<<"$existing")

    if [[ $current == "$wanted" ]]; then
      ok=$((ok + 1))
    elif [[ $action == diff && -z $current ]]; then
      echo "   missing  $name"
    elif [[ $action == diff ]]; then
      echo "   differs  $name: $(jq -r '"\(.color) \"\(.description)\""' <<<"$current") -> $(jq -r '"\(.color) \"\(.description)\""' <<<"$wanted")"
    elif [[ -z $current ]]; then
      gh api --silent -X POST "repos/$owner/$repo/labels" --input - <<<"$wanted"
      echo "   created  $name"
    else
      path=$(jq -r '.name | @uri' <<<"$current")
      jq '{new_name: .name, color, description}' <<<"$wanted" |
        gh api --silent -X PATCH "repos/$owner/$repo/labels/$path" --input -
      echo "   updated  $name"
    fi
  done < <(jq -cS '.[] | {name, color, description}' "$dir/labels.json")

  echo "   ok       $ok"
done
