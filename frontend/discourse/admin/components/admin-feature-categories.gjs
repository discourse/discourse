import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import AdminCategoryManagementList from "discourse/admin/components/admin-category-management-list";
import { allCategoriesType } from "discourse/admin/lib/category-management-types";
import DButton from "discourse/ui-kit/d-button";
import DNativeSelect from "discourse/ui-kit/d-native-select";
import { i18n } from "discourse-i18n";

/**
 * Today's category list in the Categories feature tab. The category types
 * (today's per-type pages) are a filter, kept in the tab's `?type=`.
 */
export default class AdminFeatureCategories extends Component {
  @service site;

  allType = allCategoriesType();

  get types() {
    return [this.allType, ...(this.site.category_types ?? [])];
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
      <div class="admin-feature-categories__controls">
        {{#if this.site.category_types.length}}
          <DNativeSelect
            aria-label={{i18n "admin.config.category_management.type_filter"}}
            class="admin-feature-categories__type"
            @includeNone={{false}}
            @onChange={{this.changeType}}
            @value={{this.categoryType.id}}
            as |select|
          >
            {{#each this.types as |type|}}
              <select.Option @value={{type.id}}>{{type.name}}</select.Option>
            {{/each}}
          </DNativeSelect>
        {{/if}}
        <DButton
          class="btn-primary admin-feature-categories__new"
          @icon="plus"
          @label="admin.config.category_management.create_category"
          @route="newCategory.setup"
        />
      </div>
      <AdminCategoryManagementList @categoryType={{this.categoryType}} />
    </div>
  </template>
}
