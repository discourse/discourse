import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import AdminPermalinksList from "discourse/admin/components/admin-permalinks-list";
import Permalink from "discourse/admin/models/permalink";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
import { i18n } from "discourse-i18n";

// Spike: Organize and publish › Tracking & SEO › Permalinks is today's
// permalinks list, above the tab's settings.
export default class AdminFeaturePermalinks extends Component {
  @tracked permalinks = null;

  constructor() {
    super(...arguments);
    this.load();
  }

  async load() {
    try {
      this.permalinks = await Permalink.findAll();
    } catch (error) {
      popupAjaxError(error);
    }
  }

  <template>
    <DPageSubheader @titleLabel={{i18n "admin.config.permalinks.title"}}>
      <:actions as |actions|>
        <actions.Primary
          class="admin-permalinks__header-add-permalink"
          @label="admin.permalink.add"
          @route="adminPermalinks.new"
          @title="admin.permalink.add"
        />
      </:actions>
    </DPageSubheader>
    <DConditionalLoadingSpinner @condition={{eq this.permalinks null}}>
      <AdminPermalinksList @permalinks={{this.permalinks}} />
    </DConditionalLoadingSpinner>
  </template>
}
