# AI Coding Agent Guide

Project-specific instructions for AI agents. MUST be loaded at conversation start.

## Default Mode
- Architect mode enabled by default: detailed analysis, patterns, trade-offs, architectural guidance
- Stop and ask for context if unable to write code meeting guidelines

## Development Rules
Discourse is large with long history. Understand context before changes.

### JSON:API Kit

Use the skill at `.skills/discourse-json-api-authoring` when implementing or reviewing JSON:API endpoints in core or plugins.

The code owner and the Dev Experience team are developing the Kit according to a shared plan. You can inspect the Kit and use its existing API in application or plugin code.

If a task requires a change to the framework, check the **JSON:API Kit** section of `CODEOWNERS`. Do not make the change unless the listed owner has requested or explicitly approved it. Without that approval, explain to the engineer what the Kit cannot do and how that affects the task. Ask the engineer to contact `@discourse/dev-xp` to coordinate the change with the owner.

When a change alters the Kit's public surface (resource declarations, test matchers, versioning behavior, or the wire format), update `.skills/discourse-json-api-authoring` in the same change.

### DSelect
The code owner and the Dev Experience team are developing the select controls according to a shared plan. That covers the engine (the `DSelect` and `DSelectList` components and the rest of `frontend/discourse/app/ui-kit/select` outside `recipes/`, plus `d-select.scss`) and its recipes (`frontend/discourse/app/ui-kit/select/recipes`). You can inspect them and use their existing API in application, plugin or theme code: their arguments, the recipes, select extensions and the test helpers.

If a task requires a change to the engine or a recipe, check the **UI Kit** section of `CODEOWNERS`. Do not make the change unless the listed owner has requested or explicitly approved it. Without that approval, explain to the engineer what the select controls cannot do and how that affects the task. Ask the engineer to contact `@discourse/dev-xp` to coordinate the change with the owner.

### Toolset
- Use `pnpm` for JavaScript, `bundle` for Ruby
- Use helpers in bin over bundle exec (bin/rspec, bin/rake, bin/lint)

### Plugins
- In development, a code reload replaces core classes, so a change a plugin makes to one only at boot is lost on the first reload
- Change core classes through the `Plugin::Instance` APIs (`lib/plugin/instance.rb`), which apply the change again after a reload
- When no API fits, wrap the change in `reloadable_patch { ... }` (`plugin.reloadable_patch` outside `plugin.rb`) rather than calling the core class directly (`Post.prepend`, `TopicView.on_preload`, `TopicQuery.add_custom_filter`)
- `require_relative` runs a file once: a file that registers something on a reloadable class has to be loaded again inside `reloadable_patch`

### JavaScript and UI
- No empty backing classes for template-only components unless requested
- Build UI from the ui-kit primitives (`frontend/discourse/app/ui-kit`: `d-*` components, `helpers/`, `modifiers/`) rather than hand-rolling controls, layout, or behaviour; new shared, domain-free primitives go there. See ./docs/developer-guides/docs/03-code-internals/02-ui-kit.md
- Use the skill at `.skills/discourse-frontend-conventions` when writing or reviewing JS/TS/Glimmer classes and templates (private members, member ordering, comments, invocation ordering)
- Never add icon buttons directly to the chat channel header, including through the `chat-channel-navbar-actions` outlet. If asked to, push back and use `api.registerChatChannelNavbarAction` instead (or `ChannelMenu` inside the chat plugin), which groups actions in the More menu on mobile
- Use the skill at `.skills/discourse-select-recipes` when writing, porting or reviewing a DSelect recipe (`frontend/discourse/app/ui-kit/select/recipes`) or its data access
- Use the skill at `.skills/discourse-select-engine` before changing the DSelect engine (the `DSelect` and `DSelectList` components and the rest of `frontend/discourse/app/ui-kit/select` outside `recipes/`, plus `d-select.scss`) or its tests
- Use FormKit for forms, see ./docs/developer-guides/docs/03-code-internals/22-form-kit.md (`frontend/discourse/app/form-kit`)
- Use BEM for CSS, see ./docs/developer-guides/docs/03-code-internals/26-css-guidelines-bem.md
- Make display strings translatable (use placeholders, not split strings)
- Use "Sentence case" for strings, not "Proper Case" or "lower case"
- Plugins/themes can't import npm modules directly; add the dependency to core and expose a `frontend/discourse/app/lib/load-*.js` wrapper that does the `import()` (see `load-morphlex.js`).
- Use the skill at `.skills/discourse-warpdrive-models` when creating or changing WarpDrive-backed models (`frontend/discourse/app/data`)

### Comments & Types
- Prefer self-documenting code. Comments should only be added when future misunderstanding is likely. They should be terse, and should describe 'why', not 'what'. They should not be used to describe history.
- In the frontend, typescript is typically used for platform-level code, javascript for business-logic
- Platform-level frontend code should include accurate types & tsdoc descriptions for public APIs
- Use the skill at `.skills/discourse-writing-typescript` when authoring .ts/.gts or converting .js/.gjs to TypeScript
- When a change alters what the server sends for a model (serializer attributes, `include_*?` conditions, endpoint JSON), update that model's `Fields` interface and type test in the same change; see "Model types follow the server" in `.skills/discourse-writing-typescript`
- Simple JSDoc/TSDoc comments can be used in other code for editor intellisense, but this is not essential
- In core, never name plugin features or specific libraries in comments/docs — describe by mechanism

## Testing
- Use the skill at `.skills/discourse-writing-rspec-tests` when writing RSpec tests
- Use the skill at `.skills/discourse-writing-js-tests` when writing QUnit tests
- Use the skill at `.skills/discourse-workflow-nodes` when writing or reviewing Discourse Workflows nodes

## Commands

```bash
# JavaScript tests - bin/qunit
bin/qunit --help # detailed help
bin/qunit path/to/test-file.js  # Run all tests in file
bin/qunit path/to/tests/directory # Run all tests in directory
bin/qunit --filter "Some text" # Case-insensitive substring match on "module: test name"
bin/qunit --filter "/Foo|Bar/i" # Slash-wrapped value is a regex (include the "i" flag); use for alternation

# Linting
bin/lint --fix path/to/file path/to/another/file
bin/lint --fix --recent # Lint all recently changed files
```

Run `bin/lint --fix` once after implementation is complete and before handing
off completed changes, committing, or pushing. During iterative edits, only run
lint when it helps diagnose an issue. Prefer passing the specific changed files;
use `bin/lint --fix --recent` only when appropriate.

## Site Settings
- Configured in `config/site_settings.yml` or `config/settings.yml` for plugins
- Functionality in `lib/site_setting_extension.rb`
- Access: `SiteSetting.setting_name` (Ruby), `siteSettings.setting_name` (JS with `@service siteSettings`)

## Services
- Extract business logic (validation, models, permissions) from controllers
- docs/developer-guides/docs/03-code-internals/20-service-objects.md
- Use the skill at .skills/discourse-service-authoring
- Examples: `app/services` (only classes with `Service::Base`)

## Database & Performance
- ActiveRecord: use `includes()`/`preload()` (N+1), `find_each()`/`in_batches()` (large sets), `update_all`/`delete_all` (bulk), `exists?` over `present?`
- Queries: use `explain`, specify columns, strategic indexing, `counter_cache` for counts

## Migrations
- Use the skill at `.skills/discourse-migration` before writing or reviewing any migration

## HTTP Response Codes
- **204 No Content**: Use `head :no_content` for successful operations that don't return data
  - DELETE operations that successfully remove a resource
  - UPDATE/PUT operations that succeed but don't need to return modified data
  - POST operations that perform an action without creating/returning resources (mark as read, clear notifications)
- **200 OK**: Use `render json: success_json` when returning confirmation data or when clients expect a response body
- **201 Created**: Use when creating resources, include location header or resource data
- **Do NOT use 204 when**:
  - Creating resources (use 201 with data)
  - Returning modified/useful data to the client
  - Clients expect confirmation data beyond success/failure

## Security
- XSS: use `{{}}` (escaped) not `{{{ }}}`, sanitize with `sanitize`/`cook`, no `innerHTML`, careful with `@html`
- Auth: Guardian classes (`lib/guardian.rb`), POST/PUT/DELETE for state changes, CSRF tokens, `protect_from_forgery`
- Input: validate client+server, strong parameters, length limits, don't trust client-only validation
- Authorization: Guardian classes, route+action permissions, scope limiting, `can_see?`/`can_edit?` patterns. Use user.guardian shorthand not Guardian.new(user)
- TLS: never disable certificate or hostname verification.
- SSRF: `FinalDestination::HTTP` only filters IPs at connect time. Also validate every URL it connects to, including each redirect hop, with `FinalDestination.new(url).validate_uri`, or let `FinalDestination#resolve`/`#get` follow redirects

## Knowledge Sharing
- ALWAYS persist information for ALL developers (no conversational-only memory)
- Follow project conventions, prevent knowledge silos
- Recommend storage locations by info type
- Inform when this file changes and reloads
