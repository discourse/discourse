import { concat } from "@ember/helper";
import { action } from "@ember/object";
import didUpdate from "@ember/render-modifiers/modifiers/did-update";
import { service } from "@ember/service";
import AdminCategoryManagementList, {
  VISIBILITY_FILTER_OPTIONS,
} from "discourse/admin/components/admin-category-management-list";
import AdminList from "discourse/admin/components/admin-list";
import PluginOutlet from "discourse/components/plugin-outlet";
import lazyHash from "discourse/helpers/lazy-hash";
import { availableCategoryType } from "discourse/lib/category-type-utils";
import { applyQueryParams } from "discourse/lib/url";
import DButton from "discourse/ui-kit/d-button";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DFilterControls from "discourse/ui-kit/d-filter-controls";
import DNativeSelect from "discourse/ui-kit/d-native-select";
import dCategoryBadge from "discourse/ui-kit/helpers/d-category-badge";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";

const ALL_TYPES = "all";

const ownBadge = (category) => category.badge_chain.at(-1);
const parentBadges = (category) => category.badge_chain.slice(0, -1);

/**
 * Discussion › Categories in its feature tab: today's category list
 * (AdminCategoryManagementList loads and filters it) in the shape of the
 * other admin lists, with the category types as a filter.
 *
 * @param {Object} categoryType - the type to list, or allCategoriesType()
 * @param {Array} [types] - the types to filter by
 * @param {(id: string) => void} [onChangeType]
 */
export default class AdminFeatureCategoryList extends AdminCategoryManagementList {
  @service router;
  @service siteSettings;

  get isAllTypes() {
    return this.args.categoryType.id === ALL_TYPES;
  }

  get typeOptions() {
    return [
      {
        id: ALL_TYPES,
        name: i18n("admin.config.category_management.all_types"),
      },
      ...this.args.types,
    ];
  }

  get isAvailable() {
    return availableCategoryType(this.args.categoryType);
  }

  get listedCategories() {
    return this.isAvailable ? this.categories : [];
  }

  get noResultsMessage() {
    return this.isAllTypes
      ? i18n("admin.config.category_management.no_categories")
      : super.noResultsMessage;
  }

  get showEmptyList() {
    return this.isAvailable && super.showEmptyList;
  }

  // The type is one of the filters here, so changing it keeps the others.
  @action
  typeChanged() {
    this.categories = [];
    this.loading = true;
    this.loadingMore = false;
    this.page = 0;
    this.hasMore = false;
    this.load();
  }

  @action
  onResetFilters() {
    this.loading = true;
    this.filter = null;
    this.visibilityFilter = null;
    this.page = 0;
    if (this.isAllTypes) {
      this.load();
    } else {
      this.args.onChangeType?.(ALL_TYPES);
    }
  }

  @action
  filterByType(id, event) {
    event.preventDefault();
    this.args.onChangeType?.(id);
  }

  @action
  typeHref(type) {
    return applyQueryParams(this.router.currentURL || "/admin", { type });
  }

  <template>
    <div
      class="admin-feature-category-list"
      {{didUpdate this.typeChanged @categoryType}}
    >
      <PluginOutlet
        @name="admin-category-management-type-tab"
        @outletArgs={{lazyHash
          categoryType=@categoryType
          categories=this.categories
        }}
      />

      <DFilterControls
        @additionalFiltersActive={{not this.isAllTypes}}
        @array={{this.listedCategories}}
        @dropdownOptions={{VISIBILITY_FILTER_OPTIONS}}
        @inputPlaceholder={{i18n
          "admin.config.category_management.filter_placeholder"
        }}
        @loading={{this.loading}}
        @noResultsMessage={{this.noResultsMessage}}
        @onDropdownFilterChange={{this.onVisibilityFilterChange}}
        @onResetFilters={{this.onResetFilters}}
        @onTextFilterChange={{this.onTextFilterChange}}
        @showNoResults={{and this.isAvailable (not this.showEmptyList)}}
      >
        <:additionalFilters>
          {{#if @types.length}}
            {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
            {{#if this.siteSettings.enable_new_select_controls}}
              <DSelect
                class="d-filter-controls__dropdown admin-feature-category-list__type-filter"
                @clearMode="never"
                @onChange={{@onChangeType}}
                @options={{this.typeOptions}}
                @texts={{hash
                  ariaLabel=(i18n
                    "admin.config.category_management.type_filter"
                  )
                }}
                @value={{@categoryType.id}}
                @variant="static"
              />
            {{else}}
              <DNativeSelect
                aria-label={{i18n
                  "admin.config.category_management.type_filter"
                }}
                class="d-filter-controls__dropdown admin-feature-category-list__type-filter"
                @includeNone={{false}}
                @onChange={{@onChangeType}}
                @value={{@categoryType.id}}
                as |select|
              >
                <select.Option @value={{ALL_TYPES}}>
                  {{i18n "admin.config.category_management.all_types"}}
                </select.Option>
                {{#each @types as |type|}}
                  <select.Option
                    @value={{type.id}}
                  >{{type.name}}</select.Option>
                {{/each}}
              </DNativeSelect>
            {{/if}}
          {{/if}}
        </:additionalFilters>

        <:aboveContent>
          {{#if this.isAvailable}}
            <DConditionalLoadingSpinner @condition={{this.loading}} />

            {{#if this.showEmptyList}}
              <p class="admin-feature-category-list__empty">
                {{this.noResultsMessage}}
              </p>
            {{/if}}
          {{else}}
            <PluginOutlet
              @name="admin-category-management-type-unavailable"
              @outletArgs={{lazyHash type=@categoryType}}
            >
              <div class="admin-feature-category-list__unavailable">
                {{i18n
                  "admin.config.category_management.types.unavailable"
                  categoryType=@categoryType.name
                }}
              </div>
            </PluginOutlet>
          {{/if}}
        </:aboveContent>

        <:content as |categories|>
          <AdminList
            class="admin-feature-category-list__table"
            @canLoadMore={{this.hasMore}}
            @itemKey="id"
            @items={{categories}}
            @loadingMore={{this.loadingMore}}
            @loadMore={{this.loadMore}}
          >
            <:head as |Header|>
              <Header>
                {{i18n "admin.config.category_management.table.category"}}
              </Header>
              <Header>
                {{i18n "admin.config.category_management.table.visibility"}}
              </Header>
              <Header>
                {{i18n "admin.config.category_management.table.topics"}}
              </Header>
              <Header />
            </:head>
            <:row as |category cell|>
              <cell.Overview
                @about={{this.truncatedDescription category}}
                @model={{concat category.slug "/" category.id}}
                @route="discovery.category"
              >
                <:name>
                  {{#if (ownBadge category)}}
                    {{dCategoryBadge
                      (ownBadge category)
                      (hash allowUncategorized=true hideParent=true)
                    }}
                  {{/if}}
                </:name>
                <:default>
                  {{#if (parentBadges category)}}
                    <div
                      class="d-table__overview-author admin-feature-category-list__parents"
                    >
                      {{#each (parentBadges category) as |badge|}}
                        {{dCategoryBadge badge (hash hideParent=true)}}
                      {{/each}}
                    </div>
                  {{/if}}
                </:default>
                <:badges>
                  {{#if this.isAllTypes}}
                    {{#each category.category_types as |type|}}
                      <cell.Badge
                        class="admin-feature-category-list__type-badge"
                        data-category-type={{type.id}}
                        title={{i18n
                          "admin.config.category_management.filter_by_type"
                        }}
                        @href={{this.typeHref type.id}}
                        {{on "click" (fn this.filterByType type.id)}}
                      >{{type.name}}</cell.Badge>
                    {{/each}}
                  {{/if}}
                </:badges>
              </cell.Overview>
              <cell.Detail
                class="admin-feature-category-list__visibility"
                @label={{i18n
                  "admin.config.category_management.table.visibility"
                }}
              >
                {{#if category.read_restricted}}
                  {{dIcon "lock"}}
                  {{i18n
                    "admin.config.category_management.visibility.restricted"
                  }}
                {{else}}
                  {{i18n "admin.config.category_management.visibility.public"}}
                {{/if}}
              </cell.Detail>
              <cell.Detail
                class="admin-feature-category-list__topic-count"
                @label={{i18n "admin.config.category_management.table.topics"}}
              >{{category.topic_count}}</cell.Detail>
              <cell.Controls>
                <DButton
                  class="btn-default btn-small admin-feature-category-list__open-settings"
                  @href={{category.edit_url}}
                  @label="admin.config.category_management.edit"
                  @title="admin.config.category_management.open_settings"
                />
              </cell.Controls>
            </:row>
          </AdminList>
        </:content>
      </DFilterControls>
    </div>
  </template>
}
