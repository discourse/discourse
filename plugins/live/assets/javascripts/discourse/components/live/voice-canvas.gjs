import Component from "@glimmer/component";
import { service } from "@ember/service";
import { modifier } from "ember-modifier";

const bindAudioStream = modifier((element, [liveWebrtc, stream]) => {
  liveWebrtc.attachStream(stream, element);

  return () => {
    if (typeof liveWebrtc.detachStream === "function") {
      liveWebrtc.detachStream(stream, element);
    } else if (element.srcObject === stream) {
      element.srcObject = null;
    }
  };
});

export default class LiveVoiceCanvas extends Component {
  @service liveWebrtc;

  get remoteStreams() {
    return this.liveWebrtc.remoteStreams;
  }

  get remoteScreenAudioStreams() {
    return (
      this.liveWebrtc.activeRemoteScreenAudioStreams ??
      this.liveWebrtc.remoteScreenAudioStreams
    );
  }

  <template>
    <section class="live-voice-canvas">
      {{#each this.remoteStreams key="id" as |stream|}}
        <audio
          autoplay
          class="live-voice-canvas__voice"
          playsinline
          {{bindAudioStream this.liveWebrtc stream}}
        />
      {{/each}}

      {{#each this.remoteScreenAudioStreams key="id" as |stream|}}
        <audio
          autoplay
          class="live-voice-canvas__screen-audio"
          playsinline
          {{bindAudioStream this.liveWebrtc stream}}
        />
      {{/each}}
    </section>
  </template>
}
