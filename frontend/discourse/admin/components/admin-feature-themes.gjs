import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import Themes from "discourse/admin/components/admin-config-areas/themes";
import { loadConfigThemes } from "discourse/admin/lib/config-themes";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";

// Spike: Themes & components › Themes is the themes page, in the tab.
// `?repoUrl=&repoName=` (theme install links) open the install modal.
export default class AdminFeatureThemes extends Component {
  @tracked themes = null;

  constructor() {
    super(...arguments);
    this.load();
  }

  async load() {
    try {
      this.themes = await loadConfigThemes();
    } catch (error) {
      popupAjaxError(error);
    }
  }

  <template>
    <DConditionalLoadingSpinner @condition={{eq this.themes null}}>
      <Themes
        @repoName={{@queryParams.repoName}}
        @repoUrl={{@queryParams.repoUrl}}
        @themes={{this.themes}}
      />
    </DConditionalLoadingSpinner>
  </template>
}
