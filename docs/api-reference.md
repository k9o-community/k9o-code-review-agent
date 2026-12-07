# Code Review Agent: API reference

For operators and integrators. This reference describes version 1.4.0.

## Contents

1. [Functions](#1-functions)
2. [Routes](#2-routes)
3. [Tables](#3-tables)
4. [Settings](#4-settings)
5. [Errors](#5-errors)

Base path for every route: `<gateway-url>/@<project-slug>/extensions/code-review-agent/api`. Every route takes `Authorization: Bearer <operator-token>` and answers JSON. A caller below the route's role is refused by the gateway before the route runs. The extension has no schedules, no webhook routes and writes no events of its own, so those headings are omitted.

## 1. Functions

### `bff`

The one sandbox function (Bun) that serves the five routes in [section 2](#2-routes). The gateway dispatches each operator request to it with a token for that request; you do not call it directly.

| | |
|---|---|
| Called by | the gateway, for an operator request to a route below |
| Needs | the route's role, in the project the request names |
| Idempotent | see each route |
| Limits | none set by the extension |

## 2. Routes

### `POST /reviews/trigger`

Reviews one pull request: asks the configured model for findings from the context you send, and queues the review as a proposal to `code_review_findings`.

| | |
|---|---|
| Called by | operator, usually your CI or code-host integration |
| Needs | `PROJECT_EDITOR`, in the project in the URL |
| Idempotent | no. Each call asks the model and queues a proposal with a new `review_id`. |
| Limits | `diff_truncated` 60000 characters; `files_changed` 500 paths |

**Input** (JSON body)

| Field | Type | Required | Default | Notes |
|---|---|---|---|---|
| `pr_id` | string | yes | | 1 to 128 characters |
| `source` | string | yes | | a label of 1 to 32 lowercase letters, digits or hyphens |
| `repo` | string | yes | | 1 to 200 characters |
| `title` | string | yes | | 1 to 300 characters |
| `description` | string | yes | | 0 to 10000 characters; the first 600 reach the model |
| `author_username` | string | yes | | 1 to 100 characters |
| `commit_message` | string | yes | | 0 to 5000 characters; the first 300 reach the model |
| `files_changed` | array of string | yes | | 0 to 500 paths, each 1 to 500 characters; the first 50 reach the model |
| `diff_truncated` | string | yes | | 0 to 60000 characters. You truncate it; the agent does not. |
| `files_added` | integer | yes | | 0 or more |
| `files_modified` | integer | yes | | 0 or more |
| `files_deleted` | integer | yes | | 0 or more |
| `lines_added` | integer | yes | | 0 or more |
| `lines_deleted` | integer | yes | | 0 or more |

A `model` field in the body is ignored. The agent requests the model the install's `default_inference_model` setting names (`phi-3-mini` unless an admin changed it). The review reports only the categories in the `enabled_review_categories` setting, and the diff is also held to the `max_diff_lines` setting ([section 4](#4-settings)).

**Output** (HTTP 200)

| Field | Type | Notes |
|---|---|---|
| `review_id` | string | A new id for this review. Use it to read the review. |
| `pr_id` | string | Echo of the input |
| `status` | string | Always `queued`. Nothing is in effect until an admin approves in the platform approval queue. |
| `overall_severity` | integer | 0 to 3; equals the highest finding severity, or 0 with no findings |
| `approval_recommendation` | string | `approve`, `comment`, `request_changes` or `block` |
| `findings_count` | integer | 0 to 30 |
| `findings` | array of object | See the finding fields below |
| `summary` | string | 1 to 800 characters |

Finding fields:

| Field | Type | Notes |
|---|---|---|
| `category` | string | `style`, `logic`, `security`, `performance`, `docs` or `tests` |
| `severity` | integer | 0 info, 1 low, 2 medium, 3 high |
| `file` | string | A path as the model wrote it; not checked against `files_changed` |
| `line` | integer | 0 or more; not checked against the diff |
| `comment` | string | 1 to 400 characters |

The agent accepts a model answer only when: `overall_severity` equals the highest finding severity; no finding is severity 3 or (severity 2 in `security` or `logic`) unless the recommendation is `block` or `request_changes`; and no finding is severity 2 or 3 when the recommendation is `approve`.

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | A body field is missing or out of range; the message names the field | Fix the field |
| `CODE_REVIEW_AGENT_DIFF_TOO_LARGE` | 422 | `diff_truncated` is over 60000 characters or over the install's `max_diff_lines` | Truncate the diff |
| `CODE_REVIEW_AGENT_SETTINGS_UNAVAILABLE` | 503 | The install settings could not be read or are out of bounds; no model call was made | Retry; if it persists, check the settings in the Console |
| `CODE_REVIEW_AGENT_MODEL_OUTPUT_INVALID` | 422 | The model's answer failed validation | Send again |
| `CODE_REVIEW_AGENT_INFERENCE_FAILED` | 502 | The model call failed | Retry |
| `CODE_REVIEW_AGENT_WRITE_FAILED` | 502 | The proposal was not accepted as pending | Retry |
| `COLLECTION_MISSING` | 409 | The collection `code_review_findings` does not exist in the project; the body names it in `error.collection` | An operator creates it in the Console (Data > Collections), then call again |

**Example**: `snippets/illustrative/trigger-a-review.sh`, `snippets/illustrative/trigger-a-review.sh`

### `POST /reviews/:review_id/retrigger`

Reviews the same pull request again from the context you resend, and queues the new review. The earlier review is left as it is.

| | |
|---|---|
| Called by | operator |
| Needs | `PROJECT_EDITOR`, in the project in the URL |
| Idempotent | no. Each call queues a proposal with a new `review_id`. |
| Limits | as `POST /reviews/trigger` |

**Input**: path parameter `review_id` (1 to 128 characters), the id of an approved review. Body: the same fields as `POST /reviews/trigger`. `pr_id`, `source` and `repo` must equal those of the review named by `review_id`.

**Output** (HTTP 200): the output of `POST /reviews/trigger` with one more field, placed after `pr_id`.

| Field | Type | Notes |
|---|---|---|
| `retriggered_from` | string | The `review_id` in the path |

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | `review_id` is empty or over 128 characters; a body field is invalid; or `pr_id`, `source` or `repo` differs from the review (the message names which) | Fix the field |
| `CODE_REVIEW_AGENT_DIFF_TOO_LARGE` | 422 | `diff_truncated` is over 60000 characters or over the install's `max_diff_lines` | Truncate the diff |
| `CODE_REVIEW_AGENT_SETTINGS_UNAVAILABLE` | 503 | The install settings could not be read or are out of bounds; no model call was made | Retry; if it persists, check the settings in the Console |
| `CODE_REVIEW_AGENT_REVIEW_NOT_FOUND` | 404 | No approved review has this id | Check the Approvals queue; the review may be waiting, rejected or erased |
| `CODE_REVIEW_AGENT_MODEL_OUTPUT_INVALID` | 422 | The model's answer failed validation | Send again |
| `CODE_REVIEW_AGENT_INFERENCE_FAILED` | 502 | The model call failed | Retry |
| `CODE_REVIEW_AGENT_READ_FAILED` | 502 | The read of the earlier review failed | Retry |
| `CODE_REVIEW_AGENT_WRITE_FAILED` | 502 | The proposal was not accepted as pending | Retry |
| `COLLECTION_MISSING` | 409 | The collection `code_review_findings` does not exist in the project; the body names it in `error.collection` | An operator creates it in the Console (Data > Collections), then call again |

**Example**: `snippets/illustrative/retrigger-a-review.sh`, `snippets/illustrative/retrigger-a-review.sh`

### `GET /reviews/:review_id`

Reads one approved review.

| | |
|---|---|
| Called by | operator |
| Needs | `PROJECT_VIEWER` |
| Idempotent | yes, read only |
| Limits | `review_id` 1 to 128 characters |

**Input**: path parameter `review_id`.

**Output** (HTTP 200)

| Field | Type | Notes |
|---|---|---|
| `review_id` | string | |
| `pr_id` | string | |
| `source` | string | a label of 1 to 32 lowercase letters, digits or hyphens |
| `repo` | string | |
| `findings` | array of object | The finding fields above |
| `overall_severity` | integer | 0 to 3 |
| `approval_recommendation` | string | `approve`, `comment`, `request_changes`, `block` |
| `summary` | string | |
| `review_model` | string | The model named when the review was made |
| `review_at` | ISO 8601 timestamp | When the review was made, not when it was approved |

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | `review_id` is empty or over 128 characters | Fix the id |
| `CODE_REVIEW_AGENT_REVIEW_NOT_FOUND` | 404 | No approved review has this id | Check the Approvals queue |
| `CODE_REVIEW_AGENT_READ_FAILED` | 502 | The read failed | Retry |
| `COLLECTION_MISSING` | 409 | The collection `code_review_findings` does not exist in the project; the body names it in `error.collection` | An operator creates it in the Console (Data > Collections), then call again |

**Example**: `snippets/illustrative/read-a-review.sh`, `snippets/illustrative/read-a-review.sh`

### `GET /findings`

Lists the findings of a pull request's latest approved review.

| | |
|---|---|
| Called by | operator |
| Needs | `PROJECT_VIEWER` |
| Idempotent | yes, read only |
| Limits | `limit` 1 to 500, default 50; no cursor; up to 100 approved reviews of the pull request are read to find the latest |

**Input** (query string)

| Field | Type | Required | Default | Notes |
|---|---|---|---|---|
| `pr_id` | string | yes | | 1 to 128 characters |
| `source` | string | no | any source | a label of 1 to 32 lowercase letters, digits or hyphens |
| `repo` | string | no | any repository | 1 to 200 characters |
| `severity` | integer | no | all severities | 0 to 3; only findings of exactly this severity |
| `limit` | integer | no | 50 | 1 to 500 |

Without `source` and `repo`, reviews of every pull request with this `pr_id` are considered, and the latest of them wins. Pass both when two repositories can share an id.

**Output** (HTTP 200)

| Field | Type | Notes |
|---|---|---|
| `pr_id` | string | Echo of the input |
| `review_id` | string or null | The latest approved review by `review_at`; `null` when none |
| `review_at` | ISO 8601 timestamp or null | `null` when no approved review exists |
| `items` | array of object | Findings of that review (each with the finding fields of `POST /reviews/trigger`), filtered by `severity`, at most `limit`; empty when none |

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | `pr_id` is missing or over 128 characters; `source` is not a label of 1 to 32 lowercase letters, digits or hyphens; `repo` is empty or over 200 characters; `severity` is not an integer from 0 to 3; `limit` is not an integer from 1 to 500 | Fix the parameter |
| `CODE_REVIEW_AGENT_READ_FAILED` | 502 | The read failed | Retry |
| `COLLECTION_MISSING` | 409 | The collection `code_review_findings` does not exist in the project; the body names it in `error.collection` | An operator creates it in the Console (Data > Collections), then call again |

**Example**: `snippets/illustrative/list-findings.sh`, `snippets/illustrative/list-findings.sh`

### `DELETE /pull-requests/:pr_id/reviews`

Deletes every approved review of one pull request, to answer an erasure request.

| | |
|---|---|
| Called by | operator |
| Needs | `PROJECT_ADMIN`, in the project in the URL |
| Idempotent | yes. A second call finds nothing and answers `deleted: 0`. |
| Limits | up to 5000 records per call (pages of 100, at most 50 rounds) |

**Input**: path parameter `pr_id` (1 to 128 characters); query parameters:

| Field | Type | Required | Default | Notes |
|---|---|---|---|---|
| `source` | string | yes | | a label of 1 to 32 lowercase letters, digits or hyphens |
| `repo` | string | yes | | 1 to 200 characters |

**Output** (HTTP 200)

| Field | Type | Notes |
|---|---|---|
| `pr_id` | string | Echo of the input |
| `source` | string | Echo of the input |
| `repo` | string | Echo of the input |
| `deleted` | integer | Records deleted by this call |

Pending proposals are not reachable from this route. Reject them in the Approvals queue.

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | `pr_id` is empty or over 128 characters, or `source` or `repo` is missing or invalid | Fix the input |
| `CODE_REVIEW_AGENT_ERASE_QUEUED` | 409 | A project approval policy queued a delete. It was not applied; the erasure is not complete. | Approve the queued deletion or lift the policy, then call again |
| `CODE_REVIEW_AGENT_ERASE_FAILED` | 502 | The removal stopped part-way, or more than 5000 records matched | Call again to continue |
| `COLLECTION_MISSING` | 409 | The collection `code_review_findings` does not exist in the project; the body names it in `error.collection` | An operator creates it in the Console (Data > Collections), then call again |

**Example**: `snippets/illustrative/erase-a-pull-request.sh`, `snippets/illustrative/erase-a-pull-request.sh`

## 3. Tables

The agent declares no table schema. It proposes documents to one collection, and reads and deletes in it.

### `code_review_findings`

One document per approved review. The collection assigns the document id; `review_id` is the id the routes use.

| Column | Type | Nullable | Meaning |
|---|---|---|---|
| `review_id` | string | no | The id returned as `review_id` |
| `pr_id` | string | no | The pull request id |
| `source` | string | no | a label of 1 to 32 lowercase letters, digits or hyphens |
| `repo` | string | no | The repository |
| `findings` | array of object | no | Each with `category`, `severity`, `file`, `line`, `comment`; possibly empty |
| `overall_severity` | integer | no | 0 to 3 |
| `approval_recommendation` | string | no | `approve`, `comment`, `request_changes`, `block` |
| `summary` | string | no | The model's summary |
| `review_model` | string | no | The model the review used: `phi-3-mini` or `mistral-7b` |
| `review_at` | ISO 8601 timestamp | no | When the review was made |

Written by: proposal only, approved by an admin in the platform approval queue. Read by: `GET /reviews/:review_id`, `GET /findings` and `POST /reviews/:review_id/retrigger`, which filter on `review_id`, `pr_id`, `source` and `repo`. Deleted by: `DELETE /pull-requests/:pr_id/reviews`. Retention: none set. The agent defines no index.

## 4. Settings

The extension declares three install settings. An admin sets them in the Console; each change needs a fresh step-up. The agent reads them on every review and refuses the review (503 `CODE_REVIEW_AGENT_SETTINGS_UNAVAILABLE`, before any model call) when it cannot read them or a value is outside its bounds. A request body cannot change a setting.

| Setting | Type | Default | Bounds | Effect |
|---|---|---|---|---|
| `enabled_review_categories` | list | `style`, `security` | one to six of `style`, `logic`, `security`, `performance`, `docs`, `tests`; no repeats | The model is asked for these categories only. A finding in any other category is dropped, and `overall_severity` and `approval_recommendation` are then worked out from the findings that remain. |
| `max_diff_lines` | integer | 5000 | 100 to 20000 | A diff with more lines is refused with 422 `CODE_REVIEW_AGENT_DIFF_TOO_LARGE`. The 60000-character limit applies as well. |
| `default_inference_model` | one of `phi-3-mini`, `mistral-7b` | `phi-3-mini` | the two listed | The model every review requests. |

## 5. Errors

Every route answers a failure as `{ "ok": false, "error": "<text>", "code": "<code>" }`. Branch on `code`.

A failure also carries `message` (the same text as `error`) and `context` (the other fields of the failure).

| Code | Status | Reasons | Retry can succeed |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | The `error` text names the field that failed, never its value. On retrigger it also names `pr_id`, `source` or `repo` when it differs from the review. | After you fix the input |
| `CODE_REVIEW_AGENT_DIFF_TOO_LARGE` | 422 | `diff_truncated` is over 60000 characters or over the install's `max_diff_lines` | After you truncate the diff |
| `CODE_REVIEW_AGENT_SETTINGS_UNAVAILABLE` | 503 | The install settings could not be read or are out of bounds; no model call was made | After the settings can be read |
| `CODE_REVIEW_AGENT_REVIEW_NOT_FOUND` | 404 | No approved review has the id. The proposal may be waiting, rejected or erased. | After approval |
| `CODE_REVIEW_AGENT_MODEL_OUTPUT_INVALID` | 422 | The model's answer is not JSON or not an object, or breaks a rule: `findings` not an array or over 30 entries; a finding with a `category` or `severity` outside the allowed values, an empty `file` or `comment`, or a `line` that is not an integer of 0 or more; `overall_severity` outside 0 to 3 or different from the highest finding severity; `approval_recommendation` outside the four values; `summary` empty; the recommendation too lenient for the findings (see `POST /reviews/trigger`). The response does not say which. | Yes, the model answers differently |
| `CODE_REVIEW_AGENT_INFERENCE_FAILED` | 502 | The model call failed | Yes |
| `CODE_REVIEW_AGENT_READ_FAILED` | 502 | A read of `code_review_findings` failed | Yes |
| `CODE_REVIEW_AGENT_WRITE_FAILED` | 502 | A proposal was not accepted as pending, or no proposal was made | Yes |
| `CODE_REVIEW_AGENT_ERASE_FAILED` | 502 | The removal stopped part-way, or more than 5000 records matched | Yes, and it continues |
| `CODE_REVIEW_AGENT_ERASE_QUEUED` | 409 | A project approval policy queued a delete; the erasure is not complete | After the queued deletion is approved or the policy is lifted |
| `COLLECTION_MISSING` | 409 | The collection `code_review_findings` does not exist in the project. The body is `{ ok: false, error: { code, collection, message } }`. | After an operator creates the collection |
