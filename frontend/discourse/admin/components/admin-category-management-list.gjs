import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { concat } from "@ember/helper";
import { action } from "@ember/object";
import didUpdate from "@ember/render-modifiers/modifiers/did-update";
import { service } from "@ember/service";
import AdminList from "discourse/admin/components/admin-list";
import PluginOutlet from "discourse/components/plugin-outlet";
import lazyHash from "discourse/helpers/lazy-hash";
import { ajax } from "discourse/lib/ajax";
import { availableCategoryType } from "discourse/lib/category-type-utils";
import discourseDebounce from "discourse/lib/debounce";
import { INPUT_DELAY } from "discourse/lib/environment";
import { applyQueryParams } from "discourse/lib/url";
import DButton from "discourse/ui-kit/d-button";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DFilterControls from "discourse/ui-kit/d-filter-controls";
import DNativeSelect from "discourse/ui-kit/d-native-select";
import dCategoryBadge from "discourse/ui-kit/helpers/d-category-badge";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";

const PAGE_SIZE = 50;
const ALL_TYPES = "all";
const DESCRIPTION_MAX_LENGTH = 500;
const VISIBILITY_FILTER_OPTIONS = [
  {
    value: "all",
    label: i18n("admin.config.category_management.visibility_filter.all"),
  },
  {
    value: "public",
    label: i18n("admin.config.category_management.visibility_filter.public"),
  },
  {
    value: "restricted",
    label: i18n(
      "admin.config.category_management.visibility_filter.restricted"
    ),
  },
];

const ownBadge = (category) => category.badge_chain.at(-1);
const parentBadges = (category) => category.badge_chain.slice(0, -1);

/**
 * The categories of a type, in the shape of the admin lists (AdminList).
 *
 * @param {Object} categoryType - the type to list, or allCategoriesType()
 * @param {Array} [types] - the types to filter by
 * @param {(id: string) => void} [onChangeType]
 */
export default class AdminCategoryManagementList extends Component {
  @service router;
  @service siteSettings;

  @tracked categories = [];
  @tracked loading = true;
  @tracked loadingMore = false;
  @tracked filter;
  @tracked visibilityFilter;

  page = 0;
  hasMore = false;

  constructor() {
    super(...arguments);
    this.load();
  }

  get noResultsMessage() {
    return this.isAllTypes
      ? i18n("admin.config.category_management.no_categories")
      : i18n("admin.config.category_management.no_results", {
          type: this.args.categoryType.name,
        });
  }

  get isAvailable() {
    return availableCategoryType(this.args.categoryType);
  }

  get listedCategories() {
    return this.isAvailable ? this.categories : [];
  }

  get showEmptyList() {
    return (
      this.isAvailable &&
      !this.loading &&
      !this.filter &&
      !this.visibilityFilter &&
      this.categories.length === 0
    );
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

  get isAllTypes() {
    return this.args.categoryType.id === ALL_TYPES;
  }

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
  onTextFilterChange(event) {
    this.loading = true;
    this.filter = event.target.value;
    this.page = 0;
    discourseDebounce(this, this.load, INPUT_DELAY);
  }

  @action
  onVisibilityFilterChange(value) {
    this.loading = true;
    this.visibilityFilter = value === "all" ? null : value;
    this.page = 0;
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

  @action
  async load({ append = false } = {}) {
    try {
      const data = await ajax("/admin/config/category-management/categories", {
        data: {
          type: this.args.categoryType.id,
          filter: this.filter,
          visibility: this.visibilityFilter,
          page: this.page,
          per_page: PAGE_SIZE,
        },
      });

      if (append) {
        this.categories = [...this.categories, ...data.categories];
      } else {
        this.categories = data.categories;
      }

      this.hasMore = data.has_more;
    } finally {
      this.loading = false;
    }
  }

  @action
  async loadMore() {
    if (this.loadingMore || !this.hasMore) {
      return;
    }

    this.page += 1;
    this.loadingMore = true;

    try {
      await this.load({ append: true });
    } finally {
      this.loadingMore = false;
    }
  }

  truncatedDescription(category) {
    const description = category.description_text || "";

    if (description.length <= DESCRIPTION_MAX_LENGTH) {
      return description;
    }

    return `${description.slice(0, DESCRIPTION_MAX_LENGTH - 3).trimEnd()}...`;
  }

  <template>
    <div
      class="admin-category-management-list"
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
                class="d-filter-controls__dropdown admin-category-management-list__type-filter"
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
                class="d-filter-controls__dropdown admin-category-management-list__type-filter"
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
              <p class="admin-category-management-list__empty">
                {{this.noResultsMessage}}
              </p>
            {{/if}}
          {{else}}
            <PluginOutlet
              @name="admin-category-management-type-unavailable"
              @outletArgs={{lazyHash type=@categoryType}}
            >
              <div class="admin-category-management-list__unavailable">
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
            class="admin-category-management-list__table"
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
                      class="d-table__overview-author admin-category-management-list__parents"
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
                        class="admin-category-management-list__type-badge"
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
                class="admin-category-management-list__visibility"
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
                class="admin-category-management-list__topic-count"
                @label={{i18n "admin.config.category_management.table.topics"}}
              >{{category.topic_count}}</cell.Detail>
              <cell.Controls>
                <DButton
                  class="btn-default btn-small admin-category-management-list__open-settings"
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
