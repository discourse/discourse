import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import AdminFeatureCategoryList from "discourse/admin/components/admin-feature-category-list";
import { allCategoriesType } from "discourse/admin/lib/category-management-types";
import PluginOutlet from "discourse/components/plugin-outlet";
import lazyHash from "discourse/helpers/lazy-hash";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";

/**
 * Today's category list in the Categories feature tab. The category types
 * (today's per-type pages) are a filter, kept in the tab's `?type=`.
 */
export default class AdminFeatureCategories extends Component {
  @service site;

  allType = allCategoriesType();

  get types() {
    return this.site.category_types ?? [];
  }

  // An unknown type (a plugin that's gone) lists all categories.
  get categoryType() {
    const id = this.args.queryParams?.type;
    return this.types.find((type) => type.id === id) ?? this.allType;
  }

  @action
  changeType(id) {
    this.args.onChangeQueryParams?.({
      type: id === this.allType.id ? null : id,
    });
  }

  <template>
    <div class="admin-feature-categories">
      <DPageSubheader>
        <:actions as |actions|>
          <PluginOutlet
            @name="admin-category-management-create"
            @outletArgs={{lazyHash actions=actions}}
          >
            <actions.Primary
              class="admin-feature-categories__new"
              @icon="plus"
              @label="admin.config.category_management.add_category"
              @route="newCategory.setup"
            />
          </PluginOutlet>
        </:actions>
      </DPageSubheader>
      <AdminFeatureCategoryList
        @categoryType={{this.categoryType}}
        @onChangeType={{this.changeType}}
        @types={{this.types}}
      />
    </div>
  </template>
}
