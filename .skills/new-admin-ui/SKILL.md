---
name: new-admin-ui
description: Work on or review the Discourse admin overhaul, its YAML feature map, feature tabs, setting placement, admin browsing history, favorites, parity tests and admin_new_navigation rollout across PRs 47934, 48153 and 48121. Use discourse-admin-ui for the existing admin outside this project.
---

# New Discourse admin UI

**Work on [the spike #47934](https://github.com/discourse/discourse/pull/47934) unless the collaborators explicitly request another branch.** The spike is the intended experience once rollout is complete. Its lack of an `admin_new_navigation` check is intentional. Keep the normal staff, admin and Guardian checks.

## Choose the right baseline

| PR and branch | Role |
| --- | --- |
| [#47934](https://github.com/discourse/discourse/pull/47934) · `dev/admin-ui-exploration` | Default development target. Implement the finished experience here, including plugin support and old links. |
| [#48121](https://github.com/discourse/discourse/pull/48121) · `dev/admin-characterization` | First to land. Tests describe the admin on main. Use their `parity: <id>` comments to find capabilities to preserve. Keep application changes out. |
| [#48153](https://github.com/discourse/discourse/pull/48153) · `dev/admin-ui-for-real` | Gradually extract reviewable pieces from the spike. Characterization, behavior-preserving refactors, then the per-user upcoming change. Promotion and old-code removal come later. |

Check `git status -sb` and `git worktree list` before editing. Use the existing spike worktree. Inspect other branches read-only unless asked to work there. The plan alone does not authorize merging, pushing or rewriting any branch.

The references started from spike `9ffce587b87`, rollout `a1867bc9c6c` and characterization `31e4f7f000d`. They include later changes to Home and history on the spike. The rollout history is rewritten. Check current refs and compare each branch to its own merge base before copying behavior. These commands assume the local branches are available.

```sh
git diff --stat origin/main...HEAD -- config lib frontend/discourse/admin
git show dev/admin-ui-for-real:app/controllers/concerns/admin_navigation_preload.rb
git grep -n 'parity: extension-points.outlet.admin-api-keys' HEAD dev/admin-characterization dev/admin-ui-for-real -- frontend
```

## Design for the finished experience

- **Completeness.** Start with the task a staff member can do today. Preserve permissions, links, filters, plugin integrations and less obvious actions unless the team explicitly changes them. A matching test ID helps locate behavior. Read the assertions and check gaps.
- **Consistency.** Keep people inside the feature. Prefer a declarative form, reuse shared components for tools and keep lists, details, errors and saves predictable. Lead with the working list when there is one. Keep Advanced last.
- **Coherence.** Explain a feature through one map. Use it for discovery, tabs, breadcrumbs and search. Give each visible setting one home. Keep plugin declarations with their owner. Prefer data that another client could render. Custom tools still need their behavior described by tests.

### Invariants

Keep these true in every change to the map, a feature or a plugin's declarations. If a request needs to break one, raise it with the team first.

- **One hierarchy.** The sidebar's sections, the pages of cards, the breadcrumbs and All settings show the same sections, features and tabs, with the same names in the same order. The sidebar stops at the sections. A setting in Community › Events › Advanced on the feature's page is under Community › Events › Advanced in All settings.
- **One source for it.** Sections and features come from `adminIaOutline` in `app/lib/admin-ia-groups.js`, tabs from `admin/lib/admin-ia-registry.js`, both read from `admin_features.yml`. Change a place there. Never list sections or sort features in a view.
- **How All settings shows it.** A section is a heading that doesn't collapse, a feature a group that does, and a tab a subheading that doesn't. A feature with a single tab has no subheading, as its page shows no tabs. Only settings outside the map (No other home, Legacy) are under Other.

`admin-ia-all-settings-test.js` ("mirrors the sidebar's sections, their cards and the features' tabs") checks core's map, and `admin_everything_on_plugin_pages_spec.rb` checks the order with every bundled plugin on.

These principles come from the two supplied Meta summaries of [the design goals](https://meta.discourse.org/t/420271/99), [page types](https://meta.discourse.org/t/420271/104), [plugin ownership and native clients](https://meta.discourse.org/t/420271/186) and [the later list-first decision](https://meta.discourse.org/t/420271/264). The first summary describes #48153. Its 13 sections, 89 features, 217 tabs and roughly 130 KB registry (27 KB gzipped) are historical measurements with bundled plugins. Recheck the target before relying on them. The proposed priority order among goals was one author’s interpretation.

## Read what the task touches

IA in `admin-ia` and `adminIa` means **information architecture**. Paths in the references are repository-relative. Frontend paths beginning with `admin/`, `app/instance-initializers/`, `app/lib/`, `app/services/`, `app/static/` or `tests/` are under `frontend/discourse/`.

- [Navigation map](references/navigation-map/registry.md) for standalone pages, feature and plugin tabs, translation keys, icons, sidebar links, search and refreshing the QUnit fixture.
- [Settings](references/settings/placement.md) for assigning levels, grouping fields, toggles, All settings and Recent changes.
- [User interface](references/user-interface/pages.md) for Home's Recent, History filters, shared components, embedded tools, outlet compatibility and accessible interaction.
- [Routing](references/routing/urls.md) for feature URLs, details, deep links, redirects, filters and Back.
- [Backend](references/backend/registry-and-rollout.md) for the per-user gate, payload, permission checks, summaries and the rollout review matrix. Read this for any extraction.
- [History and favorites](references/database/history-and-favorites.md) for the `/srv/pv` beacon, detail names in `dynamic_title`, local debugging with `TRACK_REQUESTS=1`, saved URLs, seeding and migration boundaries.

## Keep these files current

When a change on the spike alters something these files describe, such as a page's structure, a route, a storage rule or a team decision, update the matching reference in the same commit. Leave out small visual and copy changes.

## Verify a change

Write a behavioral example that a reviewer can understand before reading the implementation. Prefer component tests for interaction, unit tests for map rules and RSpec for server specifics. Reserve system tests for important journeys. Use the repository's relevant authoring skills and run `bin/lint --fix` on changed files.

On the spike, test the end state. Check a direct load and an in-app visit, admin and moderator, plus disabled or missing plugins where relevant. For a rollout extraction, also prove that a user outside the rollout keeps today's experience. Surface unverified behavior and remaining differences explicitly. The existing `discourse-admin-ui` skill helps with shared primitives and the old path. The new map and feature shell supersede its classic sidebar and filtered-page recipes here.
