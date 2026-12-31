# Server behavior and the rollout boundary

## Trace the gate on #48153

The existing `admin_new_navigation` entry in `config/site_settings.yml` is experimental, hidden, client-visible and false by default. Its description lives in `config/locales/server.en.yml`. It can be enabled for selected groups. Two staff on the same site may see different admins.

- In Ruby use `UpcomingChanges.enabled_for_user?(:admin_new_navigation, current_user)` with the actual viewer. `lib/upcoming_changes.rb` handles group targeting. A raw site boolean loses that distinction.
- In Ember use `this.siteSettings.admin_new_navigation` from the site settings service. Combine it with staff eligibility where entering the admin. Keep endpoint authorization and per-action Guardian checks independent.
- On #47934 the admin route checks staff directly. Do not introduce the rollout flag there. `admin_spike_hosted` simulates hosted Manage account tabs. A feature's YAML `upcoming_change` names that feature's own switch. Neither controls rollout of the shell.

| Boundary on #48153 | Disabled for this viewer | Enabled for this viewer |
| --- | --- | --- |
| `Admin::DashboardController#show`, `admin/routes/admin/dashboard.js` | `/admin` preloads `adminDashboard` and shows today's dashboard | Home at `/admin`, dashboard available separately |
| `AdminNavigationPreload`, `admin/routes/admin.js` | No new registry preload, fetch, visit tracking or favorite seeding | Staff load the registry before child models, activate history, favorites and search |
| `Admin::FeaturePagesController`, `Admin::FeatureSummariesController` | `prepend_before_action :ensure_new_navigation` raises `Discourse::NotFound` with permalink checking before HTML shell rendering | Staff endpoints subject to route and action permissions |
| `AdminRedirects::Constraint`, `admin/lib/admin-new-navigation-route.js` | Old links keep working unchanged. New-only routes behave like unknown URLs | Redirect only to usable pages. Moderator access is opt-in |
| `app/lib/sidebar/admin-sidebar.js`, command center | Keep classic navigation, search and shortcuts | Load the new sidebar and registry-backed actions |

Check the less visible branches too. `CurrentUserSerializer#include_can_run_setup_wizard?`, `Admin::ReportsController` and the About exceptions in `Admin::SiteSettingsController` gate specific capabilities. Preserve those conditions when moving code.

## Follow a request on the spike

1. `app/controllers/concerns/admin_navigation_preload.rb` is included by the admin and staff base controllers. It stores data during `initialize_application_layout_preloader` because `check_xhr` can serve HTML before action callbacks. Staff HTML GETs get the map. Other pages, XHR and JSON skip it.
2. A client entering from elsewhere uses `loadAdminFeatureData()` in `app/lib/admin-ia-plugin-features.js` and `GET /admin/features/registry.json`. Concurrent callers share a request. Preserve the same payload for both paths. On #48153 this loader lives in `admin/lib/`.
3. `lib/admin_feature_data.rb` combines the [map](../navigation-map/registry.md) with placements. `adminIa` carries standalone `pages`, resolved sections, groups, sidebar, hidden IDs, features and core redirects on the spike. `adminFeatures` carries plugin redirects, moderator Overview IDs and `pluginSwitches`, each plugin's enabling setting: a plugin's pages only come with a page load while it is on, so turning one on or off loads the page again. `adminTabSettings` groups setting **names** by tab and level. Values and live state load separately.
4. Pass `guardian` to `AdminFeatureData.as_json` for requests. No guardian returns the full map. The spike caches a deeply frozen full map outside local environments by locale and visible plugin names, then trims per viewer. Keep user data and live site state out of the shared object. The rollout currently rebuilds it. Watch full-load bytes and query count when adding fields.

Moderators receive standalone pages marked `moderator: true` and eligible features and tabs, with Overview access derived from summary classes. The spike removes `admin_only` redirects. Placement metadata can still contain names outside the visible tabs. Enforce access on every data endpoint even if the client hides a link. Check moderator demotion, unavailable plugins and direct URLs.

## Extract browsing history to the rollout

The spike adds `admin_page` and, for named details, `admin_page_dynamic_title` to the existing browser pageview. [Visit recording](../database/history-and-favorites.md) runs in middleware and bypasses `Admin::FeaturePagesController`. At the inspected revision #48153 still posts visits to the controller and stores titles. When porting the spike, check the per-user gate both before updating local history or attaching the key and before persisting a visit on the server. Keep the controller gate for reads and clearing. With the gate off, verify the ordinary pageview still fires without either admin field and no personal history is written.

## Supply live state

- Use `overview: true` for runtime information. See `lib/admin_feature_summaries.rb`, `lib/admin_feature_summaries/backups.rb`, and `plugins/live/plugin.rb`. Check for an existing summary first. Each feature has one summary. A core registration wins, and a second plugin registration overwrites the first. Register a core class in `CORE` or call `register_admin_feature_summary(feature, class_name)` in the owning plugin. Subclass `AdminFeatureSummaries::Base`. Return only the needed `status`, `facts`, `numbers`, `checklist`, `activity` and `links` from `as_json`. Localize server labels and scope queries to the guardian.
- `GET /admin/feature-summaries/:feature_id.json` uses `.for` and returns 404 for absent or unauthorized summaries. `.moderator?` defaults to false.
- For a moderator Overview, check both the summary class and `item.moderator`. The client filters items before tabs. Mark a core item explicitly or declare `moderator: true` on the contributed plugin tab so `AdminFeatureData.placed` promotes its item. Implement `self.moderator?` on the summary and verify both discovery and direct access. Keep administrator settings on a separate restricted tab.
- A disabled plugin can still explain its off state. The status states are `on`, `off`, `needs_setup` and `error`. The shared Overview renders the result. On the spike `stats: true` also uses its numbers on the card page.
- Admin-only `GET /admin/features/setup.json` probes boolean validation and returns `needs_setup` reasons. The spike's `Admin::FeaturesController#setup` skips checks with side effects via `CHECKED_ON_ENABLE`. The rollout uses `FeaturePagesController#setup` for off switches. Never enable a feature as a probe.

## Review a slice before extraction

Separate reusable page refactors from navigation changes. Even with the flag off, inspect controller removals and extension points, shared headers, breadcrumbs, nav items, scroll restoration, setting metadata and optional log filters. Staff action and email logs gain text search. Search logs accept an inclusive date range. Exercise old callers with no new parameters. Review [outlets and bundle boundaries](../user-interface/pages.md) explicitly.

Use `spec/requests/admin/feature_pages_controller_spec.rb`, `feature_summaries_controller_spec.rb`, `features_controller_spec.rb` (spike setup), and `spec/requests/admin_redirects_spec.rb`. On #48153 pair enabled and disabled contexts, including a staff member outside the chosen group, then compare admin, moderator and non-staff. Cover HTML, XHR, JSON and internal transitions. Check off-state absence of side effects as well as page content. QUnit examples in `tests/acceptance/admin-page-redirects-test.js` use `needs.settings({ admin_new_navigation: true })` and `false`.
