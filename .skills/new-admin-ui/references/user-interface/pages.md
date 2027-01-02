# Build a page inside its feature

Start with what a staff member needs to do and find the existing page's tests, actions and extension points. Prefer a [map declaration](../navigation-map/registry.md) that another client could interpret. Introduce a reusable component when the interaction needs code.

## Choose the simplest page that works

| Task | Pattern on the spike |
| --- | --- |
| Edit ordinary settings | Place the names on a tab. Use YAML `groups` for cards. `AdminSettingsForm` supplies FormKit fields and one Save bar. See [placement and drafts](../settings/placement.md). |
| Edit a specialized form | Reuse a card component or register a purpose-built form. See `AdminLogoForm` and the About groups. Ensure every field is saved exactly once. |
| Manage records, logs or an interactive tool | Embed the list or tool. See `admin/components/admin-feature-api-keys.gjs` for loading, sort, filters and actions. A plugin can keep its own route inside `AdminFeatureShell`. |
| Understand live state or setup | Use `overview: true` and a [server summary](../backend/registry-and-rollout.md) with `AdminFeatureOverview`. Skip a decorative Overview. Lead with the working list when one exists. |
| Find less-used options | The trailing Advanced tab collects the feature's advanced settings in a dense list. Never make this the landing tab. All settings remains the cross-feature index. |

Avoid stubs and “Manage…” buttons that send someone to a second admin layout. Check `admin/lib/admin-ia-destination.js` for `adminTabKind`, `opensElsewhere` and `jumpsOut`. The coherence test records deliberate exceptions, including All settings. Investigate a new failure before changing an exception list.

## Home

`/admin` is Home for all staff. On the spike `admin/components/admin-home.gjs` renders, in order:

1. The search box, which opens the command center in the admin scope.
2. Pills for what staff already know, from `admin/components/admin-home-shortcuts.gjs`. First, how many problems there are, linking to Problem checks, when there are any. Then the ones always there, each only for staff who can use it: Dashboard, Invite people, Manage account, What's new, Upcoming changes, Get support and Recent, which opens Recent activity. Then up to six recent features and pages, ranked as in Recent activity. A feature shows once, by its name, whichever of its tabs were used, and opens its first tab. Manage account opens hosting's own `/admin/manage-account` where that [route exists](../routing/urls.md), otherwise the first tab of the Manage account feature. With neither it is left out.
3. **Explore**, up to six features staff may not know, as the same `AdminFeatureGrid` cards a page of cards has. `exploreFeatures` in `admin/lib/admin-ia-explore.js` picks them from every feature with a card, in a random order that holds from Sunday to Saturday (UTC), leaving out features that a pill opens or that are in Favorites. An "Explore more" pill opens All features.

The dashboard isn't on Home. It is the Dashboard feature, a favorite by default. `/admin/dashboard.json` supplies the number of problems. Everything below the search box waits for it, the visits and the favorites, so nothing moves while loading. #48153 still has an earlier Home.

## Why a visit can appear in History but not on Home

Both screens use the [same visits](../database/history-and-favorites.md). They group by URL over 30 days and apply different display rules.

- Home uses `recentOnHome` in `admin/lib/admin-ia-recent.js`. `PAGE_OF_CARDS` excludes Home, All features and pages of cards such as `/admin/features/appearance`. `recentOnHome` counts visits to any of a feature's tabs, and pages under them, as visits to the feature. It skips features and pages already linked from Favorites, the top of the sidebar or Home's own pills: a favorite tab hides its whole feature. The sidebar's links to pages of cards don't hide their features. A favorite that is a filtered view or a page under a tab hides only that exact URL.
- `/admin/history` uses `historyPages` in `admin/components/admin-history.gjs`. It includes section pages such as Appearance and ranks by frequency with a three-day half-life. The title filter applies before the 24-page limit. Search for Appearance here when checking a recorded section visit.

Check `admin-home-test.gjs` and `admin-history-test.gjs` in `tests/integration/components/admin-features/`, plus the Home and reload examples in `spec/system/admin_new_navigation_spec.rb`.

## Follow the render path

- `admin/templates/admin-features/item/tab.gjs` renders `AdminFeatureItemHeader` and a keyed `AdminFeatureTab`. The latter handles setup, embedded content, settings and outlets. Keep the heading, switch, breadcrumb trail, tab actions and favorite control in the shared shell. Use `DPageSubheader` for local actions. Let the active tab own the primary action and keep plugin header actions secondary. Avoid a second page header.
- In `admin/lib/admin-ia-forms.gjs`, `adminIaForm` resolves Overview, core `ADMIN_IA_FORMS` by `item/tab`, or a declared form. `embedsPage` mounts the tool in the tab. `replacesPage` makes the tab stand in for an old destination. `ownsSettings` suppresses the usual common list. `isForm` applies form layout. `simpleForm` opts into the card editor where needed. Check `showsSimpleForm` so two Save controls never compete.
- For a plugin component use `api.registerAdminFeatureTabComponent("item/tab", Component, { embedsPage: true })` from the plugin's admin initializer. See `plugins/blog/admin/assets/javascripts/discourse/initializers/blog-themes-tab.js`. Keep plugin UI imports out of core. For existing plugin routes use `AdminFeatureShell` and its yielded state to suppress the old header.
- `AdminLoadedContent` takes `@load` and `@loaded`, yields reload, offers retry on initial failure and keeps existing content on a failed refresh. Let load errors reach it. Handle stale responses when filters or tabs change.
- `AdminList` supplies responsive table cells, an overview link, badges, mobile labels and controls. Keep list filters and sorting in the [URL](../routing/urls.md). For a new, edit or detail screen, `AdminDetailPage` supplies the feature breadcrumbs without another header. The page that edits a setting made of objects (`/admin/schema/<setting>`) is a detail page of the tab with the setting. Keep the page classes needed for existing styles. Check `admin/lib/admin-page-class-names.js`.
- Prefer existing UI kit primitives. Keep shared page header, breadcrumb, tab, action and scroll changes safe outside the admin. Scope admin styles in `app/assets/stylesheets/admin/` at the repository root. Check keyboard tab focus, Back and scroll position, narrow widths, zoom, long translations and dark schemes.

## Preserve plugins, themes and the public bundle

The spike's `AdminFeaturePageOutlet` wraps content in `admin-feature-tab` with `item` and `tab`, then a named `tab.outlet` or `item.outlet`. A connector can yield or replace the page before it loads, including for a plan upgrade. Keep matching named outlets on details via `@outlet`. Check `admin-feature-tab-after-settings` and the setting label and description outlets for extra content and locked controls.

The supplied discussion records a decision to retain five hosting integrations. The spike carries `admin-api-keys`, `admin-web-hooks`, `admin-config-customize`, `admin-customize-email-style-edit` and `before-backup-list`. The last is in `admin-feature-backups.gjs`. On #48153 only `downloader` is still marked deprecated, see its `tests/acceptance/admin-removed-outlets-deprecation-test.gjs`. When extracting, keep the five working. The first four don't show on its new pages yet. Check external users before deprecating an API or outlet and deprecate before removal. Bundled usage alone cannot establish safety.

Keep new admin code out of the initial public bundle. The spike has some shared helpers in `frontend/discourse/app/lib/`. On #48153 inspect `eslint.config.mjs` and use `loadAdminModule` from `discourse/lib/load-admin-module` when app code needs an admin module. That loader is specific to the rollout at the inspected revisions. Avoid broadening the static import exceptions.

## Verify behavior

Use `tests/integration/components/admin-features/` for page interactions, `tests/integration/components/admin-list-test.gjs` and `admin-loaded-content-test.gjs` for primitives. Check `tests/unit/lib/admin-ia-coherence-test.js` and `tests/acceptance/admin-feature-tabs-test.js` for containment and navigation. `tests/acceptance/admin-page-plugin-outlets-test.gjs` checks replacements. Verify both yielding and replacing, including that a blocked tool never loads. Use `spec/system/admin_feature_viewports_spec.rb` for representative layout journeys.
