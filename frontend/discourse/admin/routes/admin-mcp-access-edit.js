import { ajax } from "discourse/lib/ajax";
import DiscourseRoute from "discourse/routes/discourse";

export default class AdminMcpAccessEditRoute extends DiscourseRoute {
  async model({ group_id }) {
    const model = await ajax("/admin/mcp/access.json");
    model.access_rule = model.access_rules.find(
      (rule) => rule.group_id.toString() === group_id
    );
    return model;
  }
}
