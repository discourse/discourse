import Component from "@glimmer/component";
import { LinkTo } from "@ember/routing";
import { service } from "@ember/service";
import AdminReportDashboardToggle from "discourse/admin/components/admin-report-dashboard-toggle";
import { REPORT_GROUPS } from "discourse/admin/components/admin-reports";
import { ajax } from "discourse/lib/ajax";
import { bind } from "discourse/lib/decorators";
import { applyQueryParams } from "discourse/lib/url";
import DAsyncContent from "discourse/ui-kit/d-async-content";
import DFilterControls from "discourse/ui-kit/d-filter-controls";
import { i18n } from "discourse-i18n";

const TAB_URL = "/admin/features/analytics/reports/reports";

// A report's group: its REPORT_GROUPS entry, its plugin, or Other.
function reportGroup(report) {
  if (report.plugin) {
    return {
      key: `plugin-${report.plugin}`,
      name: report.plugin_display_name || report.plugin,
    };
  }
  const key =
    Object.keys(REPORT_GROUPS).find((groupKey) =>
      REPORT_GROUPS[groupKey].includes(report.type)
    ) ?? "other";
  return { key, name: i18n(`admin.reports.group_${key}`) };
}

// The groups in the order of REPORT_GROUPS, then plugins by name.
function reportGroups(reports) {
  const groups = new Map(
    reports.map((report) => {
      const group = reportGroup(report);
      return [group.key, group];
    })
  );
  const order = Object.keys(REPORT_GROUPS);
  return [...groups.values()].sort((a, b) => {
    const [ia, ib] = [order.indexOf(a.key), order.indexOf(b.key)];
    if (ia !== -1 || ib !== -1) {
      return (ia === -1 ? order.length : ia) - (ib === -1 ? order.length : ib);
    }
    return a.name.localeCompare(b.name);
  });
}

// Analytics › Reports in the shape of Data Explorer's query list: one table,
// each report's group as a tag that filters the list, and admins add reports
// to the dashboard from their rows.
export default class AdminFeatureReports extends Component {
  @service currentUser;
  @service router;

  @bind
  async loadReports() {
    const response = await ajax("/admin/reports");
    return response.reports;
  }

  @bind
  groupDropdownOptions(reports) {
    return [
      {
        value: "all",
        label: i18n("admin.reports.all_groups"),
        filterFn: () => true,
      },
      ...reportGroups(reports).map((group) => ({
        value: group.key,
        label: group.name,
        filterFn: (report) => reportGroup(report).key === group.key,
      })),
    ];
  }

  @bind
  groupHref(group) {
    return applyQueryParams(this.router.currentURL || TAB_URL, {
      group: group.key,
    });
  }

  <template>
    <DAsyncContent @asyncData={{this.loadReports}}>
      <:content as |reports|>
        <DFilterControls
          @array={{reports}}
          @dropdownFilterQueryParam="group"
          @dropdownOptions={{this.groupDropdownOptions reports}}
          @inputPlaceholder={{i18n "admin.filter_reports"}}
          @noResultsMessage={{i18n "admin.filter_reports_no_results"}}
          @searchableProps={{array "title" "description"}}
          @textFilterQueryParam="filter"
        >
          <:content as |filteredReports|>
            <table class="d-table admin-feature-reports">
              <thead class="d-table__header">
                <tr class="d-table__row">
                  <th class="d-table__header-cell">
                    {{i18n "admin.reports.name"}}
                  </th>
                  {{#if this.currentUser.admin}}
                    <th class="d-table__header-cell"></th>
                  {{/if}}
                </tr>
              </thead>
              <tbody class="d-table__body">
                {{#each filteredReports as |report|}}
                  {{#let (reportGroup report) as |group|}}
                    <tr
                      class="d-table__row admin-feature-reports__row"
                      data-report-type={{report.type}}
                    >
                      <td class="d-table__cell --overview">
                        <LinkTo
                          class="d-table__overview-link"
                          @model={{report.type}}
                          @route="adminReport"
                        >
                          <div
                            class="d-table__overview-name admin-feature-reports__name"
                          >{{report.title}}</div>
                          <div
                            class="d-table__overview-about admin-feature-reports__description"
                          >{{report.description}}</div>
                        </LinkTo>
                        <div class="d-table__badges">
                          <a
                            class="d-table-badge admin-feature-reports__group"
                            data-group={{group.key}}
                            href={{this.groupHref group}}
                            title={{i18n "admin.reports.filter_by_group"}}
                          >
                            <span
                              class="d-table-badge__content"
                            >{{group.name}}</span>
                          </a>
                        </div>
                      </td>
                      {{#if this.currentUser.admin}}
                        <td class="d-table__cell --controls">
                          <div class="d-table__cell-actions">
                            <AdminReportDashboardToggle @report={{report}} />
                          </div>
                        </td>
                      {{/if}}
                    </tr>
                  {{/let}}
                {{/each}}
              </tbody>
            </table>
          </:content>
        </DFilterControls>
      </:content>
    </DAsyncContent>
  </template>
}
