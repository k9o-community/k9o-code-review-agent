#!/bin/sh
# Reviews the same pull request again from a resent context. The first argument is the
# id of an approved review of that pull request. The result is a new review.
# Needs: K9O_GATEWAY_URL, K9O_PROJECT_SLUG, K9O_OPERATOR_TOKEN (PROJECT_EDITOR or higher).
set -eu

BASE="$K9O_GATEWAY_URL/@$K9O_PROJECT_SLUG/extensions/code-review-agent/api"
REVIEW_ID="$1"

curl -sS -X POST "$BASE/reviews/$REVIEW_ID/retrigger" \
  -H "Authorization: Bearer $K9O_OPERATOR_TOKEN" \
  -H "Content-Type: application/json" \
  -d '{
    "pr_id": "42",
    "source": "ci",
    "repo": "acme/billing",
    "title": "Add retry to invoice export",
    "description": "Retries the export up to three times.",
    "author_username": "dev-one",
    "commit_message": "Rethrow after the last attempt",
    "files_changed": ["src/export.ts", "test/export.test.ts"],
    "diff_truncated": "@@ -10,6 +10,16 @@\n+  throw lastError;",
    "files_added": 0,
    "files_modified": 2,
    "files_deleted": 0,
    "lines_added": 10,
    "lines_deleted": 1
  }'
