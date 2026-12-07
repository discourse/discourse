import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { concat, fn } from "@ember/helper";
import { action } from "@ember/object";
import { service } from "@ember/service";
import PluginOutlet from "discourse/components/plugin-outlet";
import DMenu from "discourse/float-kit/components/d-menu";
import lazyHash from "discourse/helpers/lazy-hash";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { deferAnonymousAction } from "discourse/lib/anonymous-action";
import DButton from "discourse/ui-kit/d-button";
import DComboButton from "discourse/ui-kit/d-combo-button";
import DDropdownMenu from "discourse/ui-kit/d-dropdown-menu";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import { i18n } from "discourse-i18n";
import promptAnonymousLivestreamJoin from "../../lib/prompt-anonymous-livestream-join.js";
import CalendarPrompt from "./calendar-prompt.gjs";

const statusButtonClass = (selected) =>
  selected ? "btn-primary" : "btn-default";

const goingButtonClass = (selected) =>
  selected ? "btn-success" : "btn-default";

const GoingDropdown = <template>
  <DDropdownMenu as |dropdown|>
    <dropdown.item
      class={{dConcatClass
        "going-once"
        (if @status.isGoingThisEvent "--selected")
      }}
    >
      <DButton
        class="btn-transparent"
        @action={{@status.goingThisEvent}}
        @disabled={{@status.goingButtonDisabled}}
        @icon="check"
        @label="discourse_post_event.models.invitee.this_event"
      />
    </dropdown.item>
    <dropdown.item
      class={{dConcatClass
        "going-all"
        (if @status.isGoingAllFollowing "--selected")
      }}
    >
      <DButton
        class="btn-transparent"
        @action={{@status.goingAllFollowing}}
        @disabled={{@status.goingButtonDisabled}}
        @icon="arrows-rotate"
        @label="discourse_post_event.models.invitee.this_and_following"
      />
    </dropdown.item>
    {{#if (or @status.isGoing @status.isGoingAllFollowing)}}
      <dropdown.divider />
      <dropdown.item class="going-leave">
        <DButton
          class="btn-transparent --danger"
          @action={{@status.leaveFromGoingMenu}}
          @icon="xmark"
          @label={{@status.leaveLabel}}
        />
      </dropdown.item>
    {{/if}}
  </DDropdownMenu>
</template>;

export default class DiscoursePostEventStatus extends Component {
  @service appEvents;
  @service currentUser;
  @service discoursePostEventApi;
  @service site;
  @service siteSettings;

  @tracked calendarPrompt = null;

  goingMenu = null;

  get eventButtons() {
    return this.siteSettings.event_participation_buttons.split("|");
  }

  get showGoingButton() {
    return !!this.eventButtons.find((button) => button === "going");
  }

  get showInterestedButton() {
    return !!this.eventButtons.find((button) => button === "interested");
  }

  get showNotGoingButton() {
    return !!this.eventButtons.find((button) => button === "not going");
  }

  get canLeave() {
    return this.args.event.watchingInvitee && this.args.event.isPublic;
  }

  get watchingInviteeStatus() {
    return this.args.occurrence
      ? this.args.occurrence.status
      : this.args.event.watchingInvitee?.status;
  }

  get isGoing() {
    return this.watchingInviteeStatus === "going";
  }

  get isInterested() {
    return this.watchingInviteeStatus === "interested";
  }

  get isNotGoing() {
    return this.watchingInviteeStatus === "not_going";
  }

  get isGoingThisEvent() {
    return this.isGoing && !this.args.event.watchingInvitee?.recurring;
  }

  get isGoingAllFollowing() {
    return this.args.event.watchingInvitee?.recurring && this.hasSeriesMenu;
  }

  get goingButtonDisabled() {
    return this.args.saving || (this.atCapacity && !this.isGoing);
  }

  get goingMenuDisabled() {
    return (
      this.args.saving ||
      (this.goingButtonDisabled && !this.isGoingAllFollowing)
    );
  }

  get atCapacity() {
    return this.args.occurrence?.at_capacity ?? this.args.event.atCapacity;
  }

  get hasSeriesMenu() {
    return (
      this.args.event.recurrence &&
      (!this.args.occurrence || this.args.occurrence.current)
    );
  }

  get leaveLabel() {
    return this.args.occurrence && this.args.event.watchingInvitee?.recurring
      ? "discourse_post_event.occurrences.leave_series"
      : "discourse_post_event.models.invitee.leave_event";
  }

  get goingTriggerIcon() {
    return this.isGoingAllFollowing ? "arrows-rotate" : "check";
  }

  get goingLabelKey() {
    return this.atCapacity && (!this.args.occurrence || !this.isGoing)
      ? "discourse_post_event.models.event.full"
      : "discourse_post_event.models.invitee.status.going";
  }

  @action
  registerGoingMenu(api) {
    this.goingMenu = api;
  }

  @action
  async leaveEvent() {
    try {
      const invitee = this.args.event.watchingInvitee;
      this.calendarPrompt = null;

      if (this.args.occurrence && !invitee?.recurring) {
        await this.#respondToOccurrence(null);
        return;
      }
      await this.discoursePostEventApi.leaveEvent(this.args.event, invitee);
      await this.args.onSeriesChange?.();

      this.appEvents.trigger("calendar:invitee-left-event", {
        invitee,
        postId: this.args.event.id,
      });
    } catch (e) {
      popupAjaxError(e);
    }
  }

  @action
  async goingThisEvent() {
    this.goingMenu?.close();
    await this.#setAttendance({ status: "going", recurring: false });
  }

  @action
  async goingAllFollowing() {
    this.goingMenu?.close();
    await this.#setAttendance({ status: "going", recurring: true });
  }

  @action
  async leaveFromGoingMenu() {
    this.goingMenu?.close();
    await this.leaveEvent();
  }

  @action
  async changeWatchingInviteeStatus(status) {
    if (this.args.occurrence) {
      await this.#setAttendance({
        status: this.watchingInviteeStatus === status ? null : status,
      });
      return;
    }
    const watching = this.args.event.watchingInvitee;

    if (!watching) {
      await this.#setAttendance({ status });
      return;
    }

    if (status === watching.status) {
      await (this.canLeave
        ? this.leaveEvent()
        : this.#setAttendance({ status: null }));
      return;
    }

    await this.#setAttendance({ status });
  }

  #changingToPositiveRSVP(previousStatus) {
    return (
      ["going", "interested"].includes(this.watchingInviteeStatus) &&
      !["going", "interested"].includes(previousStatus)
    );
  }

  async #hasCalendarSubscription() {
    const result = await ajax("/calendar-subscriptions.json");
    return (
      result.generated_feeds?.includes("my_events") ||
      result.generated_feeds?.includes("all_events") ||
      false
    );
  }

  async #respondToOccurrence(status) {
    const saved = await this.args.onRespond(status);
    if (saved?.current) {
      this.appEvents.trigger("calendar:update-invitee-status", {
        postId: this.args.event.id,
        status: saved.status,
      });
    }
  }

  async #setAttendance(payload) {
    if (payload.recurring !== undefined && this.args.occurrence) {
      payload = {
        ...payload,
        current_occurrence_key: this.args.occurrence.occurrence_key,
      };
    }

    if (!this.currentUser) {
      if (!payload.status) {
        return;
      }

      const event = this.args.event;
      const register = () =>
        deferAnonymousAction(this, "rsvp_event", {
          event_id: event.id,
          ...payload,
          recurring: payload.recurring ?? false,
          ...(payload.recurring === undefined &&
            this.args.occurrence && {
              occurrence_key: this.args.occurrence.occurrence_key,
              occurrence_starts_at: this.args.occurrence.starts_at,
            }),
        });
      const topic = event.post?.topic;
      if (event.isZoomLivestream && event.allowAnonymousLivestream && topic) {
        return promptAnonymousLivestreamJoin(this, event, register);
      }

      return register();
    }

    const event = this.args.event;
    const previousStatus = this.watchingInviteeStatus;
    let rsvpSuccess = false;
    try {
      const data = { status: payload.status, postId: event.id };
      this.calendarPrompt = null;

      if (this.args.occurrence && payload.recurring === undefined) {
        await this.#respondToOccurrence(payload.status);
      } else if (event.watchingInvitee) {
        await this.discoursePostEventApi.updateEventAttendance(event, payload);
        this.appEvents.trigger("calendar:update-invitee-status", data);
      } else {
        await this.discoursePostEventApi.joinEvent(event, payload);
        this.appEvents.trigger("calendar:create-invitee-status", data);
      }

      if (payload.recurring !== undefined) {
        await this.args.onSeriesChange?.();
      }

      rsvpSuccess = true;
    } catch (err) {
      popupAjaxError(err);
    }

    if (rsvpSuccess) {
      if (this.#changingToPositiveRSVP(previousStatus)) {
        try {
          const hasSubscription = await this.#hasCalendarSubscription();
          if (
            !this.isDestroying &&
            this.watchingInviteeStatus === payload.status
          ) {
            this.calendarPrompt = {
              hasSubscription,
              occurrence: payload.recurring ? null : this.args.occurrence,
            };
          }
        } catch {
          // Don't worry about showing the prompt if the subscription check fails, it's nonessential.
        }
      }
    }
  }

  <template>
    <section
      class={{dConcatClass
        "event__section event-actions event-status"
        (if @occurrence "--occurrence")
        (if
          this.watchingInviteeStatus
          (concat "status-" this.watchingInviteeStatus)
        )
      }}
    >
      {{#if @attendanceLabel}}
        <span
          class="event-occurrences__rsvp-label sr-only"
        >{{@attendanceLabel}}</span>
      {{/if}}
      <PluginOutlet
        @name="discourse-post-event-status-buttons"
        @outletArgs={{lazyHash event=@event}}
      >
        {{#if this.showGoingButton}}
          {{#unless @event.minimal}}
            <PluginOutlet
              @name="discourse-post-event-status-going-button"
              @outletArgs={{lazyHash
                event=@event
                markAsGoing=(fn this.changeWatchingInviteeStatus "going")
              }}
            >
              {{#if this.hasSeriesMenu}}
                {{#if this.site.mobileView}}
                  <DMenu
                    class={{dConcatClass
                      "going-button"
                      (goingButtonClass this.isGoing)
                    }}
                    @disabled={{this.goingMenuDisabled}}
                    @icon={{this.goingTriggerIcon}}
                    @identifier="discourse-post-event-going-menu"
                    @label={{i18n this.goingLabelKey}}
                    @modalForMobile={{true}}
                    @onRegisterApi={{this.registerGoingMenu}}
                  >
                    <:content>
                      <GoingDropdown @status={{this}} />
                    </:content>
                  </DMenu>
                {{else}}
                  <DComboButton
                    class="going-button"
                    @btnTypeClass={{goingButtonClass this.isGoing}}
                    @hasMenu={{true}}
                    as |combo|
                  >
                    <combo.Button
                      @action={{fn this.changeWatchingInviteeStatus "going"}}
                      @ariaPressed={{this.isGoing}}
                      @disabled={{this.goingButtonDisabled}}
                      @icon={{this.goingTriggerIcon}}
                      @label={{this.goingLabelKey}}
                    />
                    <combo.Menu
                      @disabled={{this.goingMenuDisabled}}
                      @identifier="discourse-post-event-going-menu"
                      @onRegisterApi={{this.registerGoingMenu}}
                    >
                      <GoingDropdown @status={{this}} />
                    </combo.Menu>
                  </DComboButton>
                {{/if}}
              {{else}}
                <DButton
                  class={{dConcatClass
                    "going-button"
                    (goingButtonClass this.isGoing)
                  }}
                  @action={{fn this.changeWatchingInviteeStatus "going"}}
                  @ariaPressed={{this.isGoing}}
                  @disabled={{this.goingButtonDisabled}}
                  @icon="check"
                  @label={{this.goingLabelKey}}
                />
              {{/if}}
            </PluginOutlet>
          {{/unless}}
        {{/if}}

        {{#if this.showInterestedButton}}
          <PluginOutlet
            @name="discourse-post-event-status-interested-button"
            @outletArgs={{lazyHash
              event=@event
              markAsInterested=(fn
                this.changeWatchingInviteeStatus "interested"
              )
            }}
          >
            <DButton
              class={{dConcatClass
                "interested-button"
                (statusButtonClass this.isInterested)
              }}
              @action={{fn this.changeWatchingInviteeStatus "interested"}}
              @ariaPressed={{this.isInterested}}
              @disabled={{@saving}}
              @icon="star"
              @label="discourse_post_event.models.invitee.status.interested"
            />
          </PluginOutlet>
        {{/if}}

        {{#if this.showNotGoingButton}}
          {{#unless @event.minimal}}
            <PluginOutlet
              @name="discourse-post-event-status-not-going-button"
              @outletArgs={{lazyHash
                event=@event
                markAsNotGoing=(fn this.changeWatchingInviteeStatus "not_going")
              }}
            >
              <DButton
                class={{dConcatClass
                  "not-going-button"
                  (statusButtonClass this.isNotGoing)
                }}
                @action={{fn this.changeWatchingInviteeStatus "not_going"}}
                @ariaPressed={{this.isNotGoing}}
                @disabled={{@saving}}
                @icon="xmark"
                @label="discourse_post_event.models.invitee.status.not_going"
              />
            </PluginOutlet>
          {{/unless}}
        {{/if}}
      </PluginOutlet>
    </section>
    {{#if this.calendarPrompt}}
      <CalendarPrompt
        @event={{@event}}
        @hasSubscription={{this.calendarPrompt.hasSubscription}}
        @occurrence={{this.calendarPrompt.occurrence}}
      />
    {{/if}}
  </template>
}
