import { service } from "@ember/service";
import DiscourseRoute from "discourse/routes/discourse";

export default class AdminPluginsShowDiscourseAiAgentsEdit extends DiscourseRoute {
  @service router;

  queryParams = {
    source: {},
  };

  async model(params) {
    const allAgents = this.modelFor("adminPlugins.show.discourse-ai-agents");
    const id = parseInt(params.id, 10);
    return allAgents.content.find((item) => item.id === id);
  }

  redirect(model) {
    if (model?.external_bot) {
      this.router.replaceWith(
        "adminPlugins.show.discourse-ai-agents.external-edit",
        model.id
      );
    }
  }

  setupController(controller, model) {
    super.setupController(controller, model);
    controller.set(
      "allAgents",
      this.modelFor("adminPlugins.show.discourse-ai-agents")
    );
  }
}
