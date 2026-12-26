import { service } from "@ember/service";
import DiscourseRoute from "discourse/routes/discourse";

export default class DiscourseAiToolsMcpServerEditRoute extends DiscourseRoute {
  @service router;

  model(params) {
    const toolsModel = this.modelFor("adminPlugins.show.discourse-ai-tools");
    const id = parseInt(params.id, 10);

    const record = toolsModel.mcpServers.content.find(
      (server) => server.id === id
    );

    if (!record) {
      return this.router.replaceWith("/404");
    }

    return record;
  }

  setupController(controller) {
    super.setupController(...arguments);
    const toolsModel = this.modelFor("adminPlugins.show.discourse-ai-tools");
    controller.set("allMcpServers", toolsModel.mcpServers);
    controller.set("secrets", toolsModel.mcpServers.resultSetMeta.ai_secrets);
  }
}
