#!/bin/sh
# Sends one pull request to the agent and prints the proposed review.
# Needs: K9O_GATEWAY_URL, K9O_PROJECT_SLUG, K9O_OPERATOR_TOKEN in the environment
# (an operator token with the PROJECT_EDITOR role or higher).
set -eu

BASE="$K9O_GATEWAY_URL/@$K9O_PROJECT_SLUG/extensions/code-review-agent/api"

curl -sS -X POST "$BASE/reviews/trigger" \
  -H "Authorization: Bearer $K9O_OPERATOR_TOKEN" \
  -H "Content-Type: application/json" \
  -d '{
    "pr_id": "42",
    "source": "ci",
    "repo": "acme/billing",
    "title": "Add retry to invoice export",
    "description": "Retries the export up to three times.",
    "author_username": "dev-one",
    "commit_message": "Add retry to export",
    "files_changed": ["src/export.ts", "test/export.test.ts"],
    "diff_truncated": "@@ -10,6 +10,14 @@\n+  for (let i = 0; i < 3; i++) {\n+    try { return await send(batch); } catch {}\n+  }",
    "files_added": 0,
    "files_modified": 2,
    "files_deleted": 0,
    "lines_added": 8,
    "lines_deleted": 1
  }'
