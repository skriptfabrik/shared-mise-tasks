#!/bin/sh
#
# Tests the check:commits task: creates one commit per case in a temporary repository, runs the task
# on it and compares the result with the expected one. The expected results are those of commitlint
# with @commitlint/config-conventional, except for the cases marked as intended differences.

set -eu

task=$(cd "$(dirname "$0")/.." && pwd)/check/commits
repo=$(mktemp -d)
trap 'rm -rf "${repo:?}"' EXIT

git -C "$repo" init -q -b main
mkdir "$repo/.mise"
git -C "$repo" -c user.name=Test -c user.email=test@example.com commit -q --allow-empty -m 'chore: init'

refs='{ "issuePrefixes": ["#"] }'
none='{}'
x100=$(printf '%100s' '' | tr ' ' x)
total=0
failures=0

# Runs the task on HEAD and prints ok or fail
run() {
  if (cd "$repo" && usage_range=${1:-HEAD^!} sh "$task" >/dev/null 2>&1); then echo ok; else echo fail; fi
}

# Reports the result of a case
report() {
  total=$((total + 1))
  if [ "$2" = "$1" ]; then
    printf 'ok    %s\n' "$3"
  else
    failures=$((failures + 1))
    printf 'FAIL  %s (expected %s, got %s)\n' "$3" "$1" "$2"
  fi
}

# Usage: expect ok|fail <config> <message> [<author>]; an empty config removes the config file
expect() {
  if [ -n "$2" ]; then printf '%s\n' "$2" >"$repo/.mise/commits.json"; else rm -f "$repo/.mise/commits.json"; fi
  git -C "$repo" -c user.name="${4:-Test}" -c user.email=test@example.com commit -q --allow-empty -m "$3"
  report "$1" "$(run)" "$(printf '%s' "$3" | head -n 1 | cut -c 1-70) [${2:-no config}]"
}

# Header
expect ok "$refs" 'feat: add thing (#1)'
expect ok "$refs" 'feat(api): add thing (#1)'
expect ok "$refs" 'fix(): add thing (#1)'
expect ok "$refs" 'feat(api: HTTP): add thing (#1)'
expect fail "$refs" 'feat(api: http): Add thing (#1)'
# shellcheck disable=SC2016
expect ok "$refs" 'fix: `foo` handles empty input (#1)'
expect fail "$refs" 'Feat: add thing (#1)'
expect fail "$refs" 'feature: add thing (#1)'
expect fail "$refs" 'feat:add thing (#1)'
expect fail "$refs" 'feat add thing (#1)'
expect fail "$refs" 'feat: Add thing (#1)'
# Lowercase letters after a, which a range [A-Z] matches in locales like en_US.UTF-8 on macOS
expect ok "$refs" 'feat: use thing (#1)'
expect ok "$refs" 'feat: zap thing (#1)'
expect fail "$refs" 'feat: Zap thing (#1)'
expect fail "$refs" 'feat: add thing (#1).'
expect fail "$refs" 'Add thing (#1)'

# Breaking changes (intended difference: commitlint rejects them with a custom parserPreset)
expect ok "$refs" 'feat!: add thing (#1)'
expect ok "$refs" 'feat(api)!: add thing (#1)'

# Issue references
expect fail "$refs" 'feat: add thing'
expect ok "$refs" "$(printf 'feat: add thing\n\nRefs #12')"
expect ok "$refs" 'fix: add thing (owner/repo#12)'
expect ok "$refs" 'fix: add thing (#INTERN-80)'
# commitlint accepts this, as the reference #12 is followed by letters
expect ok "$refs" 'fix: add thing (#12abc)'
expect fail "$refs" 'fix: add thing (#abc)'
expect fail "$refs" 'fix: add thing (#)'
expect ok '{ "issuePrefixes": ["LAA-", "WEB-"] }' 'fix: add thing (WEB-3)'
expect ok '{ "issuePrefixes": ["LAA-", "WEB-"] }' 'fix: add thing (laa-12)'
expect fail '{ "issuePrefixes": ["LAA-", "WEB-"] }' 'fix: add thing (#12)'
expect ok '{ "issuePrefixes": ["-"] }' 'fix: add thing (-123)'
expect ok "$none" 'feat: add thing'

# Line lengths
expect ok "$none" "fix: $(printf '%95s' '' | tr ' ' x)"
expect fail "$none" "fix: $(printf '%96s' '' | tr ' ' x)"
expect ok '{ "maxLineLength": 120 }' "fix: $(printf '%115s' '' | tr ' ' x)"
expect fail '{ "maxLineLength": 120 }' "fix: $(printf '%116s' '' | tr ' ' x)"
expect ok "$none" "$(printf 'fix: add thing\n\n%s' "$x100")"
expect fail "$none" "$(printf 'fix: add thing\n\n%sx' "$x100")"
expect ok "$none" "$(printf 'fix: add thing\n\nSee https://example.com/%s' "$x100")"
expect ok "$none" "$(printf 'fix: add thing\n\nSigned-off-by: Some Person <%s@example.com>' "$x100")"
expect fail "$none" "$(printf 'fix: add thing\n\nReviewed-by: %s' "$x100")"

# Skipped messages
expect ok "$none" 'fixup! anything goes.'
expect ok "$none" 'squash! anything goes.'
expect ok "$none" 'amend! anything goes.'
expect ok "$none" 'Revert "feat: add thing"'
expect ok "$none" 'revert anything goes.'
expect ok "$none" 'Reapply "feat: add thing"'
expect ok "$none" 'reapply anything goes.'

# Bots
expect ok "$none" 'Update dependency.' 'renovate[bot]'
expect fail '{ "ignoreBots": false }' 'Update dependency.' 'renovate[bot]'
expect fail "$none" 'Update dependency.' 'robot[bot]-maintainer'
# A git built without PCRE fails on --perl-regexp
nopcre=$repo/.git/nopcre
mkdir "$nopcre"
cat >"$nopcre/git" <<EOF
#!/bin/sh
for arg; do
  case "\$arg" in --perl-regexp | -P) echo 'fatal: cannot use Perl-compatible regexes' >&2 && exit 128 ;; esac
done
exec "$(command -v git)" "\$@"
EOF
chmod +x "$nopcre/git"
git -C "$repo" -c user.name='renovate[bot]' -c user.email=test@example.com commit -q --allow-empty -m 'Update dependency.'
report ok "$(PATH=$nopcre:$PATH && export PATH && run)" 'bots are skipped with a git without PCRE'

# Types
expect ok '{ "types": ["foo"] }' 'foo: add thing'
expect fail '{ "types": ["foo"] }' 'feat: add thing'

# Config file
expect ok '' 'feat: add thing'
expect ok ' ' 'feat: add thing'
expect fail '{ "issuePrefix": ["#"] }' 'feat: add thing'
expect fail 'not json' 'feat: add thing'
rm -f "$repo/.mise/commits.json"
mkdir "$repo/.mise/commits.json"
report fail "$(run)" 'config path is a directory'
rmdir "$repo/.mise/commits.json"

# Merge commits and ranges
printf '%s\n' "$none" >"$repo/.mise/commits.json"
git -C "$repo" checkout -q -b side
git -C "$repo" -c user.name=Test -c user.email=test@example.com commit -q --allow-empty -m 'feat: add side thing'
git -C "$repo" checkout -q main
git -C "$repo" -c user.name=Test -c user.email=test@example.com merge -q --no-ff -m 'Merge it.' side
report ok "$(run)" 'merge commit is skipped'
report ok "$(run HEAD~3..HEAD)" 'range with several commits'
report fail "$(run nope..HEAD)" 'invalid range fails'

printf '\n%s of %s cases failed\n' "$failures" "$total"
[ "$failures" -eq 0 ]
