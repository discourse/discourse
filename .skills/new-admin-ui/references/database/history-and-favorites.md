# History and favorites

Two new tables store per-user links. Navigation definitions and placement live in YAML. Recent changes reads the existing staff action log. No existing table needs a schema change for these links.

## Storage and requests

Both models include `app/models/concerns/admin_page.rb`. The page identity is a relative `/admin` URL including any saved query. Validate URL (1,000 characters), title (200) and icon (50, lowercase letters, digits and hyphens). The tables also have timestamps and `user_id`. The associations in `app/models/user.rb` use `dependent: :delete_all`. Use the authenticated user throughout `Admin::FeaturePagesController`.

| Resource | Behavior |
| --- | --- |
| `admin_page_visits` · `/admin/features/history.json` | GET visits, POST a visit, DELETE the current user's history. Index on user and creation time. |
| `admin_favorite_pages` · `/admin/features/favorites.json` | GET pages, POST to star, DELETE by URL, PUT ordered `urls`. Unique index on user and URL. Sort by `position` then ID. |

## How a visit is recorded

1. In `admin/routes/admin.js`, `AdminRoute.activate` subscribes `recordVisit` to Ember's `routeDidChange`. Deactivation removes the listener. On the spike the handler checks staff eligibility. On #48153 the [rollout gate](../backend/registry-and-rollout.md) also controls listener registration.
2. The handler captures `router.currentURL` including filters before awaiting `pageForRoute(router.currentRoute)` in `admin/lib/admin-ia-page.js`. This resolves a title and icon from the named page, feature, tab or detail model. An unrecognized page with no result produces no visit. When a new screen is missing from History, check route ownership here first.
3. `app/services/admin-features-history.js` loads the user's existing visits once. It skips the exact URL `/admin/history` and consecutive identical URLs. Changing a query parameter can count as a new visit. It appends optimistically, keeps the latest 500 locally and POSTs `{ url, title, icon }` to `/admin/features/history.json`. A failed POST silently restores the previous list. A failed initial GET still allows recording.
4. `Admin::FeaturePagesController#record_visit` passes `current_user` and the permitted page fields to `AdminPageVisit.record!`. A consecutive duplicate reaching the server touches the last row. Otherwise it inserts and prunes that user's visits older than 30 days by creation time and beyond the newest 500 IDs. Pruning happens on insertion. An idle account can retain older rows. `updated_at` supplies `at`.

## Favorites

- `AdminFavoritePage` enforces 50 per user at creation. Reordering runs in a transaction. **GET favorites can write.** `seed!` is for admins only. On the spike Dashboard and Review are defaults, plus Workflows when available. `admin_favorites_seeded` in user custom fields records offered URLs. It handles earlier values and retired defaults so removals stick and later offerings can arrive once.
- #48153 currently seeds Review, Users and Groups using section-prefixed URLs and a one-time marker. Preserve the target branch's conventions when transferring a slice. With the rollout off there should be no background fetch, seeding or history writes.

## Changing a URL or title

Check both History and `app/services/admin-features-favorites.js`. Keep titles free of secrets, such as webhook paths. Treat stored labels as snapshots. Keep the optimistic client state consistent after failure. [Home](../user-interface/pages.md) shows the latest three visits. `admin/lib/admin-ia-recent.js` leaves out pages of cards and pages the sidebar or a Home shortcut already links to. Home also shows the first three favorites as pills, so their titles and icons appear there.

Recheck access at read time. `reachable` removes disabled plugin pages except settings and checks route recognition for moderators. Client `canOpenAdminPage` also checks visibility. Neither a saved URL nor route recognition authorizes data access. Test a former admin, a disabled plugin and a different user's records.

Check [redirects](../routing/urls.md), seed URLs, custom field values and uniqueness collisions together. Two old favorites may become the same destination. Preserve intentional removals and filtered URLs.

## Migration boundary

The two `create_admin_*` migrations have different timestamps across branches. Use the target's existing creations. The spike also has `20261221024120_drop_section_from_admin_feature_page_urls.rb` and `20261222153000_name_the_tab_of_seeded_admin_favorites.rb` under `db/migrate/`. They repair earlier experimental data. **Leave both repairs on the spike.** Do not transplant their versions or the spike's structure dump into the rollout. If a deployed format later changes, assess real persisted data and follow the repository's migration skill.

Check `spec/models/admin_page_visit_spec.rb`, `spec/requests/admin/feature_pages_controller_spec.rb` and `tests/unit/services/admin-features-{history,favorites}-test.js`. Include pruning, limits, invalid URLs, duplicate stars, reorder, removal followed by reload, late plugin enablement and failure recovery as applicable.
