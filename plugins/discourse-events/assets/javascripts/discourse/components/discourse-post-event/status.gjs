import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { concat } from "@ember/helper";
import { action } from "@ember/object";
import { getOwner } from "@ember/owner";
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
import { ACCOUNT_ONLY } from "../../lib/registration-forms.js";
import CalendarPrompt from "./calendar-prompt.gjs";

const statusButtonClass = (selected) =>
  selected ? "btn-primary" : "btn-default";

const goingButtonClass = (selected) =>
  selected ? "btn-success" : "btn-default";

const GoingDropdown = <template>
  <DDropdownMenu as |dropdown|>
    {{#unless @status.requiresRecurringRegistration}}
      <dropdown.item
        class={{dConcatClass
          "going-once"
          (if @status.isGoingThisEvent "--selected")
        }}
      >
        <DButton
          class="btn-transparent"
          @action={{@status.goingThisEvent}}
          @icon="check"
          @label="discourse_post_event.models.invitee.this_event"
        />
      </dropdown.item>
    {{/unless}}
    <dropdown.item
      class={{dConcatClass
        "going-all"
        (if @status.isGoingAllFollowing "--selected")
      }}
    >
      <DButton
        class="btn-transparent"
        @action={{@status.goingAllFollowing}}
        @icon="arrows-rotate"
        @label="discourse_post_event.models.invitee.this_and_following"
      />
    </dropdown.item>
    {{#if @status.isGoing}}
      <dropdown.divider />
      <dropdown.item class="going-leave">
        <DButton
          class="btn-transparent --danger"
          @action={{@status.leaveFromGoingMenu}}
          @icon="xmark"
          @label="discourse_post_event.models.invitee.leave_event"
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
    const { minimal, zoomRegistrationRequired } = this.args.event;
    return (
      zoomRegistrationRequired ||
      (!minimal && this.eventButtons.includes("going"))
    );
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
    return this.args.event.watchingInvitee?.status;
  }

  get isGoing() {
    return (
      this.watchingInviteeStatus === "going" &&
      !this.args.event.zoomRegistrationRequired
    );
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
    return this.isGoing && this.args.event.watchingInvitee?.recurring;
  }

  get goingButtonDisabled() {
    return this.args.event.atCapacity && this.watchingInviteeStatus !== "going";
  }

  get needsRegistration() {
    const form = this.args.event.registrationForm;
    return !!form && form.builtin !== ACCOUNT_ONLY && !this.isGoing;
  }

  get requiresRecurringRegistration() {
    const { isFutureOccurrence, registrationForm } = this.args.event;
    return isFutureOccurrence && !!registrationForm;
  }

  get goingTriggerIcon() {
    if (this.isGoingAllFollowing) {
      return "arrows-rotate";
    }
    return this.needsRegistration ? "pencil" : "check";
  }

  get goingLabel() {
    if (this.needsRegistration && !this.goingButtonDisabled) {
      return "discourse_post_event.models.invitee.register";
    }
    return this.args.event.atCapacity
      ? "discourse_post_event.models.event.full"
      : "discourse_post_event.models.invitee.status.going";
  }

  get goingTriggerLabel() {
    return i18n(this.goingLabel);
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

      await this.discoursePostEventApi.leaveEvent(this.args.event, invitee);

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
    const watching = this.args.event.watchingInvitee;

    if (!watching) {
      await this.#setAttendance({ status });
      return;
    }

    if (status === watching.status) {
      // A Going RSVP can predate the current registration form.
      if (status === "going" && this.needsRegistration) {
        await this.#setAttendance({ status, recurring: watching.recurring });
        return;
      }

      await (this.canLeave
        ? this.leaveEvent()
        : this.#setAttendance({ status: null }));
      return;
    }

    await this.#setAttendance({ status });
  }

  #changingToPositiveRSVP(previousStatus) {
    return (
      ["going", "interested"].includes(
        this.args.event.watchingInvitee?.status
      ) && !["going", "interested"].includes(previousStatus)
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

  async #setAttendance(payload) {
    if (!this.currentUser) {
      if (!payload.status) {
        return;
      }

      const event = this.args.event;
      if (event.registrationForm && payload.status === "going") {
        return getOwner(this).lookup("route:application").send("showLogin");
      }
      const register = () =>
        deferAnonymousAction(this, "rsvp_event", {
          event_id: event.id,
          status: payload.status,
          recurring: payload.recurring ?? false,
        });
      const topic = event.post?.topic;
      if (
        event.isZoomLivestream &&
        event.allowAnonymousLivestream &&
        !event.zoomRegistrationRequired &&
        topic
      ) {
        return promptAnonymousLivestreamJoin(this, event, register);
      }

      return register();
    }

    const event = this.args.event;
    const previousStatus = event.watchingInvitee?.status;
    let rsvpSuccess = false;
    try {
      this.calendarPrompt = null;
      rsvpSuccess = await this.discoursePostEventApi.rsvp(event, payload);
    } catch (err) {
      popupAjaxError(err);
    }

    if (rsvpSuccess) {
      if (this.#changingToPositiveRSVP(previousStatus)) {
        try {
          const hasSubscription = await this.#hasCalendarSubscription();
          if (
            !this.isDestroying &&
            this.args.event.watchingInvitee?.status === payload.status
          ) {
            this.calendarPrompt = { hasSubscription };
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
        (if
          this.watchingInviteeStatus
          (concat "status-" this.watchingInviteeStatus)
        )
      }}
    >
      <PluginOutlet
        @name="discourse-post-event-status-buttons"
        @outletArgs={{lazyHash event=@event}}
      >
        {{#if this.showGoingButton}}
          <PluginOutlet
            @name="discourse-post-event-status-going-button"
            @outletArgs={{lazyHash
              event=@event
              markAsGoing=(fn this.changeWatchingInviteeStatus "going")
            }}
          >
            {{#if @event.recurrence}}
              {{#if
                (or this.site.mobileView this.requiresRecurringRegistration)
              }}
                <DMenu
                  class={{dConcatClass
                    "going-button"
                    (goingButtonClass this.isGoing)
                  }}
                  @disabled={{this.goingButtonDisabled}}
                  @icon={{this.goingTriggerIcon}}
                  @identifier="discourse-post-event-going-menu"
                  @label={{this.goingTriggerLabel}}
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
                    @label={{this.goingLabel}}
                  />
                  <combo.Menu
                    @disabled={{this.goingButtonDisabled}}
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
                @icon={{this.goingTriggerIcon}}
                @label={{this.goingLabel}}
              />
            {{/if}}
          </PluginOutlet>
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
      />
    {{/if}}
  </template>
}
