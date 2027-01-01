import { service } from "@ember/service";
import { allCategoriesType } from "discourse/admin/lib/category-management-types";
import DiscourseRoute from "discourse/routes/discourse";
import { i18n } from "discourse-i18n";

export default class AdminConfigCategoryManagementTypeRoute extends DiscourseRoute {
  @service site;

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
