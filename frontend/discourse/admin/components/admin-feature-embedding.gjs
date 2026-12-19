import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { service } from "@ember/service";
import EmbeddingCrawlers from "discourse/admin/components/admin-config-areas/embedding-crawlers";
import EmbeddingHosts from "discourse/admin/components/admin-config-areas/embedding-hosts";
import EmbeddingPostsAndTopics from "discourse/admin/components/admin-config-areas/embedding-posts-and-topics";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
import { i18n } from "discourse-i18n";

const PAGES = {
  hosts: EmbeddingHosts,
  "posts-and-topics": EmbeddingPostsAndTopics,
  crawlers: EmbeddingCrawlers,
};

// Spike: Developers › Embed on your site › Hosts, Posts & topics and Crawlers,
// each for the embedding the tab loads.
export default class AdminFeatureEmbedding extends Component {
  @service store;

  @tracked embedding = null;

  page = PAGES[this.args.page];

  constructor() {
    super(...arguments);
    this.load();
  }

  async load() {
    try {
      const embedding = await this.store.find("embedding");
      if (!this.isDestroying) {
        this.embedding = embedding;
      }
    } catch (error) {
      popupAjaxError(error);
    }
  }

  <template>
    {{#if (eq @page "hosts")}}
      <DPageSubheader @titleLabel={{i18n "admin.embedding.nav.hosts"}}>
        <:actions as |actions|>
          <actions.Primary
            class="admin-embedding__header-add-host"
            @label="admin.embedding.add_host"
            @route="adminEmbeddingHostNew"
          />
        </:actions>
      </DPageSubheader>
    {{/if}}
    <DConditionalLoadingSpinner @condition={{eq this.embedding null}}>
      <div class="admin-embedding">
        <this.page @embedding={{this.embedding}} />
      </div>
    </DConditionalLoadingSpinner>
  </template>
}
