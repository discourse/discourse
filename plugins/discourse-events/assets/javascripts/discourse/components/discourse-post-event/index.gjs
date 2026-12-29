import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { next } from "@ember/runloop";
import { service } from "@ember/service";
import moment from "moment";
import PluginOutlet from "discourse/components/plugin-outlet";
import helperFn from "discourse/helpers/helper-fn";
import lazyHash from "discourse/helpers/lazy-hash";
import routeAction from "discourse/helpers/route-action";
import { popupAjaxError } from "discourse/lib/ajax-error";
import getURL from "discourse/lib/get-url";
import DButton from "discourse/ui-kit/d-button";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import dReplaceEmoji from "discourse/ui-kit/helpers/d-replace-emoji";
import { i18n } from "discourse-i18n";
import {
  recurrenceContext,
  recurrenceRef,
} from "../../lib/event-recurrence.js";
import DiscoursePostEventEvent from "../../models/discourse-post-event-event.js";
import ChatChannel from "./chat-channel.gjs";
import Creator from "./creator.gjs";
import Dates from "./dates.gjs";
import Description from "./description.gjs";
import EventStatus from "./event-status.gjs";
import Image from "./image.gjs";
import Invitees from "./invitees.gjs";
import Livestream from "./livestream.gjs";
import DiscoursePostEventLocation from "./location.gjs";
import MoreMenu from "./more-menu.gjs";
import Recording from "./recording.gjs";
import Status from "./status.gjs";
import Url from "./url.gjs";

const StatusSeparator = <template>
  <span class="separator">·</span>
</template>;

const InfoSection = <template>
  <section class="event__section" ...attributes>
    {{#if @icon}}
      {{dIcon @icon}}
    {{/if}}

    {{yield}}
  </section>
</template>;

const CreatorPlaceholder = <template>
  <span
    class="event__placeholder event__placeholder--text placeholder-animation"
  ></span>
</template>;

const InviteesPlaceholder = <template>
  <section class="event__section event-invitees event-invitees--loading">
    {{dIcon "users"}}
    <ul class="event-invitees-avatars">
      <li
        class="event__placeholder event__placeholder--avatar placeholder-animation"
      ></li>
      <li
        class="event__placeholder event__placeholder--avatar placeholder-animation"
      ></li>
      <li
        class="event__placeholder event__placeholder--avatar placeholder-animation"
      ></li>
    </ul>
  </section>
</template>;

const StatusPlaceholder = <template>
  <section
    class="event__section event-actions event-status event-status--loading"
  >
    <span
      class="event__placeholder event__placeholder--button placeholder-animation"
    ></span>
    <span
      class="event__placeholder event__placeholder--button placeholder-animation"
    ></span>
    <span
      class="event__placeholder event__placeholder--button placeholder-animation"
    ></span>
  </section>
</template>;

export default class DiscoursePostEvent extends Component {
  @service currentUser;
  @service discoursePostEventApi;
  @service messageBus;
  @service siteSettings;

  @tracked fetchedEvent;
  @tracked isLoading = false;

  setupMessageBus = helperFn((_, on) => {
    const topicId = this.event?.post?.topic?.id;
    if (this.readOnly || !topicId) {
      return;
    }

    const path = `/discourse-post-event/${topicId}`;
    const onUpdate = async (msg) => {
      this.#applyUpdate(await this.discoursePostEventApi.event(msg.id));
    };
    this.messageBus.subscribe(path, onUpdate);

    // Unsubscribing by path alone would also drop the card that replaces this one.
    on.cleanup(() => this.messageBus.unsubscribe(path, onUpdate));
  });

  // A card rendered just before an update is published subscribes too late to
  // hear it; the refreshed post still carries the change.
  syncFromPost = helperFn(() => {
    const payload = this.args.post?.event;
    if (!payload || payload === this.#postPayload) {
      return;
    }

    this.#postPayload = payload;
    next(() => {
      if (!this.isDestroying) {
        this.#applyUpdate(DiscoursePostEventEvent.create(payload));
      }
    });
  });

  #postPayload = this.args.post?.event;

  constructor() {
    super(...arguments);
    if (this.isPartialEvent && !this.readOnly) {
      this.loadEvent();
    }
  }

  get event() {
    return this.fetchedEvent ?? this.args.event;
  }

  get isPartialEvent() {
    return !this.args.event?.creator;
  }

  // Once the event is over and a recording exists, the stream link is stale.
  get livestreamSuperseded() {
    return !!(
      this.event?.livestream &&
      this.event.isExpired &&
      this.event.recordingUrl
    );
  }

  get locationSuperseded() {
    return this.livestreamSuperseded && !!this.event.location?.trim();
  }

  get urlSuperseded() {
    return this.livestreamSuperseded && !this.locationSuperseded;
  }

  get displayUrl() {
    if (
      this.event?.urlRestatesLocation ||
      (this.event?.isZoomLivestream &&
        this.event?.livestreamUrl === this.event?.url)
    ) {
      return null;
    }

    return this.event?.url;
  }

  get loadingDetails() {
    return this.isLoading && this.isPartialEvent;
  }

  get clampDescription() {
    return this.args.clampDescription ?? false;
  }

  get withDescription() {
    return this.args.withDescription ?? true;
  }

  get readOnly() {
    return this.args.readOnly ?? false;
  }

  get startsAtMonth() {
    const displayTime = this.getDisplayTime(this.event.startsAt);
    return displayTime.format("MMM");
  }

  get startsAtDay() {
    const displayTime = this.getDisplayTime(this.event.startsAt);
    return displayTime.format("D");
  }

  get eventName() {
    return this.event.name || this.event.post?.topic?.title;
  }

  get isPublicEvent() {
    return this.event.status === "public";
  }

  get showStatus() {
    if (this.currentUser) {
      return this.event.canUpdateAttendance;
    }
    // Anonymous users can RSVP on public events unless the site is
    // invite-only without requiring login (in which case they can't
    // complete the signup flow anyway).
    if (this.siteSettings.invite_only && !this.siteSettings.login_required) {
      return false;
    }
    return this.event.isPublic && !this.event.isClosed && !this.event.isExpired;
  }

  get isStandaloneEvent() {
    return this.event.status === "standalone";
  }

  get canActOnEvent() {
    return this.currentUser && this.event.can_act_on_discourse_post_event;
  }

  get watchingInviteeStatus() {
    return this.event.watchingInvitee?.status;
  }

  get recurrenceLabel() {
    if (!this.event?.recurrence) {
      return null;
    }

    return i18n(
      `discourse_post_event.builder_modal.recurrence.${this.event.recurrence}`,
      recurrenceContext(recurrenceRef(this.event))
    );
  }

  getDisplayTime(time) {
    if (this.event.allDay) {
      return moment(time, "YYYY-MM-DD");
    } else if (this.event.showLocalTime) {
      return moment.tz(time, this.event.timezone || "UTC");
    } else {
      return moment
        .utc(time)
        .tz(this.currentUser?.user_option?.timezone || moment.tz.guess());
    }
  }

  async loadEvent() {
    if (this.fetchedEvent || !this.args.event) {
      return;
    }

    this.isLoading = true;

    try {
      const fetched = await this.discoursePostEventApi.event(
        this.args.event.id
      );
      const displayedStartsAt = this.args.event.startsAt;

      if (
        fetched.recurrence &&
        displayedStartsAt &&
        displayedStartsAt !== fetched.startsAt
      ) {
        fetched.filterForFutureOccurrence();
      }

      fetched.startsAt = displayedStartsAt;
      fetched.endsAt = this.args.event.endsAt;
      this.fetchedEvent = fetched;
    } catch (error) {
      popupAjaxError(error);
    } finally {
      this.isLoading = false;
    }
  }

  #applyUpdate(event) {
    this.event.updateFromEvent(event);
    if (this.event.isFutureOccurrence) {
      this.event.filterForFutureOccurrence();
    }
  }

  <template>
    {{#let this.event as |event|}}
      <div class="discourse-post-event" ...attributes>
        <div
          class={{dConcatClass
            "discourse-post-event-widget"
            (if event.isExpired "is-ended")
          }}
        >
          {{#if event}}
            <Image
              @alt={{this.eventName}}
              @imageUpload={{event.imageUpload}}
              @linkToPost={{@linkToPost}}
              @post={{@post}}
              @postUrl={{event.post.url}}
            />
            {{this.setupMessageBus}}
            {{this.syncFromPost}}
            <header class="event-header">
              <div class="event-date">
                <div class="month">{{this.startsAtMonth}}</div>
                <div class="day">{{this.startsAtDay}}</div>
              </div>
              <div class="event-info">
                <span class="name">
                  {{#if @linkToPost}}
                    <a
                      href={{getURL event.post.url}}
                      rel="noopener noreferrer"
                    >{{dReplaceEmoji this.eventName}}</a>
                  {{else}}
                    {{dReplaceEmoji this.eventName}}
                  {{/if}}
                </span>
                <div class="status-and-creators">
                  <PluginOutlet
                    @name="discourse-post-event-status-and-creators"
                    @outletArgs={{lazyHash
                      event=event
                      readOnly=this.readOnly
                      Separator=StatusSeparator
                      Status=(component EventStatus event=event)
                      Creator=(component
                        Creator hosts=event.hosts user=event.creator
                      )
                    }}
                  >
                    {{#if event.creator}}
                      <EventStatus @event={{event}} />
                      <StatusSeparator />
                      <Creator @hosts={{event.hosts}} @user={{event.creator}} />
                    {{else if this.loadingDetails}}
                      <CreatorPlaceholder />
                    {{/if}}
                  </PluginOutlet>
                </div>
              </div>

              <div class="event-header__controls">
                {{#unless this.readOnly}}
                  {{#if event.creator}}
                    <MoreMenu
                      @composePrivateMessage={{routeAction
                        "composePrivateMessage"
                      }}
                      @event={{event}}
                      @isStandaloneEvent={{this.isStandaloneEvent}}
                    />
                  {{/if}}
                {{/unless}}

                {{#if @onClose}}
                  <DButton
                    class="btn-default btn-small discourse-post-event-close"
                    @action={{@onClose}}
                    @icon="xmark"
                  />
                {{/if}}
              </div>
            </header>

            <PluginOutlet
              @name="discourse-post-event-info"
              @outletArgs={{lazyHash
                event=event
                readOnly=this.readOnly
                Section=(component InfoSection event=event)
                Url=(component
                  Url url=this.displayUrl superseded=this.urlSuperseded
                )
                Description=(component
                  Description
                  descriptionHtml=event.descriptionHtml
                  clamp=this.clampDescription
                )
                Location=(component
                  DiscoursePostEventLocation
                  event=event
                  superseded=this.locationSuperseded
                )
                Dates=(component Dates event=event)
                Recurrence=(component
                  InfoSection icon="arrows-rotate" class="event-recurrence"
                )
                recurrenceLabel=this.recurrenceLabel
                Invitees=(component Invitees event=event)
                Status=(component Status event=event)
                ChatChannel=(component ChatChannel event=event)
                Recording=(component Recording event=event post=@post)
                Image=(component
                  Image
                  imageUpload=event.imageUpload
                  alt=this.eventName
                  linkToPost=@linkToPost
                  postUrl=event.post.url
                  post=@post
                )
              }}
            >
              <Dates @event={{event}} />
              {{#if event.recurrence}}
                <InfoSection class="event-recurrence" @icon="arrows-rotate">
                  {{this.recurrenceLabel}}
                </InfoSection>
              {{/if}}
              <DiscoursePostEventLocation
                @event={{event}}
                @superseded={{this.locationSuperseded}}
              />
              <Url
                @superseded={{this.urlSuperseded}}
                @url={{this.displayUrl}}
              />
              <ChatChannel @event={{event}} />

              {{#unless this.readOnly}}
                {{#if event.stats}}
                  <Invitees @event={{event}} />
                {{else if this.loadingDetails}}
                  <InviteesPlaceholder />
                {{/if}}
              {{/unless}}

              {{#if this.withDescription}}
                <Description
                  @clamp={{this.clampDescription}}
                  @descriptionHtml={{event.descriptionHtml}}
                />
              {{/if}}

              {{#unless this.readOnly}}
                {{#if this.showStatus}}
                  <Status @event={{event}} />
                {{else if this.loadingDetails}}
                  <StatusPlaceholder />
                {{/if}}

                {{#unless @hideLivestreamVideo}}
                  <Livestream @event={{event}} @post={{@post}} />
                  <Recording @event={{event}} @post={{@post}} />
                {{/unless}}
              {{/unless}}
            </PluginOutlet>
          {{/if}}
        </div>
      </div>
    {{/let}}
  </template>
}
