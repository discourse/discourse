import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import Service from "@ember/service";

const PLAYBACK_RATES = [1, 1.5, 2];

export default class ChatPlaybackPreferences extends Service {
  @tracked rate = PLAYBACK_RATES[0];

  @action
  cycleRate() {
    const next =
      (PLAYBACK_RATES.indexOf(this.rate) + 1) % PLAYBACK_RATES.length;
    this.rate = PLAYBACK_RATES[next];
  }
}
