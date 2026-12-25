import { LinkTo } from "@ember/routing";
import { trustHTML } from "@ember/template";
import AdminSearchLogsFilters from "discourse/admin/components/admin-search-logs-filters";
import Chart from "discourse/admin/components/chart";
import { featurePath } from "discourse/admin/lib/admin-ia-feature-route";
import HighlightSearch from "discourse/components/highlight-search";
import TopicStatus from "discourse/components/topic-status";
import ComboBox from "discourse/select-kit/components/combo-box";
import PeriodChooser from "discourse/select-kit/components/period-chooser";
import DBreadcrumbsItem from "discourse/ui-kit/d-breadcrumbs-item";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import dAgeWithTooltip from "discourse/ui-kit/helpers/d-age-with-tooltip";
import dAvatar from "discourse/ui-kit/helpers/d-avatar";
import dCategoryLink from "discourse/ui-kit/helpers/d-category-link";
import dDiscourseTag from "discourse/ui-kit/helpers/d-discourse-tag";
import DSelect from "discourse/ui-kit/select/d-select";
import DSelectPeriod from "discourse/ui-kit/select/recipes/periods/d-select-period";
import { i18n } from "discourse-i18n";

export default <template>
  {{#if @controller.siteSettings.admin_new_navigation}}
    <DBreadcrumbsItem
      @label={{i18n
        "admin.config.staff_action_logs.sub_pages.search_logs.title"
      }}
      @path={{featurePath "logs-and-screening" "search-logs"}}
    />
    <AdminSearchLogsFilters
      @clickThrough={{true}}
      @endDate={{@controller.endDate}}
      @onChangeDates={{@controller.changeDates}}
      @onChangeSearchType={{@controller.changeSearchType}}
      @period={{@controller.period}}
      @searchType={{@controller.searchType}}
      @startDate={{@controller.startDate}}
    />
  {{else}}
    <div class="admin-title search-logs-title">
      {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
      {{#if @controller.siteSettings.enable_new_select_controls}}
        <DSelectPeriod
          @onChange={{fn (mut @controller.period)}}
          @value={{@controller.period}}
        />
      {{else}}
        <PeriodChooser
          @onChange={{fn (mut @controller.period)}}
          @period={{@controller.period}}
        />
      {{/if}}
      {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
      {{#if @controller.siteSettings.enable_new_select_controls}}
        <DSelect
          class="search-logs-filter"
          @clearMode="never"
          @onChange={{fn (mut @controller.searchType)}}
          @options={{@controller.searchTypeOptions}}
          @texts={{hash ariaLabel=(i18n "admin.logs.search_logs.search_type")}}
          @value={{@controller.searchType}}
          @variant="static"
        />
      {{else}}
        <ComboBox
          class="search-logs-filter"
          @content={{@controller.searchTypeOptions}}
          @onChange={{fn (mut @controller.searchType)}}
          @value={{@controller.searchType}}
        />
      {{/if}}
    </div>
  {{/if}}

  <h2>
    <LinkTo
      @query={{hash q=@controller.term}}
      @route="full-page-search"
    >{{@controller.term}}</LinkTo>
  </h2>

  <DConditionalLoadingSpinner @condition={{@controller.refreshing}}>
    <Chart @chartConfig={{@controller.chartConfig}} />

    <br /><br />
    <h2> {{i18n "admin.logs.search_logs.header_search_results"}} </h2>
    <br />

    <div class="header-search-results">
      {{#each @controller.model.search_result.posts as |result|}}
        <div class="fps-result">
          <div class="author">
            <a data-user-card={{result.username}} href={{result.userPath}}>
              {{dAvatar result imageSize="large"}}
            </a>
          </div>

          <div class="fps-topic">
            <div class="topic">
              <a class="search-link" href={{result.url}}>
                <TopicStatus @disableActions={{true}} @topic={{result.topic}} />
                <span class="topic-title">
                  {{#if result.useTopicTitleHeadline}}
                    {{trustHTML result.topicTitleHeadline}}
                  {{else}}
                    <HighlightSearch @highlight={{@controller.q}}>
                      {{trustHTML result.topic.fancyTitle}}
                    </HighlightSearch>
                  {{/if}}
                </span>
              </a>

              <div class="search-category">
                {{#if result.topic.category.parentCategory}}
                  {{dCategoryLink result.topic.category.parentCategory}}
                {{/if}}
                {{dCategoryLink result.topic.category hideParent=true}}
                {{#each result.topic.tags as |tag|}}
                  {{dDiscourseTag tag}}
                {{/each}}
              </div>
            </div>

            <div class="blurb container">
              <span class="date">
                {{dAgeWithTooltip result.created_at}}
                {{#if result.blurb}}
                  -
                {{/if}}
              </span>

              {{#if result.blurb}}
                {{#if @controller.siteSettings.use_pg_headlines_for_excerpt}}
                  {{trustHTML result.blurb}}
                {{else}}
                  <HighlightSearch @highlight={{@controller.highlightQuery}}>
                    {{trustHTML result.blurb}}
                  </HighlightSearch>
                {{/if}}
              {{/if}}
            </div>
          </div>
        </div>
      {{/each}}
    </div>
  </DConditionalLoadingSpinner>
</template>
