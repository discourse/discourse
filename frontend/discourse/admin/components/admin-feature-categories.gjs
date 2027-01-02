import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import AdminCategoryManagementList from "discourse/admin/components/admin-category-management-list";
import { allCategoriesType } from "discourse/admin/lib/category-management-types";
import PluginOutlet from "discourse/components/plugin-outlet";
import lazyHash from "discourse/helpers/lazy-hash";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";

// Spike: Discussions › Categories is today's category list; the
// category types (today's per-type pages) are a filter, in `?type=`.
export default class AdminFeatureCategories extends Component {
  @service site;

  allType = allCategoriesType();

  get types() {
    return this.site.category_types ?? [];
  }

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
              @label="admin.new_navigation.actions.add_category"
              @route="newCategory.setup"
            />
          </PluginOutlet>
        </:actions>
      </DPageSubheader>
      <AdminCategoryManagementList
        @categoryType={{this.categoryType}}
        @onChangeType={{this.changeType}}
        @types={{this.types}}
      />
    </div>
  </template>
}
