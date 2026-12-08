import Component from "@glimmer/component";
import { service } from "@ember/service";
import lazyComponent from "../lib/lazy-component.gjs";

const ChatChannelSummaryPanel = lazyComponent(
  () => import("./chat-channel-summary-panel.gjs")
);

let panelOpened = false;

export default class ChatChannelSummaryPanelOutlet extends Component {
  @service chatChannelSummary;

  get shouldRender() {
    if (this.chatChannelSummary.isOpenFor(this.args.outletArgs?.channel?.id)) {
      panelOpened = true;
    }
    return panelOpened;
  }

  <template>
    {{#if this.shouldRender}}
      <ChatChannelSummaryPanel @outletArgs={{@outletArgs}} />
    {{/if}}
  </template>
}
