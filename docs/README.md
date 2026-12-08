# Code Review Agent

Code Review Agent takes one pull request per request, asks a language model for categorised findings, an overall severity and an approval recommendation, and queues that review as a proposal that an admin approves in the platform approval queue before it exists as a record. It runs inside your project and calls no external system: you send the pull request's title, file list and diff in the request body, and the model call goes through the gateway's `k9o.ai.generate`.

For evaluators and integrators. Operators read the [API reference](api-reference.md).

## Contents

1. [Quick start](#1-quick-start)
2. [What it does and does not do](#2-what-it-does-and-does-not-do)
3. [Requirements](#3-requirements)
4. [Install and configure](#4-install-and-configure)
5. [Troubleshooting](#5-troubleshooting)
6. [What it stores and where it sends data](#6-what-it-stores-and-where-it-sends-data)
7. [Limits](#7-limits)
8. [Placeholders](#8-placeholders)
9. [Where to go next](#9-where-to-go-next)

## 1. Quick start

You need five things in place before you call a route.

- **The extension is installed and enabled in the project**, with the permissions in [section 3](#3-requirements), and the configured model is available to the project.
- **An operator token** with the role the route needs: `PROJECT_EDITOR` for `POST /reviews/trigger` and `POST /reviews/:review_id/retrigger`; `PROJECT_VIEWER` for the reads; `PROJECT_ADMIN` for the erase.
- **An admin** to approve each proposal in the platform approval queue. Until an admin approves, the read routes do not return the review.
- **The collection exists.** `code_review_findings` exists in the project; the extension does not create it. An operator creates it in the Console (Data > Collections). The agent proposes into it and writes nothing to it directly.
- **The environment variables set:** `K9O_GATEWAY_URL`, `K9O_PROJECT_SLUG` and `K9O_OPERATOR_TOKEN` ([section 8](#8-placeholders)).

The first route to call is [`POST /reviews/trigger`](api-reference.md#post-reviewstrigger). It requires `pr_id`, `source` (a label of 1 to 32 lowercase letters, digits or hyphens, such as `ci`), `repo`, `title`, `description`, `author_username`, `commit_message`, `files_changed`, `diff_truncated` (at most 60000 characters; you truncate it), `files_added`, `files_modified`, `files_deleted`, `lines_added` and `lines_deleted`. The call answers `queued` with a `review_id`; an admin approves that change in the platform approval queue, and then [`GET /reviews/:review_id`](api-reference.md#get-reviewsreview_id) returns the review.

Make the first call:

Illustrative: shows the shape of the call. Replace the placeholders for your project.

```sh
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
```

The [usage guide](usage-guide.md) walks through each task, and [snippets/illustrative/trigger-a-review.sh](snippets/illustrative/trigger-a-review.sh) is the complete script for this call.

## 2. What it does and does not do

**Does**

- Accepts one pull request per call (`POST /reviews/trigger`) from any code host or CI, as fields in a JSON body, and returns the model's review: `findings` (each with `category`, `severity`, `file`, `line`, `comment`), `overall_severity` (0 to 3), `approval_recommendation` (`approve`, `comment`, `request_changes` or `block`) and a `summary`.
- Rejects a model answer that breaks its own rules: `overall_severity` must equal the highest finding severity, and the recommendation must follow the severity policy (see the [API reference](api-reference.md#post-reviewstrigger)).
- Queues every review as a proposal. The call answers `queued`. Nothing is written to `code_review_findings` until an admin approves the proposal in the platform approval queue.
- Reviews the same pull request again (`POST /reviews/:review_id/retrigger`) from the context you send again. The result is a new review; the earlier one stays.
- Reads approved reviews back (`GET /reviews/:review_id`) and lists the findings of a pull request's latest approved review (`GET /findings`).
- Deletes every approved review of one pull request (`DELETE /pull-requests/:pr_id/reviews`, PROJECT_ADMIN).
- Uses the model the install setting `default_inference_model` names (`phi-3-mini` by default). The request body cannot change the model.

**Does not**

- Fetch anything from a code host. It takes the title, file list and diff in the request body. It does not receive webhooks, so your CI or integration calls the route.
- Post comments, approve, request changes on or block a pull request. `approval_recommendation` is a field in a record; nothing in your repository changes.
- Approve anything on its own. Every review, including `approve`, waits for an admin to approve it in the platform approval queue. "Approved" means an admin approved the proposal; it does not name a compliance role.
- Apply a style guide or a security ruleset. There is no configuration for either; the model reads the diff and decides. No deterministic scan runs.
- Check that a finding's file and line exist in the diff. The model writes `file` and `line`; the agent stores them as given.
- Review a diff over 60000 characters or over the `max_diff_lines` setting. You truncate the diff first; the agent does not.
- Keep the diff. Only the findings, the summary and identifiers are stored.
- Emit audit events of its own, run on a schedule, or add a Console page. Maker-Checker proposals appear in the project's Approvals queue.
- Erase a pull request's pending proposals. Reject them in the Approvals queue.
- Take a setting from a request body. The three install settings in [section 4](#4-install-and-configure) come only from the install.

## 3. Requirements

| Need | Detail |
|---|---|
| Extension version | `1.4.3` |
| Permissions it asks for | `documents` `propose` on `code_review_findings`; `documents` `read` on `code_review_findings`; `documents` `delete` on `code_review_findings`; `ai` `generate` (the platform takes no model list on this permission; the gateway checks each call against the two models the extension declares, `phi-3-mini` and `mistral-7b`) |
| Model | The model named by the `default_inference_model` setting (`phi-3-mini` by default) must be available to the project. |
| Roles | An operator token. `PROJECT_EDITOR` to review and retrigger, `PROJECT_VIEWER` to read, `PROJECT_ADMIN` to erase. |
| Approval | An admin approves each proposal in the platform approval queue. The install is the maker. Under permissive governance one admin can approve alone. |
| Vault secrets | None. The agent holds no VCS credential. |
| To run the snippets | `curl`. |

## 4. Install and configure

Install the extension from the catalogue into the project and accept the permissions in [section 3](#3-requirements). It runs on the defaults below, and an admin can change them in the Console. The agent reads them on every review and refuses a review when it cannot read them.

| Setting | Default | Bounds |
|---|---|---|
| `enabled_review_categories` | `style`, `security` | one to six of `style`, `logic`, `security`, `performance`, `docs`, `tests` |
| `max_diff_lines` | 5000 | 100 to 20000 |
| `default_inference_model` | `phi-3-mini` | `phi-3-mini` or `mistral-7b` |

## 5. Troubleshooting

| You see | Cause | Fix |
|---|---|---|
| 400 `K9O_VALIDATION_ERROR` | A field is missing or out of range. The message names the field, never the value. | Fix that field. `source` is a label of 1 to 32 lowercase letters, digits or hyphens; counts are integers of 0 or more. |
| 422 `CODE_REVIEW_AGENT_DIFF_TOO_LARGE` | `diff_truncated` is over 60000 characters or over the `max_diff_lines` setting. | Truncate the diff before sending. |
| 503 `CODE_REVIEW_AGENT_SETTINGS_UNAVAILABLE` | The install settings could not be read, so no review ran. | Retry; if it persists, check the settings in the Console. |
| 422 `CODE_REVIEW_AGENT_MODEL_OUTPUT_INVALID` | The model's answer was not valid JSON or broke a rule (see the [reference](api-reference.md#5-errors)). | Send the pull request again. |
| 502 `CODE_REVIEW_AGENT_INFERENCE_FAILED` | The model call failed. | Check that the model the install setting names is available to the project, then retry. |
| 502 `CODE_REVIEW_AGENT_WRITE_FAILED` | The proposal was not accepted as pending. | Retry. |
| 502 `CODE_REVIEW_AGENT_READ_FAILED` | The `code_review_findings` read failed. | Retry; check the `documents` `read` permission. |
| 404 `CODE_REVIEW_AGENT_REVIEW_NOT_FOUND` on a review you just made | No admin has approved it yet, or it was erased. | Approve it in the Approvals queue. |
| 400 on retrigger naming `pr_id`, `source` or `repo` | The body names a different pull request than the review being retriggered. | Send the same `pr_id`, `source` and `repo`. |
| `findings` answers 200 with `review_id` `null` | The pull request has no approved review. | Approve the pending review, or check `pr_id`, `source` and `repo`. |
| 409 `CODE_REVIEW_AGENT_ERASE_QUEUED` | A project approval policy queued the delete. Nothing more was deleted. | Approve the queued deletion or lift the policy, then call again. |

Every code is in the [API reference](api-reference.md#5-errors).

## 6. What it stores and where it sends data

**Collection** (name from the manifest permissions; the agent writes only by proposal)

| Collection | Document | Fields |
|---|---|---|
| `code_review_findings` | one per review; the collection assigns the document id | `review_id`, `pr_id`, `source`, `repo`, `findings` (array of `category`, `severity`, `file`, `line`, `comment`), `overall_severity`, `approval_recommendation`, `summary`, `review_model`, `review_at` |

The agent does not store the title, description, author, commit message, file list, line counts or diff. Those fields reach the model and are not written, so no stored field names or identifies a person and the manifest declares `code_review_findings` with `no_personal_data`. The model's comments and summary are free text about code.

**Retention.** The agent sets none. A review stays until you erase its pull request (`DELETE /pull-requests/:pr_id/reviews`) or delete it in the project.

**What goes to the model.** Per review, one `k9o.ai.generate` call to the configured model through the gateway carries: pull request id, source and repo, title, author, the first 600 characters of the description, the first 300 characters of the commit message, line and file counts, the first 50 file paths, and the whole diff you sent. Source code in the diff leaves your code host and reaches the model. Temperature is 0.2 and the answer is capped at 1024 tokens.

**Hosts.** The agent opens no connection to any other host. There is nothing to allow-list.

## 7. Limits

| Limit | Value |
|---|---|
| `pr_id` | 1 to 128 characters |
| `repo` | 1 to 200 characters |
| `title` | 1 to 300 characters |
| `description` | up to 10000 characters (600 reach the model) |
| `commit_message` | up to 5000 characters (300 reach the model) |
| `author_username` | 1 to 100 characters |
| `files_changed` | up to 500 paths of 1 to 500 characters (50 reach the model) |
| `diff_truncated` | up to 60000 characters and up to `max_diff_lines` lines (5000 by default) |
| Findings per review | up to 30; `comment` up to 400 characters; `summary` up to 800 characters |
| `GET /findings` `limit` | 1 to 500, default 50 |
| Reviews read to find the latest | up to 100 per pull request |
| Erase | up to 5000 records per call (pages of 100, 50 rounds); call again to continue |
| Rate limit, timeout | The agent sets none. |

## 8. Placeholders

| Placeholder | Meaning |
|---|---|
| `<gateway-url>` | The base address of your project's gateway. |
| `<project-slug>` | Your project's slug. |
| `<operator-token>` | An operator access token for the role in [Requirements](#3-requirements). Read it from the environment, never write it into a file. It is the access token from a Console sign-in or from CLI device login. A personal access token is refused. |

The snippets read these environment variables:

| Variable | Value |
|---|---|
| `K9O_GATEWAY_URL` | `<gateway-url>` |
| `K9O_PROJECT_SLUG` | `<project-slug>` |
| `K9O_OPERATOR_TOKEN` | The operator token. |

## 9. Where to go next

- [Usage guide](usage-guide.md): first review, approval, reading results, reviewing again, erasure.
- [API reference](api-reference.md): every route, collection, setting and error.
