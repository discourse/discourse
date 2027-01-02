import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import AdminLoadedContent from "discourse/admin/components/admin-loaded-content";
import AdminMcp from "discourse/admin/components/admin-mcp";
import { ajax } from "discourse/lib/ajax";

// Each tab loads what today's route loads, and renders today's MCP section.
// Overview is the shared Overview tab (AdminFeatureOverview).
const SECTIONS = {
  capabilities: { section: "primitives", url: "/admin/mcp/capabilities.json" },
  access: { section: "access", url: "/admin/mcp/access.json" },
  "oauth-clients": { section: "clients", url: "/admin/mcp/clients.json" },
  authorizations: {
    section: "authorizations",
    url: "/admin/mcp/authorizations.json",
  },
  activity: { section: "activity", url: "/admin/mcp/activity.json" },
};

// Spike: MCP server tabs are today's MCP server pages.
export default class AdminFeatureMcp extends Component {
  @tracked model = null;

  page = SECTIONS[this.args.tab];

  @action
  async load() {
    this.model = await ajax(this.page.url);
  }

  <template>
    <AdminLoadedContent @load={{this.load}} @loaded={{this.model}}>
      <div class="admin-mcp">
        <AdminMcp @model={{this.model}} @section={{this.page.section}} />
      </div>
    </AdminLoadedContent>
  </template>
}
