#!/bin/sh
# Reads one approved review. The first argument is the review id from the trigger answer.
# Needs: K9O_GATEWAY_URL, K9O_PROJECT_SLUG, K9O_OPERATOR_TOKEN (PROJECT_VIEWER or higher).
set -eu

BASE="$K9O_GATEWAY_URL/@$K9O_PROJECT_SLUG/extensions/code-review-agent/api"
REVIEW_ID="$1"

curl -sS "$BASE/reviews/$REVIEW_ID" \
  -H "Authorization: Bearer $K9O_OPERATOR_TOKEN"
