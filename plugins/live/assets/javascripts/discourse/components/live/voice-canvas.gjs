import Component from "@glimmer/component";
import { registerDestructor } from "@ember/destroyable";
import { service } from "@ember/service";
import Modifier from "ember-modifier";

// Class-based so revision-triggered updates call attachStream without tearing
// down an unchanged stream's element binding on every update.
class BindAudioStreamModifier extends Modifier {
  #element = null;
  #liveWebrtc = null;
  #stream = null;
  #revision = null;

  constructor(owner, args) {
    super(owner, args);
    registerDestructor(this, () => this.#detach());
  }

  modify(element, [liveWebrtc, stream, revision]) {
    const targetChanged =
      this.#element !== null &&
      (this.#element !== element ||
        this.#liveWebrtc !== liveWebrtc ||
        this.#stream !== stream);

    if (targetChanged) {
      this.#detach();
    }

    if (
      this.#element !== null &&
      !targetChanged &&
      this.#revision === revision
    ) {
      return;
    }

    this.#element = element;
    this.#liveWebrtc = liveWebrtc;
    this.#stream = stream;
    this.#revision = revision;
    liveWebrtc.attachStream(stream, element);
  }

  #detach() {
    const element = this.#element;
    const liveWebrtc = this.#liveWebrtc;
    const stream = this.#stream;

    this.#element = null;
    this.#liveWebrtc = null;
    this.#stream = null;
    this.#revision = null;

    if (!element || !stream || !liveWebrtc) {
      return;
    }

    if (typeof liveWebrtc.detachStream === "function") {
      liveWebrtc.detachStream(stream, element);
    } else if (element.srcObject === stream) {
      element.srcObject = null;
    }
  }
}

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
          {{BindAudioStreamModifier
            this.liveWebrtc
            stream
            this.liveWebrtc.remoteStreamsRevision
          }}
        />
      {{/each}}

      {{#each this.remoteScreenAudioStreams key="id" as |stream|}}
        <audio
          autoplay
          class="live-voice-canvas__screen-audio"
          playsinline
          {{BindAudioStreamModifier
            this.liveWebrtc
            stream
            this.liveWebrtc.remoteStreamsRevision
          }}
        />
      {{/each}}
    </section>
  </template>
}
