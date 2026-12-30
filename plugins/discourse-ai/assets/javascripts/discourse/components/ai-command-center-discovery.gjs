import Component from "@glimmer/component";
import { action } from "@ember/object";
import didUpdate from "@ember/render-modifiers/modifiers/did-update";
import { service } from "@ember/service";
import AiSearchDiscoveries from "./ai-search-discoveries.gjs";

export default class AiCommandCenterDiscovery extends Component {
  @service discobotDiscoveries;

  @action
  onQueryUpdated() {
    const term = this.args.query?.trim();
    if (term) {
      this.discobotDiscoveries.triggerDiscovery(term);
    }
  }

  <template>
    <div
      class="ai-command-center-discovery"
      {{didUpdate this.onQueryUpdated @query @submitCount}}
    >
      <AiSearchDiscoveries
        @closeSearchMenu={{@closeModal}}
        @hideAskAiDefaultToggle={{true}}
        @searchTerm={{@query}}
        @showSources={{true}}
        @triggerOnInsert={{true}}
      />
    </div>
  </template>
}
