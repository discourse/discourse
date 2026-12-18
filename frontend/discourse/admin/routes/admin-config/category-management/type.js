import { service } from "@ember/service";
import { allCategoriesType } from "discourse/admin/lib/category-management-types";
import FeatureTabRedirectRoute from "discourse/admin/lib/feature-tab-redirect-route";
import { i18n } from "discourse-i18n";

// All categories open Talk together › Discussion › Categories; a category
// type's list (no tab shows it) stays on today's page.
export default class AdminConfigCategoryManagementTypeRoute extends FeatureTabRedirectRoute {
  @service site;

  ownPageOnly = true;

  model(params) {
    if (params.category_type_id === "all") {
      return allCategoriesType();
    }

    return this.site.category_types.find(
      (type) => type.id === params.category_type_id
    );
  }

  titleToken() {
    const categoryTypeId = this.paramsFor(
      "adminConfig.categoryManagement.type"
    ).category_type_id;

    if (categoryTypeId === "all") {
      return i18n("admin.config.category_management.types.all.title");
    }

    return this.site.category_types.find((type) => type.id === categoryTypeId)
      ?.title;
  }
}
