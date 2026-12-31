import Component from "@glimmer/component";
import { service } from "@ember/service";
import helperFn from "discourse/helpers/helper-fn";

export default class DockedComposerReplyPresence extends Component {
  @service composerPresenceManager;

  reportPresence = helperFn(({ topicId, replyActivity }) => {
    this.#tracker.notifyState(
      `/discourse-presence/reply/${topicId}`,
      replyActivity?.topicId === topicId
    );
  });

  #tracker = this.composerPresenceManager.createTracker();

  willDestroy() {
    super.willDestroy(...arguments);
    this.#tracker.leave();
  }

  <template>
    {{this.reportPresence
      topicId=@outletArgs.topicId
      replyActivity=@outletArgs.replyActivity
    }}
  </template>
}
