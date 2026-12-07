#!/bin/sh
# Deletes every approved review of one pull request.
# Needs: K9O_GATEWAY_URL, K9O_PROJECT_SLUG, K9O_OPERATOR_TOKEN (PROJECT_ADMIN role).
set -eu

BASE="$K9O_GATEWAY_URL/@$K9O_PROJECT_SLUG/extensions/code-review-agent/api"

curl -sS -X DELETE "$BASE/pull-requests/42/reviews?source=ci&repo=acme%2Fbilling" \
  -H "Authorization: Bearer $K9O_OPERATOR_TOKEN"
