import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import didUpdate from "@ember/render-modifiers/modifiers/did-update";
import { LinkTo } from "@ember/routing";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import moment from "moment";
import DashboardSkeleton from "discourse/admin/components/dashboard/skeleton";
import DashboardFilterRequest, {
  sameCategoryIds,
} from "discourse/admin/lib/dashboard-filter-request";
import { ajax } from "discourse/lib/ajax";
import { number } from "discourse/lib/formatter";
import Category from "discourse/models/category";
import MultipleCategoriesSelector from "discourse/select-kit/components/multiple-categories-selector";
import dCategoryBadge from "discourse/ui-kit/helpers/d-category-badge";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import DSelectCategory from "discourse/ui-kit/select/recipes/categories/d-select-category";
import I18n, { i18n } from "discourse-i18n";

const MAX_CATEGORIES = 10;

/**
 * @typedef {{
 *   category_id: number,
 *   name: string,
 *   color: string,
 *   slug: string,
 *   topics: number,
 *   posts: number,
 *   page_views: number,
 *   share: number,
 *   share_change: number,
 *   share_formatted: string,
 *   share_change_formatted: string
 * }} CategoryActivityRow
 */
export default class ActivityByCategory extends Component {
  @service currentUser;
  @service siteSettings;
  @service toasts;

  @tracked selectedCategoryIds = [];

  @tracked sortBy = "share";
  @tracked sortDir = "desc";

  filterRequest = new DashboardFilterRequest();

  constructor() {
    super(...arguments);

    const ids =
      this.args.activity?.category_ids ??
      (this.args.activity?.rows ?? []).map((row) => row.category_id);

    this.selectedCategoryIds = ids;
  }

  /**
   * The held categories the site has loaded, for the legacy selector.
   *
   * TODO (select-kit-replacement-cleanup): Remove with the legacy selector.
   *
   * @returns {Category[]}
   */
  get selectedCategories() {
    return Category.findByIds(this.selectedCategoryIds);
  }

  /** @returns {CategoryActivityRow[]} */
  get activityRows() {
    return this.filterRequest.response
      ? (this.filterRequest.response.report?.data ?? [])
      : (this.args.activity?.rows ?? []);
  }

  get rows() {
    const rows = this.activityRows;
    const decorated = rows.map((row) => {
      const category = Category.findById(row.category_id);
      const categorySlug = category
        ? Category.slugFor(category, ":")
        : row.slug;

      return {
        ...row,
        category,
        topicsFormatted: I18n.toNumber(row.topics, { precision: 0 }),
        postsFormatted: I18n.toNumber(row.posts, { precision: 0 }),
        pageViewsFormatted: number(row.page_views),
        topicsQuery: this.#topicQuery(categorySlug, "created"),
        postsQuery: this.#topicQuery(categorySlug, "activity"),
        changeClass:
          row.share_change > 0 ? "--pos" : row.share_change < 0 ? "--neg" : "",
        swatchStyle: trustHTML(
          `background-color: #${this.#safeHex(row.color)}`
        ),
      };
    });

    const direction = this.sortDir === "asc" ? 1 : -1;
    return decorated.sort((a, b) => {
      const av = a[this.sortBy] ?? 0;
      const bv = b[this.sortBy] ?? 0;
      return av === bv ? 0 : av > bv ? direction : -direction;
    });
  }

  get hasData() {
    return this.activityRows.length > 0;
  }

  @action
  onCategoriesChange(categories) {
    this.onCategoryIdsChange(categories.map((c) => c.id));
  }

  @action
  onCategoryIdsChange(ids) {
    this.selectedCategoryIds = ids;
    this.refetch();
    this.#persistSelection();
  }

  @action
  onPeriodChange() {
    if (
      sameCategoryIds(
        this.selectedCategoryIds,
        this.args.activity?.category_ids
      )
    ) {
      this.filterRequest.reset();
    } else {
      this.refetch();
    }
  }

  @action
  updateSort(field) {
    if (this.sortBy === field) {
      this.sortDir = this.sortDir === "desc" ? "asc" : "desc";
    } else {
      this.sortBy = field;
      this.sortDir = "desc";
    }
  }

  @action
  refetch() {
    const data = {
      start_date: this.args.startDate?.toISOString().slice(0, 10),
      end_date: this.args.endDate?.toISOString().slice(0, 10),
    };
    const ids = this.selectedCategoryIds;
    if (ids.length > 0) {
      data.filters = { category_ids: ids.join(",") };
    }

    return this.filterRequest.load(
      "/admin/reports/activity_by_category.json",
      data
    );
  }

  #safeHex(color) {
    return /^[0-9a-fA-F]{6}$/.test(color) ? color : "cccccc";
  }

  #topicQuery(categorySlug, dateFilter) {
    const terms = [];

    if (this.args.startDate) {
      terms.push(
        `${dateFilter}-after:${moment(this.args.startDate).format("YYYY-MM-DD")}`
      );
    }
    if (this.args.endDate) {
      terms.push(
        `${dateFilter}-before:${moment(this.args.endDate)
          .add(1, "day")
          .format("YYYY-MM-DD")}`
      );
    }
    terms.push(`=category:${categorySlug}`);

    return { q: terms.join(" ") };
  }

  #persistSelection() {
    if (!this.currentUser?.admin) {
      return;
    }

    ajax(
      "/admin/dashboard/sections/engagement/settings/activity_by_category.json",
      {
        type: "PUT",
        contentType: "application/json",
        data: JSON.stringify({
          category_ids: this.selectedCategoryIds,
        }),
      }
    ).catch(() => {
      this.toasts.error({
        duration: "short",
        data: {
          message: i18n(
            "admin.dashboard.sections.engagement.activity_by_category.save_error"
          ),
        },
      });
    });
  }

  <template>
    <div
      class="db-activity"
      {{didUpdate this.onPeriodChange @startDate @endDate}}
    >
      <div class="db-section__row-block-header">
        <LinkTo
          class="db-section__row-block-title --label"
          @model="activity_by_category"
          @route="adminReports.show"
        >
          {{i18n
            "admin.dashboard.sections.engagement.activity_by_category.title"
          }}
        </LinkTo>

        {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
        {{#if this.siteSettings.enable_new_select_controls}}
          <DSelectCategory
            @maximum={{MAX_CATEGORIES}}
            @maxVisibleChips={{2}}
            @multiple={{true}}
            @onChange={{this.onCategoryIdsChange}}
            @showAncestors={{true}}
            @value={{this.selectedCategoryIds}}
          />
        {{else}}
          <MultipleCategoriesSelector
            @categories={{this.selectedCategories}}
            @onChange={{this.onCategoriesChange}}
            @options={{hash
              maximum=MAX_CATEGORIES
              showAncestorsInSelectedChoice=true
            }}
          />
        {{/if}}
      </div>

      {{#if this.filterRequest.rateLimited}}
        <DashboardSkeleton
          @loading={{this.filterRequest.loading}}
          @retry={{this.refetch}}
          @title={{i18n
            "admin.dashboard.sections.engagement.activity_by_category.title"
          }}
        />
      {{else if this.hasData}}
        <div class="db-activity__table-scroll-container">
          <table class="db-activity-table">
            <thead>
              <tr>
                <th class="db-activity-table__col-category">
                  {{i18n
                    "admin.dashboard.sections.engagement.activity_by_category.category"
                  }}
                </th>
                <th
                  aria-sort={{if
                    (eq this.sortBy "topics")
                    (if (eq this.sortDir "asc") "ascending" "descending")
                    "none"
                  }}
                  class="db-activity-table__col-number"
                >
                  <button
                    class="db-activity-table__sort-button"
                    type="button"
                    {{on "click" (fn this.updateSort "topics")}}
                  >
                    {{i18n
                      "admin.dashboard.sections.engagement.activity_by_category.topics"
                    }}
                    {{dIcon
                      (if (eq this.sortDir "asc") "chevron-up" "chevron-down")
                      class=(if (eq this.sortBy "topics") "" "is-hidden")
                    }}
                  </button>
                </th>
                <th
                  aria-sort={{if
                    (eq this.sortBy "posts")
                    (if (eq this.sortDir "asc") "ascending" "descending")
                    "none"
                  }}
                  class="db-activity-table__col-number"
                >
                  <button
                    class="db-activity-table__sort-button"
                    type="button"
                    {{on "click" (fn this.updateSort "posts")}}
                  >
                    {{i18n
                      "admin.dashboard.sections.engagement.activity_by_category.posts"
                    }}
                    {{dIcon
                      (if (eq this.sortDir "asc") "chevron-up" "chevron-down")
                      class=(if (eq this.sortBy "posts") "" "is-hidden")
                    }}
                  </button>
                </th>
                <th
                  aria-sort={{if
                    (eq this.sortBy "page_views")
                    (if (eq this.sortDir "asc") "ascending" "descending")
                    "none"
                  }}
                  class="db-activity-table__col-number"
                >
                  <button
                    class="db-activity-table__sort-button"
                    type="button"
                    {{on "click" (fn this.updateSort "page_views")}}
                  >
                    {{i18n
                      "admin.dashboard.sections.engagement.activity_by_category.page_views"
                    }}
                    {{dIcon
                      (if (eq this.sortDir "asc") "chevron-up" "chevron-down")
                      class=(if (eq this.sortBy "page_views") "" "is-hidden")
                    }}
                  </button>
                </th>
                <th
                  aria-sort={{if
                    (eq this.sortBy "share")
                    (if (eq this.sortDir "asc") "ascending" "descending")
                    "none"
                  }}
                  class="db-activity-table__col-number"
                >
                  <button
                    class="db-activity-table__sort-button"
                    type="button"
                    {{on "click" (fn this.updateSort "share")}}
                  >
                    {{i18n
                      "admin.dashboard.sections.engagement.activity_by_category.share"
                    }}
                    {{dIcon
                      (if (eq this.sortDir "asc") "chevron-up" "chevron-down")
                      class=(if (eq this.sortBy "share") "" "is-hidden")
                    }}
                  </button>
                </th>
                <th
                  aria-sort={{if
                    (eq this.sortBy "share_change")
                    (if (eq this.sortDir "asc") "ascending" "descending")
                    "none"
                  }}
                  class="db-activity-table__col-number"
                >
                  <button
                    class="db-activity-table__sort-button"
                    type="button"
                    {{on "click" (fn this.updateSort "share_change")}}
                  >
                    {{i18n
                      "admin.dashboard.sections.engagement.activity_by_category.vs_prior"
                    }}
                    {{dIcon
                      (if (eq this.sortDir "asc") "chevron-up" "chevron-down")
                      class=(if (eq this.sortBy "share_change") "" "is-hidden")
                    }}
                  </button>
                </th>
              </tr>
            </thead>
            <tbody>
              {{#each this.rows as |row|}}
                <tr>
                  <td class="db-activity-table__cell-category">
                    {{#if row.category}}
                      {{dCategoryBadge
                        row.category
                        ancestors=row.category.predecessors
                        hideParent=true
                      }}
                    {{else}}
                      <span
                        aria-hidden="true"
                        class="db-activity-table__swatch"
                        style={{row.swatchStyle}}
                      ></span>
                      {{row.name}}
                    {{/if}}
                  </td>
                  <td class="db-activity-table__cell-number">
                    <LinkTo
                      @query={{row.topicsQuery}}
                      @route="discovery.filter"
                    >
                      {{row.topicsFormatted}}
                    </LinkTo>
                  </td>
                  <td class="db-activity-table__cell-number">
                    <LinkTo @query={{row.postsQuery}} @route="discovery.filter">
                      {{row.postsFormatted}}
                    </LinkTo>
                  </td>
                  <td
                    class="db-activity-table__cell-number"
                  >{{row.pageViewsFormatted}}</td>
                  <td
                    class="db-activity-table__cell-number"
                  >{{row.share_formatted}}</td>
                  <td
                    class="db-activity-table__cell-number db-delta
                      {{row.changeClass}}"
                  >{{row.share_change_formatted}}</td>
                </tr>
              {{/each}}
            </tbody>
          </table>
        </div>
      {{else}}
        <p class="db-activity__empty">
          {{i18n
            "admin.dashboard.sections.engagement.activity_by_category.empty"
          }}
        </p>
      {{/if}}
    </div>
  </template>
}
