import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import Themes from "discourse/admin/components/admin-config-areas/themes";
import AdminLoadedContent from "discourse/admin/components/admin-loaded-content";
import { loadConfigThemes } from "discourse/admin/lib/config-themes";

// Spike: Themes & components › Themes is the themes page, in the tab.
// `?repoUrl=&repoName=` (theme install links) open the install modal.
export default class AdminFeatureThemes extends Component {
  @tracked themes = null;

  @action
  async load() {
    this.themes = await loadConfigThemes();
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
