import Component from "@glimmer/component";
import AdminCategoryManagementList from "discourse/admin/components/admin-category-management-list";
import { allCategoriesType } from "discourse/admin/lib/category-management-types";
import DButton from "discourse/ui-kit/d-button";

// Spike: Talk together › Discussion › Categories is today's category list.
export default class AdminFeatureCategories extends Component {
  categoryType = allCategoriesType();

  <template>
    <div class="admin-feature-categories">
      <DButton
        class="btn-primary admin-feature-categories__new"
        @icon="plus"
        @label="admin.config.category_management.create_category"
        @route="newCategory.setup"
      />
      <AdminCategoryManagementList @categoryType={{this.categoryType}} />
    </div>
  </template>
}
