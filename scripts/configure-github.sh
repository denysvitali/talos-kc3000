#!/usr/bin/env bash
# Run once with an authenticated GitHub CLI and repository admin access.
set -euo pipefail
repo=repos/denysvitali/talos-kc3000
gh api -X PATCH "$repo" --silent \
    -f description='Talos Linux builds with a Kingston KC3000 NVMe FUA thermal throttling workaround'
permissions=$repo/actions/permissions
gh api -X PUT "$permissions/workflow" -f default_workflow_permissions=read \
    -F can_approve_pull_request_reviews=false
gh api -X PUT "$permissions/fork-pr-contributor-approval" -f approval_policy=all_external_contributors
gh api -X PUT "$permissions" -F enabled=true -f allowed_actions=all
for path in "$permissions" "$permissions/workflow" "$permissions/fork-pr-contributor-approval"; do
    gh api "$path"
done
