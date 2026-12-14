import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import didInsert from "@ember/render-modifiers/modifiers/did-insert";
import didUpdate from "@ember/render-modifiers/modifiers/did-update";
import { schedule } from "@ember/runloop";
import { service } from "discourse/lib/service";
import GifsResult from "discourse/components/gifs/result";
import loadMiniMasonry from "discourse/lib/load-minimasonry";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DLoadMore from "discourse/ui-kit/d-load-more";
import SiteService from "discourse/services/site";

export default class GifsResultList extends Component {
  @service(() => SiteService) site;

  masonry;

  @tracked _layoutReady = false;

  willDestroy() {
    super.willDestroy(...arguments);
    this.masonry?.destroy();
  }

  get loadMoreEnabled() {
    return this.args.content?.length > 0 && (this.args.canLoadMore ?? true);
  }

  get sentinelBlocked() {
    return this.args.loading || !this._layoutReady;
  }

  @action
  async setup() {
    const MiniMasonry = await loadMiniMasonry();

    this.masonry = new MiniMasonry({
      container: ".gifs-result-list",
      baseWidth: this.args.baseWidth ?? (this.site.mobileView ? 145 : 200),
      surroundingGutter: false,
    });

    schedule("afterRender", () => {
      this.masonry.layout();
      this._layoutReady = true;
    });
  }

  @action
  update() {
    schedule("afterRender", () => this.masonry?.layout());
  }

  <template>
    <div
      class="gifs-result-list"
      {{didInsert this.setup}}
      {{didUpdate this.update @content.length}}
    >
      {{#each @content key="preview" as |result|}}
        <GifsResult @gif={{result}} @pick={{@pick}} />
      {{/each}}
    </div>

    {{#if @loadMore}}
      <DLoadMore
        @action={{@loadMore}}
        @enabled={{this.loadMoreEnabled}}
        @isLoading={{this.sentinelBlocked}}
        @root={{@root}}
      />
    {{/if}}

    <DConditionalLoadingSpinner @condition={{@loading}} />
  </template>
}
