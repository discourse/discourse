import { service } from "@ember/service";
import DiscourseRoute from "discourse/routes/discourse";

export default class NewCategoryTabs extends DiscourseRoute {
  @service categoryTypeChooser;
  @service router;

  controllerName = "edit-category.tabs";

  templateName = "edit-category.tabs";

  beforeModel() {
    if (!this.categoryTypeChooser.hasCompletedSetup) {
      this.router.replaceWith("newCategory.setup");
    }
  }

  model() {
    return this.modelFor("newCategory");
  }

  setupController(controller, model, transition) {
    super.setupController(...arguments);

    const { type, count } = this.categoryTypeChooser.currentSelection;
    const defaults = this.categoryTypeChooser.defaultsFor(
      type.id,
      model.parent_category_id
    );
    model.setProperties({ categoryTypes: { [type.id]: type }, ...defaults });

    if (!count) {
      type.configuration_schema.general_category_settings?.forEach(
        (setting) => {
          if (!Object.hasOwn(defaults, setting.key)) {
            model.set(setting.key, setting.default);
          }
        }
      );
    }

    const selectedTab = transition.to.params.tab;
    controller.setProperties({
      parentParams: {},
      showTooltip: false,
    });
    controller.initFormData();
    controller.setSelectedTab(selectedTab);
  }
}
