import DiscourseRoute from "discourse/routes/discourse";
import { i18n } from "discourse-i18n";

// MCP server's lists live in Developers › MCP server; the child routes are
// their redirects and today's access and OAuth client pages.
export default class AdminConfigMcpRoute extends DiscourseRoute {
  titleToken() {
    return i18n("admin.config.mcp.title");
  }
}
