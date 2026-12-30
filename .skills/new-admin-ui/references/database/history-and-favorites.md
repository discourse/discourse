# History and favorites

On #47934, personal History shares the browser pageview request with analytics. Each writes to its own table. Clearing personal History leaves analytics alone. Recent changes reads the staff action log.

## Storage and requests

Both models include `app/models/concerns/admin_page.rb`. The page identity is a relative `/admin` URL including any saved query. Validate URL (1,000 characters), the history translation key or favorite title (200), optional history detail name (100) and icon (50, lowercase letters, digits and hyphens). The tables also have timestamps and `user_id`. The associations in `app/models/user.rb` use `dependent: :delete_all`. Use the authenticated user throughout `Admin::FeaturePagesController`.

| Resource | Behavior |
| --- | --- |
| `admin_page_visits` · `/admin/features/history.json` | GET visits, DELETE the current user's history. Visits arrive via POST `/srv/pv`. Index on user and creation time. |
| `admin_favorite_pages` · `/admin/features/favorites.json` | GET pages, POST to star, DELETE by URL, PUT ordered `urls`. Unique index on user and URL. Sort by `position` then ID. |

## Trace a visit on the spike

1. On `routeDidChange`, `app/instance-initializers/page-tracking.js` looks up `service:admin-features-history` only for admin routes. Keep the service in `admin/services/admin-features-history.js` so the public bundle stays independent of the admin registry. It skips non-staff, History itself, unrecognized pages and consecutive identical URLs. Changing a filter can count as a new visit.
2. `historyPageForRoute` in `admin/lib/admin-ia-page.js` resolves the [registry key](../navigation-map/registry.md) synchronously. The service updates its local list immediately. `app/lib/beacon-pageview.js` sends one keepalive fetch to `/srv/pv` with the usual absolute URL and an optional `admin_page` string. For detail pages add `admin_page_dynamic_title` when a name is available. Send just the detail, such as `martin`. The registry supplies the feature label and icon.
3. `Middleware::RequestTracker` checks the live session for admin visits. In the existing deferred tracking block, `AdminPageVisit.record_pageview` validates the local admin URL, strips the site base path, preserves the query and fragment, resolves the icon via `AdminFeatures.icon_for_page` and checks staff status. Unknown keys are ignored. Consecutive duplicates refresh the last row's timestamp and detail name. Inserts prune rows older than 30 days by creation time and beyond the newest 500 IDs.
4. Home and History share one on-demand GET. Each entry in `visits` has `{ url, i18n_key, dynamic_title, icon, at }`. The service uses `historyPageTitles` to translate keys in the current locale and drops visits with missing keys or inaccessible URLs. `mergeVisits` reconciles overlapping URLs at the end of the saved list and the start of the local list. Check both a pending write and a visit already saved when the first GET returns.
5. Clearing history and recording a visit both lock the user row. `AdminPageVisit.clear!` sets a Redis timestamp for one day so a queued visit received before Clear cannot recreate the entry. Compare the server's `occurred_at` with the cutoff. Preserve this ordering when changing deferred work.

## Diagnose a missing visit

- **No beacon in development.** Restart Rails with `TRACK_REQUESTS=1` (for example, `TRACK_REQUESTS=1 bin/dev`) and reload the page. This enables the middleware in `config/initializers/200-first_middlewares.rb` and the `discourse-track-view-session-id` meta tag in `app/helpers/application_helper.rb`. Without the tag the service can update in memory while the browser sends nothing.
- **Beacon without a key.** Navigate from another page to `/admin/features/appearance`. Inspect the POST body for `"admin_page": "admin.new_navigation.registry.sections.appearance.name"`. Check route ownership and the skip conditions above.
- **Beacon returns 204.** That confirms acceptance only. Reload `/admin/history` after deferred processing and inspect GET `/admin/features/history.json`. Check the current user, hostname, registry key and read permissions if the entry is missing.
- **Saved but absent from Home.** Appearance is a page of cards. [Home filters it out](../user-interface/pages.md). Look for it in History instead.

## Favorites

- `AdminFavoritePage` enforces 50 per user at creation. Reordering runs in a transaction. **GET favorites can write.** `seed!` is for admins only. On the spike Dashboard and Review are defaults, plus Workflows when available. `admin_favorites_seeded` in user custom fields records offered URLs. It handles earlier values and retired defaults so removals stick and later offerings can arrive once.
- #48153 currently seeds Review, Users and Groups using section-prefixed URLs and a one-time marker. Preserve the target branch's conventions when transferring a slice. With the rollout off there should be no background fetch, seeding or history writes.

## Changing a URL or title

History stores the owning tab's `i18n_key` and an optional `dynamic_title` snapshot. For `/admin/features/users/all-users/14/martin` the detail is `martin`. Home and History translate the feature name and show **Users › martin**. A missing detail falls back to the usual tab label. Keep ordinary visits' `dynamic_title` null. The snapshot can outlive a rename or a change of locale. Avoid looking up individual records when loading the list.

Use the shared `detailTitle` in `admin/lib/admin-ia-page.js` for History and Favorites. Prefer the username on a user page. Only use the host for webhooks because the path can contain a secret. Report names come from the cached reports list. A late report title belongs to its original visit and must respect Clear. Favorites still save the complete label through `pageForRoute` and `app/services/admin-features-favorites.js`. Preserve registry keys when renaming labels and check both lists after a reload.

Recheck access at read time. `reachable` removes disabled plugin pages except settings and checks route recognition for moderators. Client `canOpenAdminPage` also checks visibility. Neither a saved URL nor route recognition authorizes data access. Test a former admin, a disabled plugin and a different user's records.

Check [redirects](../routing/urls.md), seed URLs, custom field values and uniqueness collisions together. Two old favorites may become the same destination. Preserve intentional removals and filtered URLs.

## Migration boundary

The two `create_admin_*` migrations have different timestamps across branches. Use the target's existing creations. The spike also has `20261221024120_drop_section_from_admin_feature_page_urls.rb` and `20261222153000_name_the_tab_of_seeded_admin_favorites.rb` under `db/migrate/`. They repair earlier experimental data. The spike's `db/post_migrate/20261230045928_rename_admin_page_visit_title_to_i18n_key.rb` clears experimental visits before renaming `title` to `i18n_key`. Favorites keep `title`. **Leave these repairs on the spike.** Do not transplant their versions or the spike's structure dump into the rollout. If a deployed format later changes, assess real persisted data and follow the repository's migration skill.

The additive migration `db/migrate/20261230053927_add_dynamic_title_to_admin_page_visits.rb` adds the nullable detail column. Older visits need no backfill. When extracting, account for the [per-user rollout gate](../backend/registry-and-rollout.md) in middleware as well as in the controller.

## Verify behavior

- `tests/acceptance/page-tracking-test.js` covers direct loads, in-app navigation, the beacon payload and immediate display. `tests/unit/services/admin-features-{history,favorites}-test.js` covers local state and recovery.
- `spec/lib/middleware/request_tracker_spec.rb` covers session checks, subfolders and clearing queued visits. `spec/models/admin_page_visit_spec.rb` covers pruning and duplicates. `spec/requests/admin/feature_pages_controller_spec.rb` covers reads, clearing, access and favorite operations.
