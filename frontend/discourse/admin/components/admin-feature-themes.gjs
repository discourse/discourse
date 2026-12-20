import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import Themes from "discourse/admin/components/admin-config-areas/themes";
import { loadConfigThemes } from "discourse/admin/lib/config-themes";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";

/**
 * Themes & components › Themes in its feature tab: today's themes page. A
 * theme install link's `repoUrl` and `repoName` (today's names) in the tab's
 * query params open the install modal, as on today's page.
 */
export default class AdminFeatureThemes extends Component {
  @tracked themes = null;

  constructor() {
    super(...arguments);
    this.#load();
  }

  async #load() {
    try {
      const themes = await loadConfigThemes();
      if (!this.isDestroying) {
        this.themes = themes;
      }
    } catch (error) {
      popupAjaxError(error);
    }
  }

  <template>
    <DConditionalLoadingSpinner @condition={{not this.themes}}>
      <Themes
        @repoName={{@queryParams.repoName}}
        @repoUrl={{@queryParams.repoUrl}}
        @themes={{this.themes}}
      />
    </DConditionalLoadingSpinner>
  </template>
}
