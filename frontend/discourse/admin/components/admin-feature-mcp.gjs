import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import AdminMcp from "discourse/admin/components/admin-mcp";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";

// Each tab loads what today's route loads, and renders today's MCP section.
const SECTIONS = {
  overview: { section: "overview", url: "/admin/mcp/overview.json" },
  capabilities: { section: "primitives", url: "/admin/mcp/capabilities.json" },
  access: { section: "access", url: "/admin/mcp/access.json" },
  "oauth-clients": { section: "clients", url: "/admin/mcp/clients.json" },
  authorizations: {
    section: "authorizations",
    url: "/admin/mcp/authorizations.json",
  },
  activity: { section: "activity", url: "/admin/mcp/activity.json" },
};

// Spike: Developers › MCP server tabs are today's MCP server pages.
export default class AdminFeatureMcp extends Component {
  @tracked model = null;

  page = SECTIONS[this.args.tab];

  constructor() {
    super(...arguments);
    this.load();
  }

  async load() {
    try {
      this.model = await ajax(this.page.url);
    } catch (error) {
      popupAjaxError(error);
    }
  }

  <template>
    <DConditionalLoadingSpinner @condition={{eq this.model null}}>
      <div class="admin-mcp">
        <AdminMcp @model={{this.model}} @section={{this.page.section}} />
      </div>
    </DConditionalLoadingSpinner>
  </template>
}
