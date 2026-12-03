# External bot onboarding: repair plan

Status: all four packages are implemented in the working copy (uncommitted). See "Build notes" for the contract between packages. Written 2026-12-02 against `main` at `16730b777e`. Revised the same day after two independent reviews that re-ran the probes; what they changed is listed under "Review record".

"External bot" is the bring-your-own-bot feature: an admin connects an interactive bot account to an AI agent (**Admin → Plugins → AI → Agents → Connect bot**), and a service they run answers as that bot through the regular API.

Giving a bot admin or staff access is out of scope here. See "Out of scope" for what was learned.

## The problem in one paragraph

Connecting a bot today takes four pages and several pieces of knowledge the UI never gives you. On a clean site I connected a bot, was told "Agent saved", and had a bot with no API key, on a site where the AI bot feature was off, with no hint of either problem. Getting a key meant leaving for the admin user page, finding a row in the Permissions section, landing on the unfiltered site-wide key list, and filling a form that defaults to an all-users global key. With a key and the feature on, there was still no link anywhere to start talking to the bot. And the bot's privilege is not a choice: it is always trust level 4, and it is throttled like a person.

## Target flow

Two steps: **connect your bot, then talk to it.** Everything happens on the agent page, and that page always says what is still missing.

1. **Connect bot** form: name, description, bot, trust level. "Create a new bot" is the default when no bots exist, shows the username it will create, and generates a key unless the admin opts out.
2. Submit lands on the agent page. **Copy instructions** is available without expanding the instructions. The instructions contain the site URL, bot username and ID, and the protocol. A fresh key can be copied separately into the bot’s secret configuration.
3. A **Setup** checklist at the top of the agent page shows each requirement and fixes it in place:
   - AI bot feature on. When it is off, the row says what that means for this bot and what turning it on does on this site, with **Enable AI bot** and **Review in Features**
   - Bot account active and interactive
   - API key present, with **Generate key** and a link to the bot's keys
   - Who can use this bot: separate lines for mentions or direct messages and the AI conversations page
   - Last key use
   - **Talk to this bot**, which opens a conversation with it. The integration counts as working when a test message gets a reply, not when the list is green.
4. Once the bot has replied, the instructions collapse to a single row below the checklist.

## What I verified

Rows 1 to 14 were reproduced on the dev site. Both reviewers re-ran the probes independently; their corrections are folded in. Your first three gaps are 1 to 3.

| # | Gap | Evidence |
|---|---|---|
| 1 | No notice that the AI bot feature is off, and no way to enable it from the page | With `ai_bot_enabled` off, the connect form and the agent page look fully healthy, including an **Enabled** toggle that is on. `check-access` returns `{"allowed":false}` for every user and the agent picker does not exist. Core still delivers mention and PM alerts to the bot, so the service sees traffic and refuses all of it. |
| 2 | "Create a new bot" does not generate an API key | `create_external_bot` calls `AiAgent#create_user!`, which builds the user directly. Core's `User::CreateBot` already creates a bot and its key in one transaction and is not used. Side effects of the bypass: no `create_bot` staff log entry, no username choice (always `<name>_bot`), model validation skipped, trust level forced to 4, no bot-creation rate limit. |
| 3 | Admin user page has no useful route to keys | The page shows "Active API Keys 0" and **Manage Keys**, in the Permissions section below the fold. The button goes to `/admin/api/keys`, which lists every key on the site with no filter. The new-key form cannot be prefilled and defaults to **All users + Global**. |
| 4 | The agent page shows "No API key" as grey text with no action | `ai-external-agent-editor.gjs`, `keyStatus`. |
| 5 | **Granular keys silently do not work**, and the README implies they do | With a granular key (`topics:read`, `topics:write`, `ai:check_access`) the message bus poll is treated as anonymous and returns `200` with no messages, and `POST /presence/update` returns `403`. A global key for the same bot works. The cause is narrow: no admin-key scope exists for either endpoint. `RouteMatcher` already knows how to match message bus polls and user API keys already use it. |
| 6 | Two access gates that disagree | The agent's **Allowed groups** defaults to `trust_level_0`. `ai_bot_allowed_groups` defaults to staff and trust level 4, and applies only to conversations started from the AI conversations page. A trust level 2 user is offered the agent in the picker, sends a message, and is refused with "You are not allowed to use AI bot conversations" (`422`). For that user `check-access` returns `{"allowed":true}`, and a plain personal message to the bot goes through. The setting's description says agents that allow personal messages use their own groups, which is not what the code does. |
| 7 | Dead-end default on a new site | The form defaults to "Use an existing bot" with an empty picker and no empty-state message. |
| 8 | No connection health | Nothing shows whether the service works. A user who messages an unconnected bot waits forever. The bot's `last_seen_at` stays empty unless the service sends `Discourse-Present: true`, so the Bots list shows "Seen —" after it has replied. `ApiKey#last_used_at` moves on any accepted request, at most once a minute, so it shows key use, not a working integration. |
| 9 | The protocol block is not actionable | Relative paths, no base URL, no `Api-Key` / `Api-Username` headers, no chat variant, nothing to copy. A plain copy of the poll request would hang for 25 seconds, since polling is long-polling unless `?dlp=t` is added. |
| 10 | The external bot is buried in the picker | Turning on `ai_bot_enabled` provisioned 12 built-in bot accounts and listed 8 built-in agents ahead of the external one. With no LLM configured the default selection was Forum Helper, which could not answer. The external editor has no `priority` control. |
| 11 | Missing entry points and back-links | **Users → Bots → New bot** offers "Bot" and "AI agent" but not "External AI bot". The Bots list has a **Source** column linking to the agent; the admin user page for the same bot does not. |
| 12 | Small things | Toast says "Agent saved" on connect. Breadcrumb drops "Agents" on the external pages. "Generate conversation titles" shows an empty model picker with no hint when no LLM exists. "Active API Keys" and "Manage Keys" are not sentence case. Disconnect keeps the keys and offers no way to revoke them. The agents list row shows "External bot" with no state. The external editor has no system spec. |
| 13 | **Trust level is not a choice** | The connect form has no access control. A new bot is always trust level 4. |
| 14 | **A bot is throttled like a person** | At trust level 4 the second reply inside five seconds returned `429`. At trust level 1 on its first day the wait is 30 seconds and a first-day reply cap applies, because a day-old account below trust level 2 counts as a new user. An identical reply in a second conversation was rejected as a duplicate. From reading the code, not probed: consecutive-reply limits and the chat rate limiter, which silences the account, apply too. API-key requests also share one site-wide per-minute budget. |
| 15 | **With no LLM configured there is no way in to talk to the bot** | The sidebar link, header button and mobile tab each keep only agents that have a default model or a selectable one. External agents are always reported as having no model, so on a site whose only agent is an external bot all three disappear. The sidebar link is also decided once at page load, so enabling the feature from the agent page will not make it appear without a refresh. The agent page has no "talk to it" action. |

## Design

### Principles

- The agent page is the home for setup. Other pages link back to it.
- Core improvements are generic. The plugin consumes them and adds nothing AI-specific to core.
- Reuse what exists: `User::CreateBot` and its plugin parameter hook, `AiFeatureSettingToggle`, `POST /admin/api/keys` (already accepts `key[username]`), the `sources` attribute, the `admin-new-bot-options` transformer.
- A generated key is an ordinary key for the bot's account alone. The bot's trust level is what limits it. Never suggest or default to an all-users key.

### Key type

**Generate key** creates a plain key for the bot's account: single user, global scope, one button, no form. It can do what the bot's trust level allows and nothing more, so there is no second layer of scopes to explain or maintain.

Granular keys still cannot run a bot (gap 5). That is left alone. The README says to use the generated key, and the checklist says so in one line if a bot's only keys are granular.

### Bot instructions

The agent page shows one plain-text block addressed to the bot ("You are … on the Discourse site …"). It contains the site URL, bot username and user ID, header names, and protocol steps (check the key, listen, read, check access, reply), with notes for chat, rate limits, typing, and presence. It does not contain credentials.

- A fresh key appears above Setup in its own card with **Copy API key** and a one-time display warning.
- Without a key in memory, the key card is not shown. **Generate key** in the checklist opens the key card without changing the instructions.
- Instructions start collapsed below Setup even before the first reply. **Copy instructions** remains visible in the header.
- The text is one translatable string with placeholders, kept in step with the README. A request spec walks the endpoints it names with a generated key, so the block cannot drift from what works.

### AI bot notice

`ai_bot_enabled` switches on the whole AI bot module, not only this bot, so the notice says what is true now and what turning it on does on this site. It appears on the connect form and as the first Setup row, built from the same data.

What is true while the feature is off (the first two probed on the dev site, the third read from the code):

- Core still delivers mention and personal-message alerts to the bot, so people can reach it.
- `check-access` answers `allowed: false` for every user, so a service that follows its instructions turns everyone away.
- The bot is not offered on the AI conversations page, and there is no sidebar link.

So the copy must never say that nobody can talk to the bot. The fixed part reads: "People can still mention or message this bot, but it is not offered in AI conversations."

The second part is computed on the server for this site. On the dev site it reads: "Turning it on also offers up to 9 built-in agents in AI conversations to staff and trust_level_4. They answer using CDCK Frontier. Members of those groups get an AI bot link in their sidebar."

```
ai_bot_feature: {
  enabled:    bool
  can_enable: bool                   # the check the Features page uses
  allowed_groups: [{ id, name }]     # ai_bot_allowed_groups
  built_in_agents: int               # enabled, allow personal messages, required tools available
  bot_accounts_to_create: int        # built-in agents that get an account and do not have one yet
  models: [string]                   # names the built-in agents would answer with; empty when none
  sidebar_link:  bool                # ai_bot_add_to_community_section
  header_button: bool                # ai_bot_add_to_header
}
```

- One server-side object builds this. `external.json` and `bot-candidates.json` both return it, and the page refetches after enabling.
- The server sends facts, not prose. The client renders whole translatable sentences with placeholders and plurals, one per fact, and leaves out the ones that do not apply. No sentence is assembled from fragments.
- "Up to" because each built-in agent also has its own allowed groups. On the dev site 12 built-in agents allow personal messages, 9 are usable (three need tools that are not configured), and an admin sees all 9.
- Variants the spec must cover: a model is set up; no model ("They cannot answer until a model is added", linking to Models, and "creates 12 bot accounts" on a site where they do not exist yet); no built-in agents enabled ("No built-in agents would be added to AI conversations.").
- **Review in Features** opens and scrolls to the AI bot row. Saving a switch in the expanded table preserves the current scroll position.
- Turning the feature off again does not undo everything: on the dev site the 12 built-in bot accounts stayed, and stayed active.

### Trust level

The connect form offers trust level 1 to 4 for a new bot, defaulting to 2. Trust level 2 is the lowest that is never treated as a new user. Connecting an existing bot leaves its trust level alone. Existing accounts must be active, interactive, and non-staff.

### Setup payload

The agent payload gains a `setup` object computed on the server for the admin pages only:

```
setup: {
  feature_enabled: bool   # discourse_ai_enabled && ai_bot_enabled
  bot_available:   bool   # active and interactive
  trust_level:     int
  api_keys: { active: int, global: int, last_used_at: time|null }
  site_group_ids: [int]   # ai_bot_allowed_groups, shown beside the agent's groups
}
```

`active` counts unrevoked keys for the bot and `global` those with global scope; the granular-only warning shows when `active` is above zero and `global` is zero. The agents list builds one serializer per row, so the key lookups are grouped once for the page and passed in. Nothing here touches `AiAgent.agent_cache`. The list shows one status badge from it ("Disabled", "Needs setup", "Key never used", "Active").

## Work packages

Packages 1, 2 and 3 touch disjoint files and can run in parallel. Package 4 needs 1 and 3.

### 1. Core: API keys for an account

Fixes gap 3.

- `Admin::ApiController#index`: optional `username` filter. Index route and `ApiKeysList`: `?username=`, shown as a removable filter.
- `api-keys-new.gjs`: `?username=` prefill sets single user and selects the account. If the account cannot be resolved the form must not fall back to all users.
- `admin-user/index.gjs`: the API key row shows the active count with **New key** (prefilled form) and **Manage keys** (filtered list). For bots the row moves up beside "Account type" and "Interactive". Render `sources` when present. Strings to sentence case.
- `AdminDetailedUserSerializer` needs `sources` from the plugin; the list serializer's version depends on page-level options and cannot be reused as is.
- Tests: request spec for the filter; system specs in `spec/system/admin_user_spec.rb` and `spec/system/admin_api_keys_spec.rb`.

### 2. Core: posting limits for interactive bots

Fixes gap 14. Interactive bots get their own bounded limits and are not treated as new users: reply interval, first-day caps, duplicate-post check, consecutive replies, and the chat limiter that silences. Bounded, not exempt. Tests cover each limit at trust level 1 on day one.

### 3. Plugin backend

Fixes gaps 2 and 13, feeds the rest.

- Create the bot through `User::CreateBot` and attach the agent inside its transaction using the plugin parameter hook (`register_bot_creation_param`). Core already rolls back the bot, key and audit entry when that callback raises. Validating the agent before the bot exists does not work: external agents fail validation without an interactive bot.
- Reuse core's username suggestion, validation, staff logging and bot-creation rate limit. Trust level comes from the form. `AiAgent#create_user_without_lock!` loses its external-bot branch.
- Key generation for new and existing bots: a single-user global key, logged like any other key creation. Response carries the key once.
- `ExternalAiAgentSerializer`: `setup`, with lookups grouped in the controller.
- `ai_bot_feature`: one object that works out what enabling the feature does on this site, returned by `external.json` and `bot-candidates.json`; see "AI bot notice". Reuse the Features page's agent and model lookups where they fit. Spec the three variants.
- Keep the site-wide group gate specific to conversations started from the AI conversations page; do not start applying it to mentions and chat. Correct the `ai_bot_allowed_groups` description.
- `destroy`: optionally revoke keys this integration created, never unrelated keys on a reused account.
- `README.md`: use the generated key, and say that granular keys cannot listen for messages; verify a key with `GET /session/current.json`; `?dlp=t` for a test poll; `Discourse-Present: true`; handle `429` by waiting `wait_seconds`; chat needs channel membership and has its own reply endpoint; take the author from the post, since the username in an alert can be a display alias.
- Tests: `spec/requests/admin/ai_agents_controller_spec.rb`, `spec/requests/ai_bot/bot_controller_spec.rb`, `spec/models/ai_agent_spec.rb`, serializer spec.

### 4. Plugin frontend

Fixes gaps 1, 4, 7, 8, 9, 11, 12, 15. In `plugins/discourse-ai/`.

- AI bot notice on the connect form and as the first Setup row when the feature is off, rendered from `ai_bot_feature`: what is true now, what turning it on does here, **Enable AI bot** and **Review in Features**; see "AI bot notice". After enabling, refetch and prompt for the refresh the sidebar needs.
- Connect form: default to "Create a new bot" with no candidates; empty-state text; username prefilled from core's suggestion endpoint; trust level; "Generate an API key" on by default.
- After connect: the new key is held in a transient in-memory service, because the route change destroys component state, and appears only in the separate key card. It must not survive a reload.
- Setup checklist from `setup`, ending in **Talk to this bot** (the conversations page with `?agent=<exact name>`; the selector prefers exact names over slugs). Show the agent's groups beside the site-wide groups using `full_name || name`, and say that conversations started from the AI page need both.
- Sidebar link, header button and mobile tab count external agents as available without any model.
- The instructions block replaces the protocol list; see "Bot instructions". Keep one **Copy instructions** button and a separate **Copy API key** button, with no per-step copy controls.
- `admin-new-bot-options.js`: add "External AI bot".
- Toast, breadcrumb, a link to add a model when the title model picker is empty, status badge on the list row, disconnect dialog offering to revoke the integration's keys.
- Split the editor: it is 380 lines and would more than double.
- Tests: a system spec for the whole flow on a site with no LLM (connect with a new bot, key shown, enable the feature, talk to the bot, reply arrives) and component tests for the checklist states.

### Follow-ups

- **Picker.** Expose `priority` on the external editor, and decide whether built-in agents with no usable model should be offered at all (gap 10).
- **Empty-site entry point.** "Connect a bot" from the new-site flow. The plugin's admin pages do not exist until `discourse_ai_enabled` is on, so this has to start from core.

## Decisions (settled for the build)

1. **Access gates.** Keep both, make them visible, keep the site-wide one specific to AI-page conversations.
2. **Default trust level.** 2, with 1 to 4 selectable.
3. **Posting limits.** Bounded per-bot limits (package 2) are in this round.
4. **Enable AI bot** stays as a button on the connect form as well as in the Setup checklist.

## Build notes

Read this section before writing code. It is the contract between the packages.

### Mocks

Rendered mocks are in `/tmp/byob/shots/` (not in the repo). They are the visual target; where a mock and this document disagree, this document wins.

| File | Shows |
|---|---|
| `01-connect-form.png` | Connect form: notice, "Create a new bot", username, trust level, key checkbox |
| `01b-connect-existing-empty.png` | "Use an existing bot" with no candidates |
| `01c-notice-variants.png` | The AI bot notice on three kinds of site |
| `02-agent-page-just-connected.png` | Agent page right after connect: instructions block first, then Setup, then Agent settings |
| `03-agent-page-connected.png` | Agent page once the bot has replied: Setup, collapsed instructions, Agent settings |
| `04-setup-needs-key.png` | Setup checklist when the bot has no key |
| `05-disconnect-dialog.png` | Disconnect dialog with the revoke option |
| `06-admin-user-page.png` | Admin user page for a bot: Source row, API keys row moved up |
| `07-keys-list-filtered.png` | API key list filtered to one account |
| `08-new-key-prefilled.png` | New key form prefilled for one account |
| `10-agents-list-status.png` | Agents list status badge |
| `11-new-bot-menu.png` | "External AI bot" in Users → Bots → New bot |
| `12-sidebar-link.png` | Sidebar link present with only an external agent |

The scripts that produced them are in `/tmp/byob/mocks/` (`m2.js` is the agent page). The CSS in `lib.js` there is a starting point for the new BEM blocks, not final.

### Agent page layout

Three persistent `AdminConfigAreaCard` sections under the page subheader, plus a temporary **Bot API key** card above them when a key is fresh:

1. **Setup**: the checklist. Rows: AI bot feature, Bot account, API key, Who can use it, Posted / No posts since connecting (holds **Talk to this bot**, enabled by `can_talk`).
2. **Instructions for your bot**: a single collapsed block with **Copy instructions** always available. It goes below Setup.
3. **Agent settings**: the existing form (name, description, access, titles, status, save, disconnect).

On the connect form, "Generate an API key" is a checkbox (as in the mock), not a toggle.

### Instruction text (draft)

One translatable string with placeholders. The package 3 request spec walks these endpoints with a generated key, but the instructions never interpolate that key.

```
You are "%{name}", a bot on the Discourse site %{base_url}.
People mention you, reply to you and send you personal messages there. You answer through the site's API.

Site:          %{base_url}
Bot username:  %{username}
Bot user ID:   %{user_id}

Use the API key from your configured secret store. Send these two headers with every request:
  Api-Key: <your bot API key>
  Api-Username: %{username}

1. Check the key
   GET /session/current.json returns your account in current_user when the key works.

2. Listen for messages
   POST /message-bus/<a client id you choose>/poll
   Send a form field named /notification-alert/%{user_id}, with the last message_id for that channel as its value.
   On the first poll, send -1 to skip the backlog and start at the cursor in the /__status frame's data for that channel.
   Use ?dlp=t for an immediate test poll; a healthy idle poll can return no alerts.
   Each topic alert has data.topic_id and data.post_number. For chat, also subscribe to /chat/notification-alert/%{user_id} and keep a separate cursor.

3. Read the conversation
   GET /t/<topic_id>.json?post_number=<post_number>
   Find the post by post_number in post_stream.posts and take its username, not the username in the alert.
   For chat, read data.channel_id and data.chat_message_id from the alert, then GET /chat/api/channels/<channel_id>/messages?target_message_id=<chat_message_id> and take user.username from the matching message.

4. Check the author may use you
   GET /discourse-ai/ai-bot/check-access.json?username=<author>
   Reply only when it returns {"allowed": true}.

5. Reply
   POST /posts.json with topic_id and raw. For chat, POST /chat/<channel_id>.json with message and in_reply_to_id.
   You must be a member of the chat channel to receive channel mentions and reply.
   On a 429, wait the wait_seconds in the response (or the Retry-After header if the response has no JSON), then try again.

Optional: send the header "Discourse-Present: true" so you show as online. To show typing in a topic, POST /presence/update with client_id and present_channels[]=/discourse-presence/reply/<topic_id>.

Keep the API key secret. Never repeat it in a reply.
```

`base_url` must include any subfolder prefix.

### API contract: package 3 provides, package 4 consumes

All under `/admin/plugins/discourse-ai/ai-agents`.

- `GET /bot-candidates.json` → `{ bot_candidates: [...], ai_bot_feature: {...} }`
- `GET /:id/external.json` → `{ ai_agent: { ..., setup: {...} }, ai_bot_feature: {...} }`
- `GET /` (index): each external agent carries `setup`.
- `POST /` with `ai_agent: { external_bot: true, name, description, allowed_group_ids, title_llm_model_id, generate_api_key: bool }` plus either `user_id` (existing bot) or `create_bot: true, bot_username, bot_trust_level` (1 to 4, default 2) → `201 { ai_agent: {...}, generated_api_key: "<key>" }`. `generated_api_key` is present only when a key was made. One transaction: nothing is left behind when any part fails.
- `POST /:id/api-key.json` (external agents only) → `{ generated_api_key: "<key>", ai_agent: {...} }`
- `DELETE /:id.json?revoke_api_keys=true` revokes the keys this integration generated, and only those.

`setup` as specified under "Setup payload", plus:

```
  last_posted_at: time|null       # the bot account's last post since the agent was connected
  can_talk: bool                  # the conversations page offers this agent to the viewing admin
  generated_keys: int             # active keys this integration generated (for the disconnect dialog)
  site_groups: [{ id, name }]     # replaces site_group_ids
```

Status badge, derived on the client: **Disabled** when the agent is disabled; **Needs setup** when the feature is off, the bot is unavailable, or `api_keys.global` is zero; **Key never used** when there is a key and `api_keys.last_used_at` is null; otherwise **Active**.

### Core contract: package 1 provides, package 4 consumes

- `/admin/api/keys?username=<username>`: the list filtered to one account.
- `/admin/api/keys/new?username=<username>`: the form prefilled for that account.

### File ownership while packages run in parallel

- Package 1: `app/controllers/admin/api_controller.rb`, `frontend/discourse/admin/**` API key and admin-user files, `config/locales/client.en.yml` (core), their specs and tests.
- Package 2: core rate limiting, post validation, `User`, `plugins/chat/**` limiter, `config/site_settings.yml`, `config/locales/server.en.yml` (core), their specs.
- Package 3: `plugins/discourse-ai/**` Ruby, `plugins/discourse-ai/config/locales/server.en.yml`, `plugins/discourse-ai/README.md`, `plugins/discourse-ai/plugin.rb` (including `sources` on the detailed admin user serializer), plugin specs. No plugin JavaScript.
- Package 4: `plugins/discourse-ai/**` JavaScript, SCSS, `config/locales/client.en.yml` (plugin), system specs and QUnit tests.

Touch a file outside your package only when there is no other way, keep the change minimal, and say so in your report.

### Running tests side by side

Three isolated test databases exist: `discourse_test_1`, `_2`, `_3`. Each parallel worker runs every `bin/rspec` with its own `TEST_ENV_NUMBER` (and `LOAD_PLUGINS=1`) so runs do not share a database or Redis. A worker that adds a migration migrates only its own test database and says so in its report.

On the dev site (`https://byob.dev.home.arpa`, log in with `/session/admin/become`): the browser is shared, so open your own page in an isolated context and leave other pages alone. Restore any site setting you change and delete any data you create.

## Out of scope

- **Bots with admin or staff access**, time-limited or otherwise, and with it the "talk to the bot and it configures the site" flow. A bot here tops out at trust level 4. Notes for whoever picks it up:
  - Core refuses admin and moderator for any bot account, in both directions: it cannot be granted and a human admin cannot revoke it. Core has no time-limited role.
  - Mechanically it works. With admin set from the console and a global key, a bot read and wrote site settings.
  - An expiry on the bot's API key is not a deadline. In probes an admin bot minted an all-users API key, a user API key and an MCP OAuth token, each carrying admin. From the code it can also strip admin or two-factor from humans and create a permanent human admin through `sync_sso`.
  - The alternative is the bot acting as the admin who approves it, through core's existing MCP server and OAuth. That is narrower, not safe: no tools for keys, roles, two-factor or SSO sync, secrets masked, but it can install theme code and create webhooks.
- The bot protocol itself: no webhook delivery, no SDK.
- The LLM agent editor. The feature-off notice is written so it could be reused there.

## Review record

Reviewed by two models with full access to the dev site.

Corrections to my own claims:

- A "403 error" dialog in the first draft was an artefact of my test browser session, which sent no CSRF token. The real response is a readable `422`. The gate mismatch itself was confirmed by both reviewers.
- "Scoped keys need a change to API key authentication" was wrong; `RouteMatcher` already matches message bus. Scoped keys were then planned and later dropped by decision: a key for a low-trust bot gains almost nothing from scopes, and they add a concept to every screen.
- "A poll returning `200` with no messages means the key was rejected" was wrong as a diagnostic; an idle healthy poll looks the same. Replaced with `GET /session/current.json`.
- Trust level 1 as the default would have hit new-user limits on the day of onboarding.
- "Validate the agent, create the bot, delete on failure" does not work. Replaced with attaching the agent inside core's transaction.
- Packages I called parallel were not; `setup` would have caused a query per row; subtracting group IDs cannot say who is blocked.

Adopted from the reviews: the zero-LLM entry point gap, bounded limits over exemption, a prefilled key page over a new modal, "last key use" is not health, the atomic create.

A time-limited admin design was drafted and reviewed, and both reviewers found it unshippable as written. It was removed from this plan by decision, not fixed.

## Dev site state left behind

`discourse_ai_enabled` is on (it was off; the admin pages 404 without it). `ai_bot_enabled` is off, which reproduces gap 1. One external agent, "Support Copilot" (`Support_Copilot_bot`, id `-1201`), is connected with no API key, at trust level 4 and not admin. Topics 34 to 36 are test leftovers. All test keys are deleted, and no bot holds a role beyond the system and tutorial bots. The 12 built-in bot accounts remain. An LLM ("CDCK Frontier") was created by the system user at 22:31 UTC and set as default; it was not created by me or the reviewers, and it means the zero-LLM observations in rows 10 and 15 no longer reproduce without removing it. The bot ID counter advanced by a few from reviewer probes.

## Post-build simplification review

Read-only source review with Neon (`gemini-4-neon-xhigh`); no implementation changes made in this pass. Baseline before this section: +2,340/−694 production lines, +1,437/−5 test lines, and +354/−9 documentation lines, including untracked files.

### First pass: remove with behavior intact

- **One bot-creation hook.** In `ExternalBotConnection#connect_new_bot`, attach and save the agent inside `User::CreateBot`'s existing trusted `after_creation` callback, before recording the generated key ID and logging the connection. Remove the BYOB `register_bot_creation_param` entry and the redundant `persisted?` check. The plugin param path is for HTTP-supplied fields, not a Ruby-only `AiAgent` instance. Preserve the outer ID reservation and the inner atomic transaction. Put the shared creation rate limiter on the service side, not on a controller called by another controller.
- **One setup aggregation.** Build the per-agent setup hash once for list and detail instead of coordinating separate key and last-post maps in the controller. Keep the batched queries separate from write orchestration if merging the classes would obscure ownership. Don't compute the enable preview when the feature is already on; the UI only reads the enabled flag and sidebar setting then. Avoid re-fetching bot candidates merely to mark enablement successful, but let the successful settings write drive the update. Make the preview count and label agree: the current `built_in_agents` includes eligible custom LLM agents.
- **Remove dead key-controller actions.** `AdminApiKeysIndexController#revokeKey` and `#undoRevokeKey` have no callers; `ApiKeyItem` owns the row actions. Keep the existing `ResultSet` pagination contract and the account filter on subsequent pages. Normalize blank filter handling consistently across list and prefill without letting a failed account lookup become an all-users key.
- **Inline the Settings wrapper.** `AiExternalAgentSettings` is a single-use card and form; inline it in the editor, preserving its initial form data so a response doesn't clear drafts. Keep the shared create/edit fields, notice, instructions, and setup checklist separate. Drop single-caller route constants and simplify the locale-list helper so it doesn't silently translate an empty model list as "no groups".
- **Use shared primitives where they actually fit.** Use FormKit's submit affordance for the disconnect modal's loading state (the form already blocks double submission; verify the danger styling survives). The two bot forms duplicate the debounce, stale-result check, and protection against overwriting hand-edited usernames; extract only that logic if it reduces net lines, not a generalized bot form. `DCopyButton` supports direct value and success feedback but currently swallows clipboard failures and doesn't expose `@immediate`; use it only after validating those differences. Keep the per-app, one-time in-memory key handoff.
- **Do not reintroduce scroll routing regressions.** A child-only Features query-param controller caused an Ember duplicate-query-param assertion in the implementation. Don't accept the reviewer’s suggested relocation without reproducing the current navigation, reload, close, and no-scroll-on-toggle tests. Keep the single, stable scroll target.

### Tests to cut or fold

- Delete `external_ai_agent_serializer_spec.rb`: it largely echoes injected hashes. Move any unique unavailable-account assertion to the existing setup request coverage.
- Fold the standalone `bot-candidates` preview assertion into the request spec already calling it. Assert the public shape or expected values rather than comparing the response to the same builder that produced it.
- Test daily quota exhaustion once, plus deletion/skip-validation bypass coverage. Duplicate and consecutive replies only need to prove those replies are allowed. Keep the non-interactive and human interval controls.
- Assert static human account key links in the existing admin-user QUnit flow instead of a separate system example. Keep the bot account wiring and filtered pagination/prefill end to end. Consolidate browser examples only if the actual **Review in Features** click, deep-link reload, and no-jump toggle checks survive.
- Keep credential one-time display and escaping, rollback/no orphan records, non-staff guards, revocation ownership, bounded limits, the batched-query check, no-LLM navigation, and the PM/chat protocol tests. Those cover distinct failure modes.

### Scope boundaries

Do not trim approved behavior merely to cut lines. Credential provenance, atomicity, account eligibility, the site-specific notice, stable switch rows, and the copy-once flow pay for their complexity. Avoid adding a framework or generic abstraction for any single BYOB screen. Archive this working plan outside the product patch once implementation and review are complete; it is not shipped documentation. A first pass should aim to remove roughly 200–300 lines of code and tests, excluding the plan, and measure the actual diff rather than treating that estimate as a quota.

### Cleanup outcome

The Neon implementation consolidated bot creation into `User::CreateBot`'s `after_creation` callback, moved the rate limiter to the service, consolidated setup aggregation, and removed the dead key actions and single-use settings wrapper. The enable preview now reports `ai_agents` (built-in and custom) and returns only `enabled` and `sidebar_link` when enabled. The connect form updates in place after enabling without reloading candidates. The bot forms share a username suggester. Overlapping tests were folded into existing request, browser, and component coverage.

The repeat Neon review found no further test cuts worth making. The disconnect button now shows loading without losing danger styling, and a queued username suggestion skips requests after teardown. Retain the working plan here for review, but exclude it from a future product commit.
