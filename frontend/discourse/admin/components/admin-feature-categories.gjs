import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import AdminCategoryManagementList from "discourse/admin/components/admin-category-management-list";
import { allCategoriesType } from "discourse/admin/lib/category-management-types";
import ComboBox from "discourse/select-kit/components/combo-box";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
import { i18n } from "discourse-i18n";

// Spike: Spaces › Discussion › Categories is today's category list; the
// category types (today's per-type pages) are a filter, in `?type=`.
export default class AdminFeatureCategories extends Component {
  @service site;

  allType = allCategoriesType();

  get types() {
    return [this.allType, ...(this.site.category_types ?? [])];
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
          <actions.Primary
            class="admin-feature-categories__new"
            @icon="plus"
            @label="admin.config.category_management.create_category"
            @route="newCategory.setup"
          />
        </:actions>
      </DPageSubheader>
      <div class="admin-feature-categories__controls">
        {{#if this.site.category_types.length}}
          <ComboBox
            class="admin-feature-categories__type"
            @content={{this.types}}
            @onChange={{this.changeType}}
            @options={{hash
              headerAriaLabel=(i18n
                "admin.config.category_management.type_filter"
              )
            }}
            @value={{this.categoryType.id}}
          />
        {{/if}}
      </div>
      <AdminCategoryManagementList @categoryType={{this.categoryType}} />
    </div>
  </template>
}
