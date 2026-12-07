# Code Review Agent: usage guide

For integrators and operators. Each task starts from a project with the extension installed and ends in a result you can check. Placeholders: `<gateway-url>`, `<project-slug>` and `<operator-token>` (see the [README](README.md#8-placeholders)). The snippets read them from `K9O_GATEWAY_URL`, `K9O_PROJECT_SLUG` and `K9O_OPERATOR_TOKEN`.

Operators reach this extension only through the extension forwarder, signed in with a Console or CLI session. A personal access token is refused.

## Contents

1. [Concept: a review is a proposal](#1-concept-a-review-is-a-proposal)
2. [Send the first pull request and read the proposal](#2-send-the-first-pull-request-and-read-the-proposal)
3. [Approve the proposal](#3-approve-the-proposal)
4. [Read results back](#4-read-results-back)
5. [Review the same pull request again](#5-review-the-same-pull-request-again)
6. [Erase a pull request's reviews](#6-erase-a-pull-requests-reviews)
7. [Change what the agent is told](#7-change-what-the-agent-is-told)

## 1. Concept: a review is a proposal

`POST /reviews/trigger` and `POST /reviews/:review_id/retrigger` queue a proposal and answer at once. An admin approves or rejects it in the platform approval queue. Until then the read routes do not return it: they return approved records only. The call that queued the proposal is the maker; the person who approves is the checker. A pull request is identified by three values together: `pr_id`, `source` and `repo`. See [`code_review_findings`](api-reference.md#code_review_findings) for the stored fields.

### Create the collections

An operator creates the collection before the first call; the extension does not create it. In the Console, open Data > Collections and create:

| Collection | Used for |
|---|---|
| `code_review_findings` | Proposed reviews (propose), and reading and erasing approved ones (read, delete) |

Until it exists, every route that touches it answers 409 `COLLECTION_MISSING` with the collection's name in `error.collection`.

## 2. Send the first pull request and read the proposal

**Goal.** Send one pull request and read the review the model proposes.

**Before you start.**
- The extension is installed and the configured model is available to the project.
- You hold a `PROJECT_EDITOR` operator token.
- You have the pull request's id, repository, title, description, author, latest commit message, changed file paths, line and file counts, and its diff, truncated to 60000 characters or fewer. Your CI or integration gets these from your code host; the agent does not.

**Steps.**
1. Call [`POST /reviews/trigger`](api-reference.md#post-reviewstrigger) with the pull request in the body. All fourteen fields are required: `pr_id`, `source`, `repo`, `title`, `description`, `author_username`, `commit_message`, `files_changed`, `diff_truncated`, `files_added`, `files_modified`, `files_deleted`, `lines_added` and `lines_deleted`. You send the diff; the agent does not fetch it.
2. Read the answer: `review_id`, `status`, `overall_severity`, `approval_recommendation`, `findings_count`, `findings` (each with `category`, `severity`, `file`, `line` and `comment`) and `summary`. The findings come from the model and differ between runs; the keys and types do not. Keep `review_id`.

**Check.** `status` is `queued` and `review_id` is an id. A request for that review still answers 404 `CODE_REVIEW_AGENT_REVIEW_NOT_FOUND`, because nobody has approved it.

**When it goes wrong.**
- 400 `K9O_VALIDATION_ERROR`: the `error` text names the field, for example `source must be a label of 1 to 32 characters: lowercase letters, digits and hyphens`. Fix that field and send again.
- 422 `CODE_REVIEW_AGENT_DIFF_TOO_LARGE`: truncate `diff_truncated` to 60000 characters or fewer, and to no more lines than the install's `max_diff_lines` (5000 unless an admin changed it).
- 503 `CODE_REVIEW_AGENT_SETTINGS_UNAVAILABLE`: the install settings could not be read, so no review ran. Send it again; if it persists, check the settings in the Console.
- 422 `CODE_REVIEW_AGENT_MODEL_OUTPUT_INVALID`: the model's answer failed validation. Send the pull request again.
- 502 `CODE_REVIEW_AGENT_INFERENCE_FAILED` or `CODE_REVIEW_AGENT_WRITE_FAILED`: the model call or the proposal failed. Send it again.

**Next.** [Approve the proposal](#3-approve-the-proposal).

## 3. Approve the proposal

**Goal.** Make the review a record that the read routes return.

**Before you start.** Task 2 is done. An admin does this task.

**Steps.**
1. Open the project's Approvals queue in the Console.
2. Find the pending change that targets the `code_review_findings` collection and holds the pull request's `pr_id`.
3. Read the proposed document: `findings`, `overall_severity`, `approval_recommendation`, `summary`.
4. Approve it, or reject it with a reason.

**Check.** `GET /reviews/:review_id` answers 200 for the review (task 4).

**When it goes wrong.**
- The change is not in the queue: the call that queued it did not answer `queued`; read its error code in the [reference](api-reference.md#5-errors).
- Your role cannot decide the proposal: ask an admin.

**Next.** [Read results back](#4-read-results-back).

## 4. Read results back

**Goal.** Read one approved review, then the findings of a pull request's latest approved review.

**Before you start.** At least one proposal is approved. You hold a `PROJECT_VIEWER` token or higher.

**Steps.**
1. Read one review with [`GET /reviews/:review_id`](api-reference.md#get-reviewsreview_id) (`snippets/illustrative/read-a-review.sh`, twin `.sh`). The answer carries the review's `findings`, `overall_severity`, `approval_recommendation`, `summary`, `review_model` and `review_at`.

`snippets/illustrative/read-a-review.sh`

Illustrative: shows the shape of the call. Replace the placeholders for your project.
```sh
#!/bin/sh
# Reads one approved review. The first argument is the review id from the trigger answer.
# Needs: K9O_GATEWAY_URL, K9O_PROJECT_SLUG, K9O_OPERATOR_TOKEN (PROJECT_VIEWER or higher).
set -eu

BASE="$K9O_GATEWAY_URL/@$K9O_PROJECT_SLUG/extensions/code-review-agent/api"
REVIEW_ID="$1"

curl -sS "$BASE/reviews/$REVIEW_ID" \
  -H "Authorization: Bearer $K9O_OPERATOR_TOKEN"
```
2. List the findings of a pull request's latest approved review with [`GET /findings`](api-reference.md#get-findings), passing `pr_id`, `source`, `repo` and optionally `severity` and `limit` (`snippets/illustrative/list-findings.sh`, twin `.sh`). `severity` keeps only findings of exactly that severity: 0 info, 1 low, 2 medium, 3 high.

`snippets/illustrative/list-findings.sh`

Illustrative: shows the shape of the call. Replace the placeholders for your project.
```sh
#!/bin/sh
# Lists the findings of a pull request's latest approved review.
# Needs: K9O_GATEWAY_URL, K9O_PROJECT_SLUG, K9O_OPERATOR_TOKEN (PROJECT_VIEWER or higher).
set -eu

BASE="$K9O_GATEWAY_URL/@$K9O_PROJECT_SLUG/extensions/code-review-agent/api"

curl -sS "$BASE/findings?pr_id=42&source=ci&repo=acme%2Fbilling&severity=1&limit=10" \
  -H "Authorization: Bearer $K9O_OPERATOR_TOKEN"
```

**Check.** `review_id` in the list is the review with the latest `review_at`. When the pull request has no approved review, the route answers 200 with `review_id` `null` and `items` `[]`.

**When it goes wrong.**
- 400 `K9O_VALIDATION_ERROR` with `pr_id must be a string of 1 to 128 characters`, `severity must be an integer from 0 to 3` or `limit must be an integer from 1 to 500`: fix the parameter.
- Findings from the wrong pull request: two repositories can use the same `pr_id`. Pass `source` and `repo` as well.

**Next.** [Review the same pull request again](#5-review-the-same-pull-request-again).

## 5. Review the same pull request again

**Goal.** Review a pull request again after it changed, keeping the earlier review.

**Before you start.** An approved review of the pull request exists, and you know its `review_id`. You hold a `PROJECT_EDITOR` token.

**Steps.**
1. Collect the pull request's current context and diff. The agent keeps no diff, so you send all fields again.
2. Call [`POST /reviews/:review_id/retrigger`](api-reference.md#post-reviewsreview_idretrigger) with the review's id in the path and the full body (`snippets/illustrative/retrigger-a-review.sh`, twin `.sh`). `pr_id`, `source` and `repo` in the body must match the review. The answer has the fields of the first review plus `retriggered_from`, the id of the review you retriggered.

`snippets/illustrative/retrigger-a-review.sh`

Illustrative: shows the shape of the call. Replace the placeholders for your project.
```sh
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
```
3. An admin approves the new proposal (task 3).

**Check.** `GET /findings` with the same `pr_id`, `source` and `repo` returns the new review's `review_id` and its findings. The first review is still readable by its id.

**When it goes wrong.**
- 404 `CODE_REVIEW_AGENT_REVIEW_NOT_FOUND`: no approved review has that id. It may still be waiting for its checker.
- 400 `K9O_VALIDATION_ERROR` with `pr_id must match the pull request of the review being retriggered` (or `source`, `repo`): the body names a different pull request. Send the same three values.
- 422 `CODE_REVIEW_AGENT_DIFF_TOO_LARGE`: truncate the diff.

**Next.** [Erase a pull request's reviews](#6-erase-a-pull-requests-reviews).

## 6. Erase a pull request's reviews

**Goal.** Delete every approved review of one pull request.

**Before you start.** You hold a `PROJECT_ADMIN` token. Pending proposals for the pull request are not reachable from this route: reject them in the Approvals queue first.

**Steps.**
1. Call [`DELETE /pull-requests/:pr_id/reviews`](api-reference.md#delete-pull-requestspr_idreviews) with `source` and `repo` in the query, both required (`snippets/illustrative/erase-a-pull-request.sh`, twin `.sh`). The answer carries `pr_id`, `source`, `repo` and `deleted`.

`snippets/illustrative/erase-a-pull-request.sh`

Illustrative: shows the shape of the call. Replace the placeholders for your project.
```sh
#!/bin/sh
# Deletes every approved review of one pull request.
# Needs: K9O_GATEWAY_URL, K9O_PROJECT_SLUG, K9O_OPERATOR_TOKEN (PROJECT_ADMIN role).
set -eu

BASE="$K9O_GATEWAY_URL/@$K9O_PROJECT_SLUG/extensions/code-review-agent/api"

curl -sS -X DELETE "$BASE/pull-requests/42/reviews?source=ci&repo=acme%2Fbilling" \
  -H "Authorization: Bearer $K9O_OPERATOR_TOKEN"
```

**Check.** `GET /findings` with that `pr_id`, `source` and `repo` answers 200 with `review_id` `null` and `items` `[]`.

**When it goes wrong.**
- 409 `CODE_REVIEW_AGENT_ERASE_QUEUED`: a project approval policy on `code_review_findings` queued a delete instead of applying it. The erasure is not complete. Approve the queued deletion or lift the policy, then run the call again; what was already deleted stays deleted.

- 502 `CODE_REVIEW_AGENT_ERASE_FAILED`: the removal stopped part-way. Call again.

**Next.** [Change what the agent is told](#7-change-what-the-agent-is-told).

## 7. Change what the agent is told

**Goal.** Change the inputs that steer a review.

**Before you start.** Task 2 works.

**Steps.** An admin controls three install settings in the Console: the finding categories a review reports (`enabled_review_categories`), the largest diff in lines (`max_diff_lines`) and the model (`default_inference_model`). The agent has no setting for its prompt, a style guide or a severity threshold. What you control is the request:
1. To give the model more or less code, change `diff_truncated`. The whole value reaches the model, up to 60000 characters. Drop generated and vendored files from it before you send.
2. To give the model intent, write the pull request `title` and `description`. The first 600 characters of the description and the first 300 of the commit message reach the model.
3. To list what changed, fill `files_changed`. The first 50 paths reach the model.
4. Send the pull request again. A model answer is not the same twice, and the agent applies no rule of your own.

**Check.** The new proposal's `findings` and `approval_recommendation` reflect the change.

**When it goes wrong.** A body that sets `model` is accepted and the field is ignored; the agent requests the model the install setting names.

**Next.** [Send the first pull request](#2-send-the-first-pull-request-and-read-the-proposal) again with the new inputs.
