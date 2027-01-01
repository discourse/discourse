import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import Themes from "discourse/admin/components/admin-config-areas/themes";
import AdminLoadedContent from "discourse/admin/components/admin-loaded-content";
import { loadConfigThemes } from "discourse/admin/lib/config-themes";

/**
 * Themes & components › Themes in its feature tab: today's themes page. A
 * theme install link's `repoUrl` and `repoName` (today's names) in the tab's
 * query params open the install modal, as on today's page.
 */
export default class AdminFeatureThemes extends Component {
  @tracked themes = null;

  @action
  async load() {
    const themes = await loadConfigThemes();
    if (!this.isDestroying) {
      this.themes = themes;
    }
  }

  <template>
    <AdminLoadedContent @load={{this.load}} @loaded={{this.themes}}>
      <Themes
        @repoName={{@queryParams.repoName}}
        @repoUrl={{@queryParams.repoUrl}}
        @themes={{this.themes}}
      />
    </AdminLoadedContent>
  </template>
}
