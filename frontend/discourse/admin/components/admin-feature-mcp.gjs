import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import AdminMcp from "discourse/admin/components/admin-mcp";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";

// Each tab loads what today's route loads and renders today's MCP section.
const PAGES = {
  capabilities: { section: "primitives", url: "/admin/mcp/capabilities.json" },
  access: { section: "access", url: "/admin/mcp/access.json" },
  "oauth-clients": { section: "clients", url: "/admin/mcp/clients.json" },
  authorizations: {
    section: "authorizations",
    url: "/admin/mcp/authorizations.json",
  },
  activity: { section: "activity", url: "/admin/mcp/activity.json" },
};

/**
 * Today's MCP server pages (/admin/config/mcp/capabilities, …/access,
 * …/clients, …/authorizations, …/activity) in the MCP server feature's tabs.
 */
export default class AdminFeatureMcp extends Component {
  @tracked model = null;

  page = PAGES[this.args.tab.id];

  constructor() {
    super(...arguments);
    this.#load();
  }

  get loading() {
    return this.model === null;
  }

  async #load() {
    try {
      this.model = await ajax(this.page.url);
    } catch (error) {
      popupAjaxError(error);
    }
  }

  <template>
    <DConditionalLoadingSpinner @condition={{this.loading}}>
      <div class="admin-mcp">
        <AdminMcp @model={{this.model}} @section={{this.page.section}} />
      </div>
    </DConditionalLoadingSpinner>
  </template>
}
