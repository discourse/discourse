import PluginOutlet from "discourse/components/plugin-outlet";
import lazyHash from "discourse/helpers/lazy-hash";
import legacyPickOne from "discourse/lib/legacy-pick-one";
import CategoryChooser from "discourse/select-kit/components/category-chooser";
import ComboBox from "discourse/select-kit/components/combo-box";
import EmailGroupUserChooser from "discourse/select-kit/components/email-group-user-chooser";
import DButton from "discourse/ui-kit/d-button";
import DDateTimeInputRange from "discourse/ui-kit/d-date-time-input-range";
import DSelect from "discourse/ui-kit/select/d-select";
import DSelectCategory from "discourse/ui-kit/select/recipes/categories/d-select-category";
import DSelectUser from "discourse/ui-kit/select/recipes/users/d-select-user";
import { i18n } from "discourse-i18n";

export default <template>
  <div
    class="reviewable-filters
      {{if @controller.filtersExpanded '--expanded' '--collapsed'}}"
  >
    <div class="reviewable-filter">
      <label class="filter-label" id="review-filter-status-label">
        {{i18n "review.filters.status"}}
      </label>
      {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
      {{#if @controller.siteSettings.enable_new_select_controls}}
        <DSelect
          class="review-filter-status"
          @ariaLabelledBy="review-filter-status-label"
          @clearMode="never"
          @onChange={{fn (mut @controller.filterStatus)}}
          @options={{@controller.statuses}}
          @value={{@controller.filterStatus}}
          @variant="static"
        />
      {{else}}
        <ComboBox
          @content={{@controller.statuses}}
          @onChange={{fn (mut @controller.filterStatus)}}
          @value={{@controller.filterStatus}}
        />
      {{/if}}
    </div>

    <div class="reviewable-filter">
      <label class="filter-label" id="review-filter-type-label">
        {{i18n "review.filters.type.title"}}
      </label>
      {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
      {{#if @controller.siteSettings.enable_new_select_controls}}
        <DSelect
          class="review-filter-type"
          @ariaLabelledBy="review-filter-type-label"
          @noneOption={{true}}
          @onChange={{fn (mut @controller.filterType)}}
          @options={{@controller.allTypes}}
          @texts={{hash noneLabel=(i18n "review.filters.type.all")}}
          @value={{@controller.filterType}}
        />
      {{else}}
        <ComboBox
          @content={{@controller.allTypes}}
          @onChange={{fn (mut @controller.filterType)}}
          @options={{hash none="review.filters.type.all"}}
          @value={{@controller.filterType}}
        />
      {{/if}}
    </div>

    {{#if @controller.filtersExpanded}}

      <PluginOutlet
        @name="above-review-filters"
        @outletArgs={{lazyHash
          model=@controller.model
          additionalFilters=@controller.additionalFilters
        }}
      />

      {{#unless (eq @controller.siteSettings.reviewable_claiming "disabled")}}
        <div class="reviewable-filter topic-filter claimed-by">
          <label class="filter-label" id="review-filter-claimed-by-label">
            {{i18n "review.filtered_claimed_by"}}
          </label>
          {{! TODO (select-kit-replacement-cleanup) }}
          {{#if @controller.siteSettings.enable_new_select_controls}}
            <DSelectUser
              @ariaLabelledBy="review-filter-claimed-by-label"
              @clearMode="button"
              @onChange={{legacyPickOne @controller.updateFilterClaimedBy}}
              @searchParams={{hash canReview=true}}
              @value={{@controller.filterClaimedBy}}
            />
          {{else}}
            {{! TODO (select-kit-replacement-cleanup) }}
            <EmailGroupUserChooser
              @onChange={{@controller.updateFilterClaimedBy}}
              @options={{hash
                maximum=1
                excludeCurrentUser=false
                fullWidthWrap=true
                customSearchOptions=(hash canReview=true)
              }}
              @value={{@controller.filterClaimedBy}}
            />
          {{/if}}
        </div>
      {{/unless}}

      <div class="reviewable-filter">
        <label class="filter-label" id="review-filter-score-type-label">
          {{i18n "review.filters.score_type.title"}}
        </label>
        {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
        {{#if @controller.siteSettings.enable_new_select_controls}}
          <DSelect
            class="review-filter-score-type"
            @ariaLabelledBy="review-filter-score-type-label"
            @noneOption={{true}}
            @onChange={{fn (mut @controller.filterScoreType)}}
            @options={{@controller.allScoreTypes}}
            @texts={{hash noneLabel=(i18n "review.filters.score_type.all")}}
            @value={{@controller.filterScoreType}}
          />
        {{else}}
          <ComboBox
            @content={{@controller.allScoreTypes}}
            @onChange={{fn (mut @controller.filterScoreType)}}
            @options={{hash
              none="review.filters.score_type.all"
              filterable=true
            }}
            @value={{@controller.filterScoreType}}
          />
        {{/if}}
      </div>

      <div class="reviewable-filter">
        <label class="filter-label" id="review-filter-priority-label">
          {{i18n "review.filters.priority.title"}}
        </label>
        {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
        {{#if @controller.siteSettings.enable_new_select_controls}}
          <DSelect
            class="review-filter-priority"
            @ariaLabelledBy="review-filter-priority-label"
            @clearMode="never"
            @onChange={{fn (mut @controller.filterPriority)}}
            @options={{@controller.priorities}}
            @value={{@controller.filterPriority}}
            @variant="static"
          />
        {{else}}
          <ComboBox
            @content={{@controller.priorities}}
            @onChange={{fn (mut @controller.filterPriority)}}
            @value={{@controller.filterPriority}}
          />
        {{/if}}
      </div>

      <div class="reviewable-filter">
        <label class="filter-label" id="review-filter-category-label">
          {{i18n "review.filters.category"}}
        </label>
        {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
        {{#if @controller.siteSettings.enable_new_select_controls}}
          <DSelectCategory
            @ariaLabelledBy="review-filter-category-label"
            @clearMode="button"
            @emit="ids"
            @onChange={{fn (mut @controller.filterCategoryId)}}
            @permission="create"
            @texts={{hash placeholder=(i18n "review.filters.all_categories")}}
            @value={{@controller.filterCategoryId}}
          />
        {{else}}
          <CategoryChooser
            @onChange={{fn (mut @controller.filterCategoryId)}}
            @options={{hash
              none="review.filters.all_categories"
              clearable=true
            }}
            @value={{@controller.filterCategoryId}}
          />
        {{/if}}
      </div>

      <div class="reviewable-filter topic-filter">
        <label class="filter-label" id="review-filter-flagged-by-label">
          {{i18n "review.filtered_flagged_by"}}
        </label>
        {{! TODO (select-kit-replacement-cleanup) }}
        {{#if @controller.siteSettings.enable_new_select_controls}}
          <DSelectUser
            @ariaLabelledBy="review-filter-flagged-by-label"
            @clearMode="button"
            @onChange={{legacyPickOne @controller.updateFilterFlaggedBy}}
            @value={{@controller.filterFlaggedBy}}
          />
        {{else}}
          {{! TODO (select-kit-replacement-cleanup) }}
          <EmailGroupUserChooser
            @onChange={{@controller.updateFilterFlaggedBy}}
            @options={{hash
              maximum=1
              excludeCurrentUser=false
              fullWidthWrap=true
            }}
            @value={{@controller.filterFlaggedBy}}
          />
        {{/if}}
      </div>

      <div class="reviewable-filter topic-filter">
        <label class="filter-label" id="review-filter-reviewed-by-label">
          {{i18n "review.filtered_reviewed_by"}}
        </label>
        {{! TODO (select-kit-replacement-cleanup) }}
        {{#if @controller.siteSettings.enable_new_select_controls}}
          <DSelectUser
            @ariaLabelledBy="review-filter-reviewed-by-label"
            @clearMode="button"
            @onChange={{legacyPickOne @controller.updateFilterReviewedBy}}
            @value={{@controller.filterReviewedBy}}
          />
        {{else}}
          {{! TODO (select-kit-replacement-cleanup) }}
          <EmailGroupUserChooser
            @onChange={{@controller.updateFilterReviewedBy}}
            @options={{hash
              maximum=1
              excludeCurrentUser=false
              fullWidthWrap=true
            }}
            @value={{@controller.filterReviewedBy}}
          />
        {{/if}}
      </div>

      <div class="reviewable-filter topic-filter">
        <label class="filter-label" id="review-filter-user-label">
          {{i18n "review.filtered_user"}}
        </label>
        {{! TODO (select-kit-replacement-cleanup) }}
        {{#if @controller.siteSettings.enable_new_select_controls}}
          <DSelectUser
            class="user-selector"
            @ariaLabelledBy="review-filter-user-label"
            @clearMode="button"
            @onChange={{legacyPickOne @controller.updateFilterUsername}}
            @value={{@controller.filterUsername}}
          />
        {{else}}
          {{! TODO (select-kit-replacement-cleanup) }}
          <EmailGroupUserChooser
            class="user-selector"
            @onChange={{@controller.updateFilterUsername}}
            @options={{hash
              maximum=1
              excludeCurrentUser=false
              fullWidthWrap=true
            }}
            @value={{@controller.filterUsername}}
          />
        {{/if}}
      </div>

      {{#if @controller.filterTopic}}
        <div class="reviewable-filter topic-filter">
          <label class="filter-label">
            {{i18n "review.filtered_topic"}}
          </label>
          <DButton
            class="btn-default"
            @action={{@controller.resetTopic}}
            @icon="xmark"
            @label="review.show_all_topics"
          />
        </div>
      {{/if}}

      <div class="reviewable-filter sort-order">
        <label class="filter-label" id="review-filter-sort-order-label">
          {{i18n "review.order_by"}}
        </label>
        {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
        {{#if @controller.siteSettings.enable_new_select_controls}}
          <DSelect
            class="review-filter-sort-order"
            @ariaLabelledBy="review-filter-sort-order-label"
            @clearMode="never"
            @onChange={{fn (mut @controller.filterSortOrder)}}
            @options={{@controller.sortOrders}}
            @value={{@controller.filterSortOrder}}
            @variant="static"
          />
        {{else}}
          <ComboBox
            @content={{@controller.sortOrders}}
            @onChange={{fn (mut @controller.filterSortOrder)}}
            @value={{@controller.filterSortOrder}}
          />
        {{/if}}
      </div>

      <div class="reviewable-filter date-range">
        <label class="filter-label">
          {{i18n "review.date_filter"}}
        </label>
        <DDateTimeInputRange
          @from={{@controller.filterFromDate}}
          @onChange={{@controller.setRange}}
          @showFromTime={{false}}
          @showToTime={{false}}
          @to={{@controller.filterToDate}}
        />
      </div>
    {{/if}}

    <div class="reviewable-filters-actions">
      {{! The admin's queue applies a filter at once and refreshes from its header. }}
      {{#if @controller.resetFilters}}
        <DButton
          class="btn-default reset-filters"
          @action={{@controller.resetFilters}}
          @ariaLabel="filter_controls.reset"
          @disabled={{not @controller.hasFilters}}
          @icon="arrow-rotate-left"
          @title="filter_controls.reset"
        />
      {{else}}
        <DButton
          class="btn-primary refresh"
          @action={{@controller.refresh}}
          @icon="arrows-rotate"
          @label="review.filters.refresh"
        />
      {{/if}}

      <DButton
        class="btn-default expand-secondary-filters"
        @action={{@controller.toggleFilters}}
        @icon={{@controller.toggleFiltersIcon}}
        @label="show_help"
      />

    </div>
  </div>
</template>
