# **Discourse AI** Plugin

**Plugin Summary**

For more information, please see: https://meta.discourse.org/t/discourse-ai/259214?u=falco

### External bot integration

Connect an interactive bot in **Admin → Plugins → AI → Agents → Connect bot** and create an API key for it. Your service pulls events and replies as that bot:

1. Poll `POST /message-bus/:client_id/poll` subscribed to `/notification-alert/<bot_user_id>` (or `/chat/notification-alert/<bot_user_id>` for chat).
2. Read the topic with `GET /t/:topic_id.json`.
3. Check access with `GET /discourse-ai/ai-bot/check-access.json?username=:username`, which returns `{ "allowed": true }` when the user is in the agent's allowed groups. Granular keys need the `ai:check_access` scope.
4. Show typing with `POST /presence/update` (`present_channels[]=/discourse-presence/reply/:topic_id`).
5. Reply with `POST /posts.json` (`topic_id`, `raw`).

Chat channel mentions only notify bots that are members of the channel.

The agent's allowed groups and access options control who sees it in the AI conversation picker. They are not a security boundary: anyone who can mention, reply to or message the bot can reach it, so your service must check access itself if it matters.

Disconnecting the agent keeps the bot user and its API keys.

#### Posting artifacts

A bot can attach a runnable mockup to its own reply and revise it, without an admin key:

1. Add the bot user to a trusted group and select that group in `ai_artifact_authoring_allowed_groups` (empty by default; only admins can author). Check the group's membership directly, as member lists can omit bots.
2. Create a single-user granular API key for the bot with `ai:author_artifacts`, plus `topics:write` and `posts:edit` for its replies. The scope only selects routes: the bot must also be in the group and able to edit the post.
3. Reply with `POST /posts.json` and keep the returned post `id`.
4. Create the artifact with `POST /discourse-ai/artifacts.json` and `ai_artifact: { post_id, name, html, css, js }`. The response includes `id`, `version` (`0`) and a `shortcode` such as `[ai-artifact id="42"]`.
5. Add the shortcode to the reply with `PUT /posts/:id.json`.
6. To revise, `POST /discourse-ai/artifacts/:id/versions.json` with `ai_artifact: { base_version, html, css, js }`, where `base_version` is the last version you know. Omitted fields keep their latest value; an empty string clears one. Replace the shortcode in the reply with the returned one, e.g. `[ai-artifact id="42" version="1"]`; existing embeds keep showing the version they name.

`GET /discourse-ai/artifacts/:id.json` returns the latest source and `version`. A `409` means someone else added a version first: fetch the latest, reapply your change and retry with its `version`. Only the artifact's author can read or revise it here, and only while they own, can see, and can edit the source post under normal post-edit rules. If the edit window has closed, create a new reply for the next mockup. Writes are rate limited per user. Removing the bot from the group stops direct authoring immediately but leaves existing artifacts and posts unchanged.

The built-in agent update tool remains collaborative: another participant can ask a configured agent to append a version if they can see the source post in that topic. That version becomes the latest for the API too; review its source before reapplying an edit after a `409`. A revision has the audience of the artifact, not the reply that requested it: asking from a whisper does **not** make a revision to a regular post’s artifact private. To keep the work in whispers, use an artifact attached to a whisper. The tool skips artifacts on hidden posts and never brings a whisper artifact into a regular reply.

Choose authors you trust: their JavaScript runs in a sandboxed iframe, can identify signed-in viewers, and can use this artifact’s storage as the viewer. On all artifacts, including existing ones, the runtime can read only public entries and the viewer’s own entries, even when the viewer is an admin. Strict mode requires a click in normal post previews; it does not review the code or prevent it from running when someone opens the artifact directly.

Authoring does not grant public sharing rights. Normally, viewers must be able to see the source post. A public conversation share that publishes an artifact can also expose its base and numbered versions, including later revisions. By contrast, a standalone artifact share publishes a snapshot of one version; adding a revision does not update that snapshot. Neither kind of share grants edit access.

### Recovering invalid prompt turns

`Prompt` repairs role-order problems as messages are loaded or appended. The history builder discards stored system entries before trimming or formatting, including in single-message chat and topic transcripts. Only the prompt's leading system message supplies system instructions. A missing user turn gets a neutral history marker, and consecutive assistant replies keep their own attachments and provider signatures.

Tool results belong to outstanding calls in the same exchange. Parallel results may arrive in any order; a result from an earlier exchange cannot complete a new call with the same ID. Malformed historical exchanges are retained as labeled, non-executable evidence. A pending current call stays protected, even if that means the prompt cannot fit. Recovery does not retry the completion, run a tool, or create a missing result. Unknown roles and malformed content are still rejected.

Recovery warnings include the stage, message index, adjacent roles, and reason, not message bodies or tool payloads. Compression reads historical evidence without inserting separators. Replay preserves the current request by position; when no position was saved, the bot, compression, and resume code all skip recovery markers and internal budget hints.

### Admin Assistant tool loading

The Admin Assistant initially exposes website lookup, Meta search, local navigation,
Upcoming Changes, and `load_admin_tools`. Domain schemas are exposed only after the
model loads `settings`, `categories_tags`, `moderation`, or `appearance`; a request can
load several groups. Discovery returns the available tool names and their workflow
instructions. The next completion receives their schemas, without restarting the turn.
Loading tools does not execute an administrative action or bypass approval.

Loaded groups live on the conversation context. New contexts restore them from discovery
results and domain tool calls in retained history, including approval follow-ups. If
history trimming or compression removes that evidence, the model can load the group
again. Availability is rechecked against the current site, user, and plugin restrictions.
Ungrouped tools added by `admin_assistant_tools` remain immediately available for
backward compatibility; removing a tool through that modifier still excludes it from
loaded groups. Keep new built-in domain tools in `AdminAssistant::TOOL_GROUPS`.

### Workflow AI usage

The AI agent workflow action tags each LLM audit entry with its workflow ID, including
requests made by subagents and context compression. A workflow's stats panel displays the number of AI requests,
request, response, and cache tokens, and estimated USD cost for the last seven days. These
figures count requests rather than workflow executions; multiple items or tool calls can
produce multiple requests. Only retained audit logs are counted, so reducing audit-log
retention below seven days also shortens the available usage history. Older workflow runs
and other AI nodes without workflow attribution are not included. AI logs identify
existing workflows by name and link to their editor. The main AI usage report shows a
workflow breakdown below users only when attributed audit entries exist for a workflow
in the selected date, feature, and model filters. Unlike the overall report, this
breakdown cannot include audit entries after their retention window expires.

### Evals

The directory `evals` contains AI evals for the Discourse AI plugin.
You may create a local config by copying `config/eval-llms.yml` to `config/eval-llms.local.yml` and modifying the values.

To run them use:

cd evals
./run --help

```
Usage: evals/run [options]
    -e, --eval NAME                  Name of the evaluation to run
    -m, --models NAME                Models to evaluate (comma separated, defaults to all)
    -l, --list                       List eval ids
        --list-models                List configured LLMs
        --list-features              List feature keys available to evals
        --list-agents              List agent definitions under evals/agents
    -f, --feature KEY                Filter evals by feature (module_name:feature_name)
    -j, --judge NAME                 LLM config used as a judge (defaults to gpt-4o when available)
        --agent-keys KEYS          Comma-separated list of agent keys (or repeat the flag) to run sequentially
        --compare MODE               Run comparisons (MODE: agents or llms)
        --dataset PATH               Path to a CSV dataset file (requires --feature)
```

To run evals you will need to configure API keys in your environment:

OPENAI_API_KEY=your_openai_api_key
ANTHROPIC_API_KEY=your_anthropic_api_key
GEMINI_API_KEY=your_gemini_api_key

#### Custom agents for evals

Eval runs can swap the built-in agents with YAML definitions stored in
`plugins/discourse-ai/evals/agents`. Use `--list-agents` to discover available entries; the
special key `default` always refers to the built-in agent prompt. Pass `--agent-keys key1,key2`
(or repeat `--agent-keys key`) to apply them:

```
./run --eval simple_summarization --models gpt-4o-mini --agent-keys topic_summary_eval,another_prompt
```

Each agent file only needs a `system_prompt` (and optional description). When specified, that
prompt replaces the default system prompt of whichever agent the eval runner would normally use.
Pass multiple keys (including `default`) to rerun the same evals with different prompts without
restarting the CLI. Add new files under that directory to compare alternate prompts without touching
the database.

When running agent comparisons (`--compare agents`) the CLI automatically prepends the built-in
`default` agent so you can benchmark your YAML prompts against the stock behavior. Non-comparison
runs still execute only the agents you list.

#### Dataset-driven evals

Supply `--dataset path/to/file.csv` along with `--feature module:feature_name` to generate eval cases
from a CSV instead of YAML files. Each row must include `content` and `expected_output` columns; rows
are converted into individual eval ids (prefixed with the dataset filename) that reuse the selected
feature’s runner. Example:

```
./run --dataset evals/datasets/spam.csv --feature spam:inspect_posts --models gpt-4o-mini
```

#### Comparison matrix

Use the `--compare` flag to ask the CLI to judge multiple runs together:

- `--compare agents`: require a single `--models` value and at least one agent key (the
  built-in `default` agent is implicitly added). Each eval is executed for every agent; the
  judge LLM scores them side-by-side and announces the winner plus individual ratings.
- `--compare llms`: require at least two `--models` and exactly one agent (default unless you pass
  `--agent-keys custom_agent`). Every eval runs once and the judge compares the outputs from each
  LLM. Logs include the agent key (or `default`) so you can correlate recordings.

Both modes reuse the rubric declared under the eval’s `judge` block and stream the comparison summary
to STDOUT. The structured log files continue to be written for each underlying run so you can drill
into the raw outputs if the judge’s reasoning needs inspection.
