import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import AdminLoadedContent from "discourse/admin/components/admin-loaded-content";
import AdminPermalinksList from "discourse/admin/components/admin-permalinks-list";
import Permalink from "discourse/admin/models/permalink";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
import { i18n } from "discourse-i18n";

/**
 * Today's permalinks list (/admin/config/permalinks) in the Permalinks
 * feature tab, above the tab's settings.
 */
export default class AdminFeaturePermalinks extends Component {
  @tracked permalinks = null;

  @action
  async load() {
    this.permalinks = await Permalink.findAll();
  }

  <template>
    <DPageSubheader
      @descriptionLabel={{i18n "admin.config.permalinks.header_description"}}
      @hideHeaderActions={{not this.permalinks.length}}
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
    <AdminLoadedContent @load={{this.load}} @loaded={{this.permalinks}}>
      <AdminPermalinksList @permalinks={{this.permalinks}} />
    </AdminLoadedContent>
  </template>
}
