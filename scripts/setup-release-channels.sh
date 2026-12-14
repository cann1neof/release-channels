#!/usr/bin/env bash
# One-time GitHub setup for test -> beta -> main release channels. Run as a repo admin; safe to re-run.
#   - creates test and beta from main if missing
#   - rulesets: test (squash/rebase, linear), beta (merge commits only), main (merge commits allowed);
#     all: PR required, CI check required, no force-push, no delete (+ signed commits if SIGNED=1)
#   - environments: beta, and stable with you as required reviewer
#   - lets GitHub Actions open pull requests (for promote.yml)
#   - FEED=1 (Sparkle/WinSparkle apps only): orphan gh-pages branch with an empty appcast, served by GitHub Pages
# Rulesets and environment reviewers need a public repo, GitHub Pro, or a paid org; on a free private repo the API calls fail.
# Usage: [CHECK="Build & test"] [SIGNED=1] [FEED=1] [APP=Name] setup-release-channels.sh owner/repo
set -euo pipefail
R="${1:?usage: setup-release-channels.sh owner/repo}"
CHECK_NAME="${CHECK:-Build & test}"
APP="${APP:-$(cut -d/ -f2 <<<"$R")}"
ME="$(gh api user --jq .id)"
DEFAULT="$(gh api "repos/$R" --jq .default_branch)"

for B in test beta; do
  gh api "repos/$R/git/ref/heads/$B" >/dev/null 2>&1 ||
    gh api "repos/$R/git/refs" -f "ref=refs/heads/$B" \
      -f "sha=$(gh api "repos/$R/git/ref/heads/$DEFAULT" --jq .object.sha)" --jq '"created " + .ref'
done

ruleset() {
  local id
  id="$(gh api "repos/$R/rulesets" --jq ".[] | select(.name == \"$1\") | .id")"
  if [[ -n "$id" ]]; then gh api -X PUT "repos/$R/rulesets/$id" --input - --jq '"updated ruleset " + .name'
  else gh api "repos/$R/rulesets" --input - --jq '"created ruleset " + .name'; fi
}

channel() {
  jq -n --arg name "$1" --arg ref "refs/heads/$2" --argjson linear "$3" --argjson methods "$4" \
        --arg check "$CHECK_NAME" --argjson signed "${SIGNED:-0}" '{
    name: $name, target: "branch", enforcement: "active",
    bypass_actors: [{actor_id: 5, actor_type: "RepositoryRole", bypass_mode: "pull_request"}],
    conditions: {ref_name: {include: [$ref], exclude: []}},
    rules: ([{type: "deletion"}, {type: "non_fast_forward"},
             {type: "pull_request", parameters: {required_approving_review_count: 0, dismiss_stale_reviews_on_push: false,
               require_code_owner_review: false, require_last_push_approval: false,
               required_review_thread_resolution: false, allowed_merge_methods: $methods}},
             {type: "required_status_checks", parameters: {strict_required_status_checks_policy: false,
               do_not_enforce_on_create: true, required_status_checks: [{context: $check}]}}]
            + (if $linear then [{type: "required_linear_history"}] else [] end)
            + (if $signed == 1 then [{type: "required_signatures"}] else [] end))
  }' | ruleset "$1"
}
channel "Test channel" test true '["squash", "rebase"]'
channel "Beta channel" beta false '["merge"]'
channel "Stable channel" "$DEFAULT" false '["merge"]'

gh api -X PUT "repos/$R/environments/beta" --input - --jq '"environment " + .name' <<<'{}'
gh api -X PUT "repos/$R/environments/stable" --input - --jq '"environment " + .name + " (needs your approval)"' \
  <<<"{\"reviewers\":[{\"type\":\"User\",\"id\":$ME}],\"prevent_self_review\":false}"

if gh api -X PUT "repos/$R/actions/permissions/workflow" -f default_workflow_permissions=read \
     -F can_approve_pull_request_reviews=true >/dev/null 2>&1; then
  echo "GitHub Actions may open pull requests"
else
  echo "Skipped: the organization blocks Actions from opening PRs. Allow it with:"
  echo "  gh api -X PUT orgs/$(cut -d/ -f1 <<<"$R")/actions/permissions/workflow -f default_workflow_permissions=read -F can_approve_pull_request_reviews=true"
fi

gh api -X PATCH "repos/$R" -f default_branch=test --jq '"default branch: " + .default_branch' || true

if [[ "${FEED:-0}" == 1 ]]; then
  if ! gh api "repos/$R/git/ref/heads/gh-pages" >/dev/null 2>&1; then
    blob() { gh api "repos/$R/git/blobs" -f encoding=utf-8 -f "content=$1" --jq .sha; }
    NOJ="$(blob '')"
    FEEDSHA="$(blob "<?xml version=\"1.0\" encoding=\"utf-8\"?>
<rss version=\"2.0\" xmlns:sparkle=\"http://www.andymatuschak.org/xml-namespaces/sparkle\">
  <channel><title>$APP</title><description>$APP updates</description></channel>
</rss>
")"
    TREE="$(jq -n --arg n "$NOJ" --arg a "$FEEDSHA" '{tree: [
        {path: ".nojekyll", mode: "100644", type: "blob", sha: $n},
        {path: "appcast.xml", mode: "100644", type: "blob", sha: $a}]}' | gh api "repos/$R/git/trees" --input - --jq .sha)"
    COMMIT="$(gh api "repos/$R/git/commits" -f message="Update feed" -f "tree=$TREE" --jq .sha)"
    gh api "repos/$R/git/refs" -f ref=refs/heads/gh-pages -f "sha=$COMMIT" --jq '"created " + .ref'
  fi
  gh api "repos/$R/pages" >/dev/null 2>&1 ||
    gh api "repos/$R/pages" --input - --jq '"Pages: " + .html_url' <<<'{"source":{"branch":"gh-pages","path":"/"}}' || true
  echo "Feed: https://$(cut -d/ -f1 <<<"$R").github.io/$(cut -d/ -f2 <<<"$R")/appcast.xml"
fi
echo "Next: set the signing and update-key secrets (see the platform section of the skill)."
