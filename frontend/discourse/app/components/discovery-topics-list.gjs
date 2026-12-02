import Component from "@glimmer/component";
import { service } from "@ember/service";
import helperFn from "discourse/helpers/helper-fn";

export default class DiscoveryTopicsList extends Component {
  @service documentTitle;
  @service topicTrackingState;

  updateTitle = helperFn(() => {
    const count = this.args.incomingCount;

    // an observer, so only changes after the first render update the title
    if (this.#observedIncomingCount) {
      this.documentTitle.updateContextCount(count);
    }
    this.#observedIncomingCount = true;
  });

  #observedIncomingCount = false;

  constructor() {
    super(...arguments);
    this.stateChangeCallbackId = this.topicTrackingState.onStateChange(() =>
      this._updateTrackingTopics()
    );
  }

  willDestroy() {
    super.willDestroy(...arguments);
    if (this.stateChangeCallbackId) {
      this.topicTrackingState.offStateChange(this.stateChangeCallbackId);
    }
  }

  _updateTrackingTopics() {
    this.topicTrackingState.updateTopics(this.args.model.topics);
  }

  <template>
    {{this.updateTitle}}
    <div class="contents" ...attributes>
      {{yield}}
    </div>
  </template>
}
