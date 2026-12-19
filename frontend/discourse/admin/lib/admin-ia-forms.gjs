import AdminFeatureOverview from "discourse/admin/components/admin-feature-overview";

const Overview = <template>
  <AdminFeatureOverview @feature={{@item.id}} />
</template>;

/**
 * What a feature tab renders of its own, instead of a button to today's page.
 * Its `component` is invoked with the tab's `@item` and `@tab`, and with
 * `@queryParams` and `@onChangeQueryParams` for the tab's query params (see
 * the tab's controller); `embedsPage` says it renders in place. Overview tabs (`overview: true` in
 * the registry) show the feature's summary.
 *
 * @param {object} item - The feature, from the registry.
 * @param {object} tab - One of its tabs.
 * @returns {{ component: object, embedsPage: boolean } | undefined}
 */
export function adminIaForm(item, tab) {
  if (tab?.overview) {
    return { component: Overview, embedsPage: true };
  }
}
