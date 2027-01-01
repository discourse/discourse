import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import EmbeddingCrawlers from "discourse/admin/components/admin-config-areas/embedding-crawlers";
import EmbeddingHosts from "discourse/admin/components/admin-config-areas/embedding-hosts";
import EmbeddingPostsAndTopics from "discourse/admin/components/admin-config-areas/embedding-posts-and-topics";
import AdminLoadedContent from "discourse/admin/components/admin-loaded-content";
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

  get isHosts() {
    return this.args.tab.id === "hosts";
  }

  @action
  async load() {
    this.embedding = await this.store.find("embedding");
  }

  <template>
    {{#if this.isHosts}}
      <DPageSubheader
        @hideHeaderActions={{not this.embedding.embeddable_hosts.length}}
      >
        <:actions as |actions|>
          <actions.Primary
            class="admin-embedding__header-add-host"
            @label="admin.embedding.add_host"
            @route="adminEmbeddingHostNew"
          />
        </:actions>
      </DPageSubheader>
    {{/if}}
    <AdminLoadedContent @load={{this.load}} @loaded={{this.embedding}}>
      <div class="admin-embedding">
        <this.page @embedding={{this.embedding}} />
      </div>
    </AdminLoadedContent>
  </template>
}
