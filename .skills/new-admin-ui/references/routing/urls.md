# Stable destinations and old links

## Choose a destination

| What the staff member opens | Spike #47934 | Rollout #48153 when enabled |
| --- | --- | --- |
| Home | `/admin` (Ember `admin.dashboard`). It includes the dashboard, whose date range is in the URL as `range`, `start_date` and `end_date`. | Same URL and route, with an earlier Home. With the gate off this remains the classic dashboard. |
| Dashboard | `/admin/dashboard` leads to `/admin/features/dashboard/highlights` | The corresponding feature URL includes `analytics` before `dashboard`. |
| All features | `/admin/features` | Same |
| Group or section | `/admin/features/:id` | `/admin/features/:section_id` |
| Feature | `/admin/features/:item_id` shows tab cards, opening a lone tab directly | `/admin/features/:section_id/:item_id` opens its first tab |
| Tab | `/admin/features/:item_id/:tab_id` | `/admin/features/:section_id/:item_id/:tab_id` |
| Badge detail | `/admin/features/badges/badges/2` | `/admin/features/members/badges/badges/2` |

History is `/admin/history` for staff. All settings and Recent changes use `/admin/all-settings` and `/admin/recent-changes` for admins. The [rollout gate](../backend/registry-and-rollout.md) covers new-only URLs on #48153.

Check `config/routes.rb` alongside `admin/routes/admin-route-map.js`. The spike uses staff HTML constraints for the app shell and explicit endpoints before feature wildcards. A route-specific Rails constraint can replace the namespace constraint. Preserve staff checks, format distinctions and dotted detail IDs.

On the spike follow `admin/routes/admin-features/item.js`, `item/index.js` and `item/tab.js`. A feature ID resolves before a page or shortcut. A card page with one ordinary card can skip the extra step. Use `featureUrl` in `admin/lib/admin-ia-destination.js` for a first-tab link, `tabUrl` for the tab's real destination, and the bare item URL for tab cards. Respect base paths and existing route helpers. A tab opening a tool under its own route still needs the feature shell.

On the spike an admin URL that no page answers matches the catch-all route `adminRetired`, which follows the redirect map or shows not found. To check whether an optional page exists, such as one added by hosting, compare `router.recognize(url).name` with `adminRetired`. Do not add a redirect for a URL that another plugin may serve, because the server redirects before the app boots.

## Move a page

1. Identify its old HTML paths, named Ember routes, route models, filters and JSON endpoints. In the [map](../navigation-map/registry.md) use `route` and `route_models` for a destination, `covers` for related routes and `details` for child pages. Use `details_for` to distinguish shared routes by model. Trace `admin/lib/admin-ia-feature-route.js` for ownership. Reserve `href` for destinations such as `/wizard` outside the admin.
2. Give details real routes under the tab. On the spike see `adminBadge` in the route map. Preserve the [feature trail and layout](../user-interface/pages.md) on reload and when arriving from search. Check saved [history and favorites](../database/history-and-favorites.md).
3. Put core redirects in `config/admin_redirects.yml`, plugin redirects in the plugin's `config/admin_features.yml`. On the spike an existing example is `from: /admin/users/list/:filter` with `to: /admin/features/users/all-users?list=:filter`. Exact paths win, then matching patterns in order. A named segment matches one nonempty segment. A visited query value overrides the target default.
4. Use `filter_words` to translate old parameters into filter tokens. `settings: true` sends a link with a specific `filter` to filtered All settings. Use `note` for a closest available match. On the spike mark admin-only destinations with `admin_only: true` where appropriate. Test the resulting moderator path.
5. Keep `lib/admin_redirects.rb` and `admin/lib/admin-redirects.js` in agreement. A staff HTML GET or HEAD can receive a 301 with the base path and `Cache-Control: no-cache`. Leave XHR, JSON, mutations and non-staff alone. Test a fresh load and an in-app transition, including named routes. On the spike `movedFeatureTarget` and `admin/routes/admin-features/moved.js` also handle older section-prefixed links.

## Preserve shareable views

Wire filters and sort through `admin/controllers/admin-features/item/tab.js`, the matching route and the embedded component's `@queryParams` and `@onChangeQueryParams`. On the shared tab route Ember can retain stale values. Configure `clears` for clean links and `shares` on both tabs for filters that should follow. See `admin/lib/admin-ia-forms.gjs`. Replace history for incremental edits where appropriate. Users' `list` intentionally pushes so Back changes lists. Check the same tab reopened with different filters, Back from detail, scroll restoration and leaving with unsaved settings.

## Extracting to #48153

Keep classic routes alive. `admin/lib/admin-detail-routes.js` maps links via `adminPageRoute` and `transitionToAdminPage` according to the viewer. Use `AdminNewNavigationRoute` or `leaveNewNavigationPage` for new pages extending an existing route.

A declared redirect alone is insufficient on this branch. `AdminRedirects.page_target_for` and `admin/lib/admin-page-redirects.js` check whether the target is served in place, its detail exists, and it can read the added query keys. Align Ruby `PAGE_TABS` and `DETAIL_PAGES` with the JS form's `queryParams` and the route map. This avoids loops back to an old page or dropped filters. The constraint checks the per-user change and moderator tab access.

Run `bin/rspec spec/lib/admin_redirects_spec.rb spec/requests/admin_redirects_spec.rb`. Check `tests/unit/lib/admin-redirects-test.js`, `tests/acceptance/admin-feature-tabs-test.js` and `admin-features-old-urls-test.js` on the spike. On #48153 add the on/off cases in `tests/acceptance/admin-page-redirects-test.js`.
