import { ajax } from "discourse/lib/ajax";
import Group from "discourse/models/group";
import DiscourseRoute from "discourse/routes/discourse";

export default class ExternalAgentNewRoute extends DiscourseRoute {
  async model() {
    const agents = this.modelFor("adminPlugins.show.discourse-ai-agents");
    const [{ bot_candidates: bots, ai_bot_feature: feature }, groups] =
      await Promise.all([
        ajax("/admin/plugins/discourse-ai/ai-agents/bot-candidates.json"),
        Group.findAll({ include_everyone: true }),
      ]);
    return { agents, bots, feature, groups };
  }
}
