import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import AdminPermalinksList from "discourse/admin/components/admin-permalinks-list";
import Permalink from "discourse/admin/models/permalink";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
import { i18n } from "discourse-i18n";

/**
 * Today's permalinks list (/admin/config/permalinks) in the Permalinks
 * feature tab, above the tab's settings.
 */
export default class AdminFeaturePermalinks extends Component {
  @tracked permalinks = null;

  constructor() {
    super(...arguments);
    this.#load();
  }

  get loading() {
    return this.permalinks === null;
  }

  async #load() {
    try {
      this.permalinks = await Permalink.findAll();
    } catch (error) {
      popupAjaxError(error);
    }
  }

  <template>
    <DPageSubheader
      @descriptionLabel={{i18n "admin.config.permalinks.header_description"}}
      @titleLabel={{i18n "admin.config.permalinks.title"}}
    >
      <:actions as |actions|>
        <actions.Primary
          class="admin-permalinks__header-add-permalink"
          @label="admin.permalink.add"
          @route="adminPermalinkNew"
          @title="admin.permalink.add"
        />
      </:actions>
    </DPageSubheader>
    <DConditionalLoadingSpinner @condition={{this.loading}}>
      <AdminPermalinksList @permalinks={{this.permalinks}} />
    </DConditionalLoadingSpinner>
  </template>
}
