import { ajax } from "discourse/lib/ajax";
import DiscourseRoute from "discourse/routes/discourse";

// The access list lives in Developers › MCP server › Access; the new and
// edit pages read the rules loaded here.
export default class AdminConfigMcpAccessRoute extends DiscourseRoute {
  model() {
    return ajax("/admin/mcp/access.json");
  }
}
