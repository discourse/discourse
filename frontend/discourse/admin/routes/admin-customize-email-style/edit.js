import { action } from "@ember/object";
import Route from "@ember/routing/route";
import { service } from "@ember/service";
import { confirmLeavingUnsavedEmailStyle } from "discourse/admin/lib/email-style-unsaved-changes";

export default class AdminCustomizeEmailStyleEditRoute extends Route {
  @service dialog;

  model(params) {
    return {
      model: this.modelFor("adminCustomizeEmailStyle"),
      fieldName: params.field_name,
    };
  }

  setupController(controller, model) {
    controller.setProperties({
      fieldName: model.fieldName,
      model: model.model,
    });
    this._shouldAlertUnsavedChanges = true;
  }

  @action
  willTransition(transition) {
    if (
      this.get("controller.model.changed") &&
      this._shouldAlertUnsavedChanges &&
      transition.intent.name !== this.routeName
    ) {
      confirmLeavingUnsavedEmailStyle(this.dialog, transition, () => {
        this._shouldAlertUnsavedChanges = false;
      });
    }
  }
}
