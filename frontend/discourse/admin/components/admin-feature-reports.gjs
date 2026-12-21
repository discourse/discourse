import Component from "@glimmer/component";
import { service } from "@ember/service";
import AdminList from "discourse/admin/components/admin-list";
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
            <AdminList
              class="admin-feature-reports"
              @itemKey="type"
              @items={{filteredReports}}
              @rowClass="admin-feature-reports__row"
            >
              <:head as |Header|>
                <Header>{{i18n "admin.reports.name"}}</Header>
                {{#if this.currentUser.admin}}
                  <Header />
                {{/if}}
              </:head>
              <:row as |report cell|>
                {{#let (reportGroup report) as |group|}}
                  <cell.Overview
                    @about={{report.description}}
                    @model={{report.type}}
                    @name={{report.title}}
                    @route="adminReport"
                  >
                    <:badges>
                      <cell.Badge
                        class="admin-feature-reports__group"
                        data-group={{group.key}}
                        title={{i18n "admin.reports.filter_by_group"}}
                        @href={{this.groupHref group}}
                      >{{group.name}}</cell.Badge>
                    </:badges>
                  </cell.Overview>
                  {{#if this.currentUser.admin}}
                    <cell.Controls>
                      <AdminReportDashboardToggle @report={{report}} />
                    </cell.Controls>
                  {{/if}}
                {{/let}}
              </:row>
            </AdminList>
          </:content>
        </DFilterControls>
      </:content>
    </DAsyncContent>
  </template>
}
