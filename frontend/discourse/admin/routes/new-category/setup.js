import { service } from "@ember/service";
import { ajax } from "discourse/lib/ajax";
import DiscourseRoute from "discourse/routes/discourse";
import { i18n } from "discourse-i18n";

export default class NewCategorySetup extends DiscourseRoute {
  @service categoryTypeChooser;
  @service router;

  async model() {
    return await ajax("/categories/types");
  }

  afterModel(model) {
    this.categoryTypeChooser.allTypes = model.types;
    this.categoryTypeChooser.nameConflicts = model.name_conflicts ?? {};

    if (this.categoryTypeChooser.allTypes.length === 1) {
      const type = this.categoryTypeChooser.allTypes[0];
      this.categoryTypeChooser.choose(type, model.counts[type.id]);
      this.router.transitionTo("newCategory.tabs", "general");
    }
  }

  titleToken() {
    return i18n("category.create");
  }
}
