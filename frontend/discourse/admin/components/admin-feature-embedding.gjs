import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { getOwner } from "@ember/owner";
import { service } from "@ember/service";
import EmbeddingCrawlers from "discourse/admin/components/admin-config-areas/embedding-crawlers";
import EmbeddingHosts from "discourse/admin/components/admin-config-areas/embedding-hosts";
import EmbeddingPostsAndTopics from "discourse/admin/components/admin-config-areas/embedding-posts-and-topics";
import AdminEmbeddingCrawlersController from "discourse/admin/controllers/admin-embedding/crawlers";
import AdminEmbeddingIndexController from "discourse/admin/controllers/admin-embedding/index";
import AdminEmbeddingPostsAndTopicsController from "discourse/admin/controllers/admin-embedding/posts-and-topics";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
import { i18n } from "discourse-i18n";

// Today's embedding page controllers read the embedding from the parent
// route's controller; in a tab they read the one the tab loaded.
const inTab = (Base) =>
  class extends Base {
    @tracked tabEmbedding = null;

    get adminEmbedding() {
      return { embedding: this.tabEmbedding };
    }
  };

const PAGES = {
  hosts: {
    controller: inTab(AdminEmbeddingIndexController),
    component: EmbeddingHosts,
  },
  "posts-and-topics": {
    controller: inTab(AdminEmbeddingPostsAndTopicsController),
    component: EmbeddingPostsAndTopics,
  },
  crawlers: {
    controller: inTab(AdminEmbeddingCrawlersController),
    component: EmbeddingCrawlers,
  },
};

// Spike: Developers › Embed on your site › Hosts, Posts & topics and Crawlers
// are today's embedding pages, in their tabs.
export default class AdminFeatureEmbedding extends Component {
  @service store;

  @tracked loaded = false;

  page = PAGES[this.args.page];
  controller = this.page.controller.create(getOwner(this).ownerInjection());

  constructor() {
    super(...arguments);
    this.load();
  }

  willDestroy() {
    super.willDestroy(...arguments);
    this.controller.destroy();
  }

  async load() {
    try {
      const embedding = await this.store.find("embedding");
      if (!this.isDestroying) {
        this.controller.tabEmbedding = embedding;
        this.loaded = true;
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
            @route="adminEmbedding.new"
          />
        </:actions>
      </DPageSubheader>
    {{/if}}
    <DConditionalLoadingSpinner @condition={{if this.loaded false true}}>
      <div class="admin-embedding">
        <this.page.component @controller={{this.controller}} />
      </div>
    </DConditionalLoadingSpinner>
  </template>
}
