import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import AdminPermalinksList from "discourse/admin/components/admin-permalinks-list";
import Permalink from "discourse/admin/models/permalink";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";

// Spike: Organize and publish › Tracking & SEO › Permalinks is today's
// permalinks list, above the tab's settings.
export default class AdminFeaturePermalinks extends Component {
  @tracked permalinks = null;

  removed = (permalink) => {
    this.permalinks = this.permalinks.filter((p) => p !== permalink);
  };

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
    <DPageSubheader @hideActions={{not this.permalinks.length}}>
      <:actions as |actions|>
        <actions.Primary
          class="admin-permalinks__header-add-permalink"
          @label="admin.permalink.add"
          @route="adminPermalinkNew"
          @title="admin.permalink.add"
        />
      </:actions>
    </DPageSubheader>
    <DConditionalLoadingSpinner @condition={{eq this.permalinks null}}>
      <AdminPermalinksList
        @onDestroy={{this.removed}}
        @permalinks={{this.permalinks}}
      />
    </DConditionalLoadingSpinner>
  </template>
}
