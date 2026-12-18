import Component from "@glimmer/component";
import { concat } from "@ember/helper";
import { service } from "@ember/service";
import ConfigureMenu from "discourse/admin/components/dashboard/configure-menu";
import ConfigureMenuReorderable from "discourse/admin/components/dashboard/configure-menu-reorderable";
import DashboardDateRange from "discourse/admin/components/dashboard/date-range";
import DashboardEngagement from "discourse/admin/components/dashboard/engagement";
import DashboardHighlights from "discourse/admin/components/dashboard/highlights";
import DashboardReports from "discourse/admin/components/dashboard/reports";
import DashboardSearch from "discourse/admin/components/dashboard/search";
import DashboardSiteAdvice from "discourse/admin/components/dashboard/site-advice";
import DashboardSkeleton from "discourse/admin/components/dashboard/skeleton";
import DashboardSystem from "discourse/admin/components/dashboard/system";
import DashboardTraffic from "discourse/admin/components/dashboard/traffic";
import { lookupAdminDashboardSection } from "discourse/admin/lib/admin-dashboard-sections";
import PluginOutlet from "discourse/components/plugin-outlet";
import DMenu from "discourse/float-kit/components/d-menu";
import lazyHash from "discourse/helpers/lazy-hash";
import DBreadcrumbsItem from "discourse/ui-kit/d-breadcrumbs-item";
import DButton from "discourse/ui-kit/d-button";
import DPageHeader from "discourse/ui-kit/d-page-header";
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
        <DashboardDateRange
          @endDate={{@requestedEndDate}}
          @period={{@requestedPeriod}}
          @setCustomDateRange={{@setCustomDateRange}}
          @setPeriod={{@setPeriod}}
          @startDate={{@requestedStartDate}}
        />
        {{#if this.currentUser.admin}}
          <DMenu
            @disabled={{@loadingSections}}
            @icon="gear"
            @identifier="db-configure"
            @label={{i18n "admin.dashboard.configure.button"}}
            @modalForMobile={{true}}
            @title={{i18n "admin.dashboard.configure.tooltip"}}
            @triggerClass="btn-default"
          >
            <:content>
              {{! TODO (ui-kit-reorderable-list-cleanup) drop the branch and the
                  legacy component once the change ships. }}
              {{#if this.siteSettings.enable_new_reordering_controls}}
                <ConfigureMenuReorderable
                  @onReorder={{@reorderSections}}
                  @onToggleVisibility={{@toggleSection}}
                  @sections={{this.configurationSections}}
                />
              {{else}}
                <ConfigureMenu
                  @onReorder={{@reorderSections}}
                  @onToggleVisibility={{@toggleSection}}
                  @sections={{this.configurationSections}}
                />
              {{/if}}
            </:content>
          </DMenu>
        {{/if}}
      </:actions>
    </DPageHeader>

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
            {{#if (and section.loading section.loaded)}}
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
            {{#if section.error}}
              <div
                class="alert alert-error db-section-container__error"
                role="alert"
              >
                <p class="db-section-container__error-message">
                  {{i18n
                    "admin.dashboard.section_fetch_error"
                    section=(sectionTitleFor section.id)
                  }}
                </p>
                <DButton
                  class="btn-default btn-small"
                  @action={{fn @refreshSection section.id}}
                  @label="admin.dashboard.retry_section"
                />
              </div>
            {{/if}}
            {{#if section.loaded}}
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
            {{else if (not section.error)}}
              <DashboardSkeleton
                @id={{section.id}}
                @isAdmin={{this.currentUser.admin}}
                @layout={{@loadedSections.layout}}
                @logSearchQueries={{this.siteSettings.log_search_queries}}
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
