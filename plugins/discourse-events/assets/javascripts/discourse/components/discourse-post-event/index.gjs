import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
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
import { getCurrentBcp47Locale } from "../../lib/calendar-locale.js";
import {
  recurrenceContext,
  recurrenceRef,
} from "../../lib/event-recurrence.js";
import { eventLink, linkedOccurrence } from "../../lib/occurrence-link.js";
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

const RecurrenceLabel = <template>
  <InfoSection class="event-recurrence" @icon="arrows-rotate">
    {{@label}}
  </InfoSection>
</template>;

const OccurrenceDate = <template>
  <InfoSection class="event-dates --occurrence" @icon="calendar-day">
    <time datetime={{@startsAt}}>{{@label}}</time>
  </InfoSection>
</template>;

const OccurrenceDates = <template>
  <OccurrenceDate @label={{@label}} @startsAt={{@occurrence.starts_at}} />
  <Dates @event={{@event}} @occurrence={{@occurrence}} />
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

function occurrenceReference(date) {
  return date?.occurrence_key ?? date?.starts_at;
}

export default class DiscoursePostEvent extends Component {
  @service currentUser;
  @service discoursePostEventApi;
  @service messageBus;
  @service siteSettings;

  @tracked fetchedEvent;
  @tracked isLoading = false;

  @tracked occurrences = [];
  @tracked occurrenceLoadError;
  @tracked selectedReference;
  @tracked datesExpanded = false;
  @tracked savingAttendance = false;

  setupMessageBus = helperFn((_, on) => {
    const topicId = this.event?.post?.topic?.id;
    if (this.readOnly || !topicId) {
      return;
    }

    const path = `/discourse-post-event/${topicId}`;
    this.messageBus.subscribe(path, async (msg) => {
      if (Number(msg.id) !== Number(this.event.id)) {
        return;
      }
      const eventData = await this.discoursePostEventApi.event(msg.id);
      this.event.updateFromEvent(eventData);
      if (this.usesOccurrences) {
        await this.loadOccurrences();
      } else if (this.event.isFutureOccurrence) {
        this.event.filterForFutureOccurrence();
      }
    });

    on.cleanup(() => this.messageBus.unsubscribe(path));
  });

  #occurrenceRequest = 0;

  constructor() {
    super(...arguments);
    if (this.isPartialEvent && !this.readOnly) {
      this.loadEvent();
    } else if (this.usesOccurrences) {
      this.loadOccurrences();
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

  get linkedDate() {
    if (this.event && !this.args.linkToPost && !this.args.onClose) {
      return linkedOccurrence(this.event);
    }
  }

  get usesOccurrences() {
    return (
      !this.readOnly &&
      (this.linkedDate ||
        (this.event?.recurrence &&
          (!this.event.isExpired ||
            (this.args.onClose && this.isPartialEvent))))
    );
  }

  get occurrenceUnavailable() {
    return this.usesOccurrences && this.occurrenceLoadError === "unavailable";
  }

  get selectedOccurrence() {
    if (!this.usesOccurrences || !this.event?.recurrence) {
      return;
    }
    return (
      this.occurrences.find(
        (date) => occurrenceReference(date) === this.selectedReference
      ) ?? this.occurrences[0]
    );
  }

  get hasFutureDates() {
    return this.occurrences.some(
      (date) => !date.started && !date.ended && date !== this.selectedOccurrence
    );
  }

  get occurrenceDates() {
    const locale = getCurrentBcp47Locale();
    const timeZone = this.event.allDay
      ? "UTC"
      : this.event.showLocalTime
        ? this.event.timezone || "UTC"
        : this.currentUser?.user_option?.timezone || moment.tz.guess();
    const weekday = new Intl.DateTimeFormat(locale, {
      weekday: "long",
      timeZone,
    });
    const date = new Intl.DateTimeFormat(locale, {
      day: "numeric",
      month: "short",
      timeZone,
    });
    return this.occurrences
      .filter((item) => !item.started && !item.ended)
      .map(({ starts_at, occurrence_key }) => {
        const start = new Date(starts_at);
        return {
          starts_at,
          reference: occurrence_key ?? starts_at,
          weekday: weekday.format(start),
          dateLabel: date.format(start),
        };
      });
  }

  get selectedDateLabel() {
    if (this.selectedOccurrence) {
      return this.getDisplayTime(this.selectedOccurrence.starts_at).format(
        "LL"
      );
    }
  }

  get selectedDates() {
    return this.selectedOccurrence ? [this.selectedOccurrence] : [];
  }

  get showOccurrenceStats() {
    return (
      !this.event.minimal &&
      !this.event.isStandalone &&
      this.selectedOccurrence?.going != null
    );
  }

  get startsAtMonth() {
    const displayTime = this.getDisplayTime(
      this.selectedOccurrence?.starts_at ?? this.event.startsAt
    );
    return displayTime.format("MMM");
  }

  get startsAtDay() {
    const displayTime = this.getDisplayTime(
      this.selectedOccurrence?.starts_at ?? this.event.startsAt
    );
    return displayTime.format("D");
  }

  get topicLink() {
    return eventLink(
      this.event,
      this.selectedOccurrence?.starts_at ?? this.args.event.startsAt,
      this.event.allDay,
      this.selectedOccurrence?.occurrence_key ?? this.args.event.occurrenceKey
    );
  }

  get eventName() {
    return this.event.name || this.event.post?.topic?.title;
  }

  get isPublicEvent() {
    return this.event.status === "public";
  }

  get showStatus() {
    if (this.selectedOccurrence?.ended) {
      return false;
    }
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

  @action
  async loadOccurrences() {
    const request = ++this.#occurrenceRequest;
    const linked = this.linkedDate;
    const occurrenceKey =
      linked?.occurrenceKey ??
      (!linked && this.isPartialEvent ? this.args.event.occurrenceKey : null);
    const start =
      linked?.startsAt ??
      (this.isPartialEvent ? this.args.event.startsAt : null);
    const initialStart =
      !occurrenceKey &&
      start &&
      (this.event.allDay
        ? moment.utc(start, "YYYY-MM-DD")
        : this.getDisplayTime(start)
      ).toISOString();
    try {
      const dates = await this.discoursePostEventApi.occurrences(
        this.event,
        initialStart || undefined,
        occurrenceKey
      );
      if (
        request !== this.#occurrenceRequest ||
        this.isDestroying ||
        this.savingAttendance
      ) {
        return;
      }
      this.occurrences = dates;
      this.occurrenceLoadError = null;
      if (
        !dates.some(
          (date) => occurrenceReference(date) === this.selectedReference
        )
      ) {
        const legacySelection =
          initialStart &&
          dates.find((date) => moment.utc(date.starts_at).isSame(initialStart));
        this.selectedReference =
          occurrenceKey ?? occurrenceReference(legacySelection || dates[0]);
      }
    } catch (error) {
      if (request === this.#occurrenceRequest && !this.isDestroying) {
        if ((start || occurrenceKey) && error.jqXHR?.status === 404) {
          this.occurrences = [];
          this.occurrenceLoadError = "unavailable";
        } else {
          this.occurrenceLoadError = "load_error";
        }
      }
    }
  }

  @action
  toggleDates() {
    this.datesExpanded = !this.datesExpanded;
  }

  @action
  selectOccurrence(reference) {
    this.selectedReference = reference;
  }

  @action
  async respondToOccurrence(status) {
    if (this.savingAttendance) {
      return;
    }
    this.savingAttendance = true;
    const selected = this.selectedOccurrence;
    try {
      const dates = await this.discoursePostEventApi.respondToOccurrence(
        this.event,
        selected,
        status,
        this.occurrences[0]
      );
      this.#occurrenceRequest++;
      this.occurrences = dates;
      return dates.find(
        (date) => occurrenceReference(date) === occurrenceReference(selected)
      );
    } finally {
      this.savingAttendance = false;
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

      if (!fetched.recurrence && displayedStartsAt) {
        fetched.startsAt = displayedStartsAt;
        fetched.endsAt = this.args.event.endsAt;
      }
      this.fetchedEvent = fetched;
      if (this.usesOccurrences) {
        await this.loadOccurrences();
      }
    } catch (error) {
      popupAjaxError(error);
    } finally {
      this.isLoading = false;
    }
  }

  <template>
    {{#let this.event as |event|}}
      <div class="discourse-post-event" ...attributes>
        <div
          class={{dConcatClass
            "discourse-post-event-widget"
            (if event.isExpired "is-ended")
            (if this.selectedOccurrence "--selectable-dates")
          }}
        >
          {{#if event}}
            <Image
              @alt={{this.eventName}}
              @imageUpload={{event.imageUpload}}
              @linkToPost={{@linkToPost}}
              @post={{@post}}
              @postUrl={{this.topicLink}}
              @recurring={{event.recurrence}}
            />
            {{this.setupMessageBus}}
            <header class="event-header">
              {{#unless
                (or this.selectedOccurrence this.occurrenceUnavailable)
              }}
                <div class="event-date">
                  <div class="month">{{this.startsAtMonth}}</div>
                  <div class="day">{{this.startsAtDay}}</div>
                </div>
              {{/unless}}
              <div class="event-info">
                <span class="name">
                  {{#if @linkToPost}}
                    <a
                      class={{if event.recurrence "raw-link"}}
                      href={{this.topicLink}}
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
                      Status=(component
                        EventStatus
                        event=event
                        ended=this.selectedOccurrence.ended
                      )
                      Creator=(component
                        Creator hosts=event.hosts user=event.creator
                      )
                    }}
                  >
                    {{#if event.creator}}
                      <EventStatus
                        @ended={{this.selectedOccurrence.ended}}
                        @event={{event}}
                      />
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
                      @dateLabel={{this.selectedDateLabel}}
                      @event={{event}}
                      @isStandaloneEvent={{this.isStandaloneEvent}}
                      @occurrence={{this.selectedOccurrence}}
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

            {{#if (and this.usesOccurrences this.occurrenceLoadError)}}
              <section class="event__section" role="status">
                {{#if this.occurrenceUnavailable}}
                  {{i18n "discourse_post_event.occurrences.unavailable"}}
                  <a class="raw-link" href={{getURL event.post.url}}>{{i18n
                      "discourse_post_event.occurrences.view_event"
                    }}</a>
                {{else}}
                  {{i18n "discourse_post_event.occurrences.load_error"}}
                  <DButton
                    class="btn-flat"
                    @action={{this.loadOccurrences}}
                    @label="discourse_post_event.upcoming_events_list.try_again"
                  />
                {{/if}}
              </section>
            {{/if}}
            {{#let
              (lazyHash
                event=event
                occurrence=this.selectedOccurrence
                usesOccurrences=this.usesOccurrences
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
                Dates=(if
                  this.selectedOccurrence
                  (component
                    OccurrenceDates
                    event=event
                    occurrence=this.selectedOccurrence
                    label=this.selectedDateLabel
                  )
                  (unless
                    this.occurrenceUnavailable (component Dates event=event)
                  )
                )
                Recurrence=(component
                  InfoSection icon="arrows-rotate" class="event-recurrence"
                )
                recurrenceLabel=this.recurrenceLabel
                Invitees=(if
                  this.usesOccurrences
                  (if
                    this.showOccurrenceStats
                    (component
                      Invitees
                      event=event
                      occurrence=this.selectedOccurrence
                      dateLabel=this.selectedDateLabel
                    )
                  )
                  (component Invitees event=event)
                )
                Status=(if
                  this.usesOccurrences
                  (if
                    (and
                      this.selectedOccurrence
                      (not this.selectedOccurrence.ended)
                    )
                    (component
                      Status
                      event=event
                      occurrence=this.selectedOccurrence
                      onRespond=this.respondToOccurrence
                      onSeriesChange=this.loadOccurrences
                      saving=this.savingAttendance
                    )
                  )
                  (component Status event=event)
                )
                ChatChannel=(component ChatChannel event=event)
                Recording=(component Recording event=event post=@post)
                Image=(component
                  Image
                  imageUpload=event.imageUpload
                  alt=this.eventName
                  linkToPost=@linkToPost
                  postUrl=this.topicLink
                  recurring=event.recurrence
                  post=@post
                )
              )
              as |info|
            }}
              <PluginOutlet
                @name="discourse-post-event-info"
                @outletArgs={{info}}
              >
                {{#unless
                  (or this.selectedOccurrence this.occurrenceUnavailable)
                }}
                  <info.Dates />
                {{/unless}}
                {{#if
                  (and
                    event.recurrence
                    (or (not this.selectedOccurrence) (not this.hasFutureDates))
                  )
                }}
                  <RecurrenceLabel @label={{this.recurrenceLabel}} />
                {{/if}}
                {{#if this.selectedOccurrence}}
                  <OccurrenceDate
                    @label={{this.selectedDateLabel}}
                    @startsAt={{this.selectedOccurrence.starts_at}}
                  />
                  {{#each this.selectedDates key="starts_at" as |date|}}
                    <Dates @event={{event}} @occurrence={{date}} />
                  {{/each}}
                  {{#if this.hasFutureDates}}
                    <div class="event-occurrences-picker">
                      <DButton
                        class="event-occurrences-picker__toggle btn-link"
                        @action={{this.toggleDates}}
                        @ariaExpanded={{this.datesExpanded}}
                      >
                        {{i18n "discourse_post_event.occurrences.future_dates"}}
                        {{dIcon "chevron-right"}}
                      </DButton>
                      <div
                        class="event-occurrences-picker__panel
                          {{if this.datesExpanded 'is-open'}}"
                        inert={{unless this.datesExpanded true}}
                      >
                        <div class="event-occurrences-picker__clip">
                          <div
                            aria-label={{i18n
                              "discourse_post_event.occurrences.dates"
                            }}
                            class="event-occurrences"
                            role="group"
                          >
                            {{#each
                              this.occurrenceDates key="reference"
                              as |date|
                            }}
                              <DButton
                                class="event-occurrences__date btn-flat"
                                @action={{fn
                                  this.selectOccurrence
                                  date.reference
                                }}
                                @ariaPressed={{eq
                                  this.selectedOccurrence.starts_at
                                  date.starts_at
                                }}
                              >
                                <span
                                  class="event-occurrences__weekday"
                                >{{date.weekday}}</span>
                                <span
                                  class="event-occurrences__day"
                                >{{date.dateLabel}}</span>
                              </DButton>
                            {{/each}}
                          </div>
                          <RecurrenceLabel @label={{this.recurrenceLabel}} />
                        </div>
                      </div>
                    </div>
                  {{/if}}
                  {{#each this.selectedDates key="starts_at" as |date|}}
                    {{#if this.showStatus}}
                      <info.Status
                        @attendanceLabel={{i18n
                          "discourse_post_event.occurrences.attendance"
                          date=this.selectedDateLabel
                        }}
                        @occurrence={{date}}
                      />
                    {{/if}}
                  {{/each}}
                  {{#if info.Invitees}}
                    <info.Invitees />
                  {{/if}}
                {{/if}}
                <info.Location />
                <info.Url />
                <info.ChatChannel />

                {{#unless (or this.readOnly this.usesOccurrences)}}
                  {{#if event.stats}}
                    <info.Invitees />
                  {{else if this.loadingDetails}}
                    <InviteesPlaceholder />
                  {{/if}}
                {{/unless}}

                {{#if this.withDescription}}
                  <info.Description />
                {{/if}}

                {{#unless this.readOnly}}
                  {{#unless this.usesOccurrences}}
                    {{#if this.showStatus}}
                      <info.Status />
                    {{else if this.loadingDetails}}
                      <StatusPlaceholder />
                    {{/if}}
                  {{/unless}}

                  {{#unless @hideLivestreamVideo}}
                    <Livestream @event={{event}} @post={{@post}} />
                    <info.Recording />
                  {{/unless}}
                {{/unless}}
              </PluginOutlet>
            {{/let}}
          {{/if}}
        </div>
      </div>
    {{/let}}
  </template>
}
