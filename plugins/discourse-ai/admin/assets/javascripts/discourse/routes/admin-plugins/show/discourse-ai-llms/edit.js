import { service } from "@ember/service";
import DiscourseRoute from "discourse/routes/discourse";

export default class AdminPluginsShowDiscourseAiLlmsEdit extends DiscourseRoute {
  @service router;

  async model(params) {
    const id = parseInt(params.id, 10);
    const allLlms = this.modelFor("adminPlugins.show.discourse-ai-llms");
    const record = allLlms.content.find((item) => item.id === id);

    if (!record) {
      return this.router.replaceWith("/404");
    }

    record.provider_params = record.provider_params || {};
    return record;
  }

  setupController(controller, model) {
    super.setupController(controller, model);
    controller.set(
      "allLlms",
      this.modelFor("adminPlugins.show.discourse-ai-llms")
    );
  }
}
