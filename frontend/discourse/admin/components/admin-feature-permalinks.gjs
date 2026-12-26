import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import AdminLoadedContent from "discourse/admin/components/admin-loaded-content";
import AdminPermalinksList from "discourse/admin/components/admin-permalinks-list";
import Permalink from "discourse/admin/models/permalink";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";

// Spike: Tracking & SEO › Permalinks is today's
// permalinks list, above the tab's settings.
export default class AdminFeaturePermalinks extends Component {
  @tracked permalinks = null;

  removed = (permalink) => {
    this.permalinks = this.permalinks.filter((p) => p !== permalink);
  };

  @action
  async load() {
    this.permalinks = await Permalink.findAll();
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
    <AdminLoadedContent @load={{this.load}} @loaded={{this.permalinks}}>
      <AdminPermalinksList
        @onDestroy={{this.removed}}
        @permalinks={{this.permalinks}}
      />
    </AdminLoadedContent>
  </template>
}
