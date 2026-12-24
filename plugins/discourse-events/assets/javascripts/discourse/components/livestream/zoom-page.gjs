import Component from "@glimmer/component";
import { cached, tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { getOwner } from "@ember/owner";
import { service } from "@ember/service";
import { modifier } from "ember-modifier";
import bodyClass from "discourse/helpers/body-class";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { bind } from "discourse/lib/decorators";
import getURL from "discourse/lib/get-url";
import { wantsNewWindow } from "discourse/lib/intercept-click";
import DButton from "discourse/ui-kit/d-button";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import { i18n } from "discourse-i18n";
import DiscoursePostEvent from "discourse/plugins/discourse-events/discourse/components/discourse-post-event";
import DiscoursePostEventEvent from "discourse/plugins/discourse-events/discourse/models/discourse-post-event-event";
import {
  shouldIgnoreZoomTimeframe,
  usesExternalZoom,
} from "../../lib/livestream-utils.js";
import zoomFrameUrl from "../../lib/zoom-frame-url.js";
import { isWithinEventTimeframe } from "../../models/discourse-post-event-event.js";
import dismissKeyboardOnChatSend from "../../modifiers/dismiss-keyboard-on-chat-send.js";
import zoomPageViewportFit from "../../modifiers/zoom-page-viewport-fit.js";
import EmbeddableChatChannel from "./embeddable-chat-channel.gjs";
import LivestreamNotificationPause from "./notification-pause.gjs";
import ZoomRegistrationButton from "./zoom-registration-button.gjs";

const FRAME_MESSAGE_SOURCE = "discourse-zoom-frame";

export default class LivestreamZoomPage extends Component {
  @service currentUser;
  @service discoursePostEventApi;
  @service embeddableChat;
  @service siteSettings;

  @tracked errorMessage;

  // Bumped to reload the frame, which is what a retry amounts to: the webinar
  // is set up by the page inside it, from scratch, on load.
  @tracked joinAttempt = 0;

  listenForFrame = modifier(() => {
    window.addEventListener("message", this.onFrameMessage);

    return () => window.removeEventListener("message", this.onFrameMessage);
  });

  confirmAttendance = modifier(() => {
    if (this.#attendanceConfirmed) {
      return;
    }

    this.#attendanceConfirmed = true;
    this.markAsGoing();
  });
  #attendanceConfirmed = false;

  get post() {
    return this.args.topic?.postStream?.posts?.[0];
  }

  @cached
  get event() {
    if (!this.post?.event) {
      return null;
    }

    return DiscoursePostEventEvent.create(this.post.event);
  }

  // The join button on the topic page is disabled outside this window, but the
  // route can be reached directly at any time, so the gate has to be applied
  // here too. The server enforces the same window when issuing a signature.
  get canJoinNow() {
    return (
      isWithinEventTimeframe(
        this.event?.allDay,
        this.event?.startsAt,
        this.event?.endsAt
      ) || shouldIgnoreZoomTimeframe(this.currentUser, this.event)
    );
  }

  get zoomUrl() {
    return this.event?.livestreamUrl;
  }

  get useExternalZoom() {
    return (
      usesExternalZoom(this.event) ||
      (this.event?.isZoomLivestream === false && Boolean(this.zoomUrl))
    );
  }

  get topicUrl() {
    return getURL(
      this.args.topic.url || `/t/${this.args.topic.slug}/${this.args.topic.id}`
    );
  }

  // Zoom's webinar view sizes itself to the window it is in, so it is given one
  // of its own. Inside the frame the viewport is the frame, which leaves the
  // page free to put chat below it.
  get frameUrl() {
    return zoomFrameUrl({
      topicId: this.args.topic.id,
      attempt: this.joinAttempt,
      ignoreTimeframe: shouldIgnoreZoomTimeframe(this.currentUser, this.event),
    });
  }

  get canRenderChat() {
    if (this.event?.zoomRegistrationRequired) {
      return false;
    }

    if (!this.currentUser) {
      return this.showChatSignup && this.chatChannelId;
    }

    return (
      this.siteSettings.chat_enabled &&
      this.embeddableChat.userCanChat &&
      this.chatChannelId
    );
  }

  get chatChannelId() {
    return this.args.topic?.chat_channel_id;
  }

  get requiresAccount() {
    return !this.currentUser && !this.event?.allowAnonymousLivestream;
  }

  get showChatSignup() {
    return (
      !this.currentUser &&
      !this.event?.zoomRegistrationRequired &&
      this.canJoinNow &&
      this.event?.allowAnonymousLivestream &&
      this.siteSettings.chat_enabled &&
      this.event.livestreamChatChannelId
    );
  }

  get showChatPanel() {
    return this.canRenderChat || this.showChatSignup;
  }

  @bind
  onFrameMessage(event) {
    if (
      event.origin !== window.location.origin ||
      event.data?.source !== FRAME_MESSAGE_SOURCE
    ) {
      return;
    }

    if (event.data.state === "left") {
      // This page is only ever the webinar, so a user who leaves it has
      // nowhere to go but back to the topic the webinar belongs to.
      window.location.assign(this.topicUrl);
    } else if (event.data.state === "error") {
      this.errorMessage = i18n("discourse_events.livestream.zoom.load_error");
    }
  }

  @bind
  async markAsGoing() {
    const event = this.event;

    // Auto-RSVP enables chat, but never stands in for a registration.
    if (
      !this.canJoinNow ||
      !event?.canUpdateAttendance ||
      event.zoomRegistrationRequired
    ) {
      return;
    }

    if (event.watchingInvitee?.status) {
      return;
    }

    const payload = { status: "going" };
    try {
      await this.discoursePostEventApi.rsvp(event, payload);
    } catch (e) {
      // Chat beside the webinar stays read-only without this, and its own RSVP
      // prompt is the way back from that, so the failure is worth saying out
      // loud rather than leaving the user to find it there.
      popupAjaxError(e);
    }
  }

  @action
  async refreshRegistration() {
    const event = this.event;
    event.updateFromEvent(await this.discoursePostEventApi.event(event.id));
  }

  @action
  retryZoom() {
    this.errorMessage = null;
    this.joinAttempt++;
  }

  @action
  signUp() {
    getOwner(this).lookup("route:application").send("showCreateAccount");
  }

  @action
  viewTopic(event) {
    if (wantsNewWindow(event)) {
      return;
    }

    event.preventDefault();
    window.location.assign(this.topicUrl);
  }

  <template>
    {{bodyClass "discourse-calendar-livestream-zoom-full"}}
    <div
      class={{dConcatClass
        "discourse-calendar-livestream-zoom-page"
        (if this.showChatPanel "--with-chat")
      }}
      {{zoomPageViewportFit}}
      {{this.confirmAttendance}}
    >
      {{#if (and this.canJoinNow this.event.zoomRegistrationRequired)}}
        <div class="discourse-calendar-livestream-zoom-page__fallback">
          <p>
            {{i18n "discourse_events.livestream.zoom.registration_required"}}
            <a
              class="raw-link"
              href={{this.topicUrl}}
              {{on "click" this.viewTopic}}
            >
              {{i18n "discourse_events.livestream.zoom.view_topic"}}
            </a>
          </p>
          <ZoomRegistrationButton
            @event={{this.event}}
            @onRegistered={{this.refreshRegistration}}
          />
        </div>
      {{else if this.requiresAccount}}
        <DButton class="btn-primary" @action={{this.signUp}} @label="sign_up" />
      {{else if (and this.canJoinNow this.useExternalZoom)}}
        <div class="discourse-calendar-livestream-zoom-page__waiting">
          <DButton
            class="btn-primary"
            @disabled={{not this.zoomUrl}}
            @href={{this.zoomUrl}}
            @icon="up-right-from-square"
            @label="discourse_events.livestream.zoom.open_in_zoom"
          />
        </div>
      {{else if this.canJoinNow}}
        {{#if this.errorMessage}}
          <div class="discourse-calendar-livestream-zoom-page__fallback">
            <p>{{this.errorMessage}}</p>

            <DButton
              @href={{this.zoomUrl}}
              @icon="up-right-from-square"
              @label="discourse_events.livestream.zoom.open_in_zoom"
            />

            <DButton
              class="btn-primary"
              @action={{this.retryZoom}}
              @icon="video"
              @label="discourse_events.livestream.zoom.join"
            />
          </div>
        {{/if}}

        <iframe
          allow="camera; microphone; autoplay; display-capture; fullscreen"
          class="discourse-calendar-livestream-zoom-page__frame"
          src={{this.frameUrl}}
          title={{i18n "discourse_events.livestream.zoom.frame_title"}}
          {{this.listenForFrame}}
        ></iframe>

        {{#if this.currentUser}}
          <LivestreamNotificationPause @topicId={{@topic.id}} />
        {{/if}}
      {{else}}
        <div class="discourse-calendar-livestream-zoom-page__waiting-wrapper">
          <p class="discourse-calendar-livestream-zoom-page__waiting">
            {{i18n "discourse_events.livestream.zoom.too_early"}}
            <a
              class="raw-link"
              href={{this.topicUrl}}
              {{on "click" this.viewTopic}}
            >
              {{i18n "discourse_events.livestream.zoom.view_topic"}}
            </a>
          </p>

          <DiscoursePostEvent
            @event={{this.event}}
            @hideLivestreamVideo={{true}}
            @post={{this.post}}
          />
        </div>

      {{/if}}

      {{#if this.canRenderChat}}
        <div
          class="discourse-calendar-livestream-zoom-page__chat"
          {{dismissKeyboardOnChatSend}}
        >
          <EmbeddableChatChannel
            @chatChannelId={{this.chatChannelId}}
            @inline={{true}}
          />
        </div>
      {{else if this.showChatSignup}}
        <div class="discourse-calendar-livestream-zoom-page__chat">
          <DButton
            class="discourse-calendar-livestream-zoom-page__chat-signup btn-primary"
            @action={{this.signUp}}
            @label="discourse_events.livestream.chat.sign_up_to_chat"
          />
        </div>
      {{/if}}
    </div>
  </template>
}
