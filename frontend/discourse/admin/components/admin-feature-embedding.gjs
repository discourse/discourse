import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { service } from "@ember/service";
import EmbeddingCrawlers from "discourse/admin/components/admin-config-areas/embedding-crawlers";
import EmbeddingHosts from "discourse/admin/components/admin-config-areas/embedding-hosts";
import EmbeddingPostsAndTopics from "discourse/admin/components/admin-config-areas/embedding-posts-and-topics";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";

const PAGES = {
  hosts: EmbeddingHosts,
  "posts-and-topics": EmbeddingPostsAndTopics,
  crawlers: EmbeddingCrawlers,
};

/**
 * Today's embedding pages (/admin/customize/embedding: hosts, posts and
 * topics, crawlers) in the Embed on your site feature tabs.
 */
export default class AdminFeatureEmbedding extends Component {
  @service store;

  @tracked embedding = null;

  page = PAGES[this.args.tab.id];

  constructor() {
    super(...arguments);
    this.#load();
  }

  get isHosts() {
    return this.args.tab.id === "hosts";
  }

  get loading() {
    return this.embedding === null;
  }

  async #load() {
    try {
      this.embedding = await this.store.find("embedding");
    } catch (error) {
      popupAjaxError(error);
    }
  }

  <template>
    {{#if this.isHosts}}
      <DPageSubheader>
        <:actions as |actions|>
          <actions.Primary
            class="admin-embedding__header-add-host"
            @label="admin.embedding.add_host"
            @route="adminEmbeddingHostNew"
          />
        </:actions>
      </DPageSubheader>
    {{/if}}
    <DConditionalLoadingSpinner @condition={{this.loading}}>
      <div class="admin-embedding">
        <this.page @embedding={{this.embedding}} />
      </div>
    </DConditionalLoadingSpinner>
  </template>
}
