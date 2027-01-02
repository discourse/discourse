import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { ajax } from "discourse/lib/ajax";
import getURL from "discourse/lib/get-url";
import DStatTiles from "discourse/ui-kit/d-stat-tiles";

/**
 * Spike: the numbers above a page's cards, from the summary registered under
 * the page's id (AdminFeatureSummaries). The cards are what the page is for,
 * so when the numbers can't load the page just goes without them.
 */
export default class AdminFeaturePageStats extends Component {
  @tracked groups = [];
  @tracked loading = true;

  constructor() {
    super(...arguments);
    this.load();
  }

  async load() {
    try {
      const summary = await ajax(
        `/admin/feature-summaries/${this.args.page}.json`
      );
      this.groups = summary.numbers ?? [];
    } catch {
      this.groups = [];
    } finally {
      this.loading = false;
    }
  }

  <template>
    {{#if this.loading}}
      <div class="admin-feature-page-stats --loading"></div>
    {{else}}
      {{#each this.groups as |group|}}
        <section class="admin-feature-page-stats">
          <h2 class="admin-feature-list__section-title">{{group.heading}}</h2>
          <DStatTiles as |tiles|>
            {{#each group.items as |stat|}}
              <tiles.Tile
                @formattedValue={{stat.formatted}}
                @label={{stat.label}}
                @url={{if stat.url (getURL stat.url)}}
                @value={{stat.value}}
              />
            {{/each}}
          </DStatTiles>
        </section>
      {{/each}}
    {{/if}}
  </template>
}
