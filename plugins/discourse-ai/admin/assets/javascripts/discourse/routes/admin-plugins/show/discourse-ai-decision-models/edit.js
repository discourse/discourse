import { service } from "@ember/service";
import DiscourseRoute from "discourse/routes/discourse";

export default class AdminPluginsShowDiscourseAiDecisionModelsEdit extends DiscourseRoute {
  @service router;

  model(params) {
    const id = parseInt(params.id, 10);
    const record = this.modelFor(
      "adminPlugins.show.discourse-ai-decision-models"
    ).content.find((decisionModel) => decisionModel.id === id);

    if (!record) {
      return this.router.replaceWith("/404");
    }

    return record;
  }

  setupController(controller, model) {
    super.setupController(controller, model);
    controller.set(
      "allDecisionModels",
      this.modelFor("adminPlugins.show.discourse-ai-decision-models")
    );
  }
}
