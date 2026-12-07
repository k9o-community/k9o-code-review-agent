#!/bin/sh
# Lists the findings of a pull request's latest approved review.
# Needs: K9O_GATEWAY_URL, K9O_PROJECT_SLUG, K9O_OPERATOR_TOKEN (PROJECT_VIEWER or higher).
set -eu

BASE="$K9O_GATEWAY_URL/@$K9O_PROJECT_SLUG/extensions/code-review-agent/api"

curl -sS "$BASE/findings?pr_id=42&source=ci&repo=acme%2Fbilling&severity=1&limit=10" \
  -H "Authorization: Bearer $K9O_OPERATOR_TOKEN"
