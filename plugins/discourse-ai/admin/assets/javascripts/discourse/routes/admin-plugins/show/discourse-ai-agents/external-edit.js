import { service } from "@ember/service";
import { ajax } from "discourse/lib/ajax";
import Group from "discourse/models/group";
import DiscourseRoute from "discourse/routes/discourse";

export default class ExternalAgentEditRoute extends DiscourseRoute {
  @service router;

  async model({ id }, transition) {
    const generatedApiKey = transition.data.generatedApiKey?.key;
    delete transition.data.generatedApiKey;
    const agents = this.modelFor("adminPlugins.show.discourse-ai-agents");
    const [{ ai_agent: agent, ai_bot_feature: feature }, groups] =
      await Promise.all([
        ajax(`/admin/plugins/discourse-ai/ai-agents/${id}/external.json`),
        Group.findAll({ include_everyone: true }),
      ]);
    return { agent, agents, feature, groups, generatedApiKey };
  }

  redirect({ agent }) {
    if (!agent.external_bot) {
      const route = "adminPlugins.show.discourse-ai-agents.edit";
      this.router.replaceWith(route, agent.id);
    }
  }
}
