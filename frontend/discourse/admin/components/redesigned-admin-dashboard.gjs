import Component from "@glimmer/component";
import { concat } from "@ember/helper";
import { service } from "@ember/service";
import DashboardEngagement from "discourse/admin/components/dashboard/engagement";
import DashboardHeaderActions from "discourse/admin/components/dashboard/header-actions";
import DashboardHighlights from "discourse/admin/components/dashboard/highlights";
import DashboardReports from "discourse/admin/components/dashboard/reports";
import DashboardSearch from "discourse/admin/components/dashboard/search";
import DashboardSiteAdvice from "discourse/admin/components/dashboard/site-advice";
import DashboardSkeleton from "discourse/admin/components/dashboard/skeleton";
import DashboardSystem from "discourse/admin/components/dashboard/system";
import DashboardTraffic from "discourse/admin/components/dashboard/traffic";
import { lookupAdminDashboardSection } from "discourse/admin/lib/admin-dashboard-sections";
import PluginOutlet from "discourse/components/plugin-outlet";
import lazyHash from "discourse/helpers/lazy-hash";
import DBreadcrumbsItem from "discourse/ui-kit/d-breadcrumbs-item";
import DPageHeader from "discourse/ui-kit/d-page-header";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
import dLoadingSpinner from "discourse/ui-kit/helpers/d-loading-spinner";
import dObserveIntersection from "discourse/ui-kit/modifiers/d-observe-intersection";
import { i18n } from "discourse-i18n";

const sectionComponentFor = (id) => lookupAdminDashboardSection(id);
const sectionTitleFor = (id) => i18n(`admin.dashboard.sections.${id}.title`);
const sectionObservationPaused = (section, loadingSections) =>
  loadingSections ||
  section.configurationPending ||
  section.loading ||
  section.error ||
  (section.loaded && !section.stale);

export default class RedesignedAdminDashboard extends Component {
  @service currentUser;
  @service siteSettings;

  get configurationSections() {
    return this.args.loadedSections?.configuration?.sections ?? [];
  }

  get showTrafficCards() {
    return this.currentUser.admin && !this.siteSettings.use_legacy_pageviews;
  }

  get visibleSections() {
    const sections = this.args.loadedSections?.sections ?? [];
    const configuration = this.args.loadedSections?.configuration;

    if (!configuration) {
      return sections;
    }

    const sectionsById = new Map(
      sections.map((section) => [section.id, section])
    );
    return configuration.sections
      .filter((section) => section.visible)
      .map((section) => sectionsById.get(section.id))
      .filter(Boolean);
  }

  <template>
    {{#if @embedded}}
      <DPageSubheader>
        <:actions as |actions|>
          {{! One action: menus can't fold into the phone menu. }}
          <actions.Wrapped>
            <div class="db-actions">
              <DashboardHeaderActions
                @compact={{true}}
                @disabled={{@loadingSections}}
                @endDate={{@requestedEndDate}}
                @onReorder={{@reorderSections}}
                @onToggleVisibility={{@toggleSection}}
                @period={{@requestedPeriod}}
                @sections={{this.configurationSections}}
                @setCustomDateRange={{@setCustomDateRange}}
                @setPeriod={{@setPeriod}}
                @startDate={{@requestedStartDate}}
              />
            </div>
          </actions.Wrapped>
        </:actions>
      </DPageSubheader>
    {{else}}
      <DPageHeader
        @collapseActionsOnMobile={{false}}
        @hideTabs={{true}}
        @titleLabel={{i18n "admin.dashboard.title"}}
      >
        <:breadcrumbs>
          <DBreadcrumbsItem @label={{i18n "admin_title"}} @path="/admin" />
          <DBreadcrumbsItem
            @label={{i18n "admin.dashboard.title"}}
            @path="/admin"
          />
        </:breadcrumbs>

        <:actions>
          <DashboardHeaderActions
            @disabled={{@loadingSections}}
            @endDate={{@requestedEndDate}}
            @onReorder={{@reorderSections}}
            @onToggleVisibility={{@toggleSection}}
            @period={{@requestedPeriod}}
            @sections={{this.configurationSections}}
            @setCustomDateRange={{@setCustomDateRange}}
            @setPeriod={{@setPeriod}}
            @startDate={{@requestedStartDate}}
          />
        </:actions>
      </DPageHeader>
    {{/if}}

    <PluginOutlet
      @name="admin-dashboard-after-header"
      @outletArgs={{lazyHash isNewDashboard=true}}
    />

    <div class="db-main">
      {{#if @sectionsFetchError}}
        <div class="db-main__error" role="alert">
          {{i18n "admin.dashboard.fetch_error"}}
        </div>
      {{else if @loadedSections}}
        <DashboardSiteAdvice
          @onIgnore={{@onIgnoreProblem}}
          @onRefresh={{@onRefreshProblems}}
          @problems={{@problems}}
        />

        {{#each this.visibleSections key="id" as |section|}}
          <div
            aria-busy={{if section.loading "true" "false"}}
            class="db-section-container"
            data-section-id={{section.id}}
            {{dObserveIntersection
              (fn @loadSection section.id)
              rootMargin="0px 0px 200px"
              threshold=0
              isLoading=(sectionObservationPaused section @loadingSections)
            }}
          >
            {{#if (and section.loading section.loaded (not section.error))}}
              <div class="db-section-container__loading" role="status">
                {{dLoadingSpinner size="small"}}
                <span class="sr-only">
                  {{i18n
                    "admin.dashboard.loading_section"
                    section=(sectionTitleFor section.id)
                  }}
                </span>
              </div>
            {{/if}}
            {{#if section.loaded}}
              <div hidden={{section.error}}>
                {{#if (eq section.id "highlights")}}
                  <DashboardHighlights
                    class={{concat "--" section.id}}
                    @endDate={{section.endDate}}
                    @highlights={{section.data}}
                    @period={{section.period}}
                    @startDate={{section.startDate}}
                  />
                {{else if (eq section.id "reports")}}
                  <DashboardReports
                    class={{concat "--" section.id}}
                    @data={{section.data}}
                    @endDate={{section.endDate}}
                    @refreshSections={{fn @refreshSection section.id}}
                    @startDate={{section.startDate}}
                  />
                {{else if (eq section.id "traffic")}}
                  <DashboardTraffic
                    class={{concat "--" section.id}}
                    @endDate={{section.endDate}}
                    @period={{section.period}}
                    @startDate={{section.startDate}}
                    @traffic={{section.data}}
                  />
                {{else if (eq section.id "engagement")}}
                  <DashboardEngagement
                    class={{concat "--" section.id}}
                    @endDate={{section.endDate}}
                    @engagement={{section.data}}
                    @period={{section.period}}
                    @startDate={{section.startDate}}
                  />
                {{else if (eq section.id "system")}}
                  <DashboardSystem class="--system" @data={{section.data}} />
                {{else if (eq section.id "search")}}
                  <DashboardSearch
                    class={{concat "--" section.id}}
                    @endDate={{section.endDate}}
                    @period={{section.period}}
                    @search={{section.data}}
                    @startDate={{section.startDate}}
                  />
                {{else}}
                  {{#let (sectionComponentFor section.id) as |PluginSection|}}
                    {{#if PluginSection}}
                      <PluginSection
                        class={{concat "--" section.id}}
                        @data={{section.data}}
                        @endDate={{section.endDate}}
                        @fetchError={{false}}
                        @loading={{section.loading}}
                        @period={{section.period}}
                        @startDate={{section.startDate}}
                      />
                    {{/if}}
                  {{/let}}
                {{/if}}
              </div>
            {{/if}}
            {{#if (or (not section.loaded) section.error)}}
              <DashboardSkeleton
                @id={{section.id}}
                @isAdmin={{this.currentUser.admin}}
                @layout={{@loadedSections.layout}}
                @loading={{section.loading}}
                @logSearchQueries={{this.siteSettings.log_search_queries}}
                @retry={{if section.error (fn @refreshSection section.id)}}
                @showTrafficCards={{this.showTrafficCards}}
                @title={{sectionTitleFor section.id}}
              />
            {{/if}}
          </div>
        {{/each}}

        {{#unless this.visibleSections.length}}
          <div class="db-main__empty" role="status">
            {{#if this.currentUser.admin}}
              {{i18n "admin.dashboard.configure.empty_state_admin"}}
            {{else}}
              {{i18n "admin.dashboard.configure.empty_state_moderator"}}
            {{/if}}
          </div>
        {{/unless}}
      {{else if @loadingSections}}
        <div role="status">
          {{dLoadingSpinner}}
          <span class="sr-only">{{i18n "admin.dashboard.loading"}}</span>
        </div>
      {{/if}}
    </div>
  </template>
}
