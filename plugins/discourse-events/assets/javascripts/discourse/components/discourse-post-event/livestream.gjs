import Component from "@glimmer/component";
import { service } from "@ember/service";
import { isEmpty } from "@ember/utils";
import {
  eventHasLivestream,
  usesExternalZoom,
} from "../../lib/livestream-utils.js";
import LivestreamZoomEntry from "../livestream/zoom-entry.gjs";
import OneboxEmbed from "./onebox-embed.gjs";

// Renders the event's livestream at the bottom of the event card, from the
// cooked onebox served on the event (EventSerializer#livestream_onebox).
export default class Livestream extends Component {
  @service siteSettings;

  // Once over, a recording supersedes the stream, which has nothing left to show.
  get show() {
    const { event } = this.args;
    return (
      eventHasLivestream(event) && !(event.isExpired && event.recordingUrl)
    );
  }

  get showZoomEntry() {
    return (
      usesExternalZoom(this.args.event) ||
      (this.siteSettings.livestream_zoom_enabled &&
        this.args.event?.isZoomLivestream)
    );
  }

  get hasLivestreamOnebox() {
    return !isEmpty(this.args.event?.livestreamOnebox);
  }

  <template>
    {{#if this.show}}
      <section class="event__section event-livestream">
        {{#if this.showZoomEntry}}
          <LivestreamZoomEntry @event={{@event}} />
        {{else if this.hasLivestreamOnebox}}
          <OneboxEmbed @html={{@event.livestreamOnebox}} @post={{@post}} />
        {{/if}}
      </section>
    {{/if}}
  </template>
}
