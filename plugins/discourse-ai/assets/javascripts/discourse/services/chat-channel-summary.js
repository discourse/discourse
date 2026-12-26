import { tracked } from "@glimmer/tracking";
import Service from "@ember/service";

export default class ChatChannelSummaryService extends Service {
  @tracked openChannelId = null;

  isOpenFor(channelId) {
    return Boolean(channelId) && this.openChannelId === channelId;
  }

  open(channelId) {
    this.openChannelId = channelId ?? null;
  }

  close(channelId) {
    if (this.openChannelId === channelId) {
      this.openChannelId = null;
    }
  }

  toggle(channelId) {
    if (this.isOpenFor(channelId)) {
      this.close(channelId);
    } else {
      this.open(channelId);
    }
  }
}
