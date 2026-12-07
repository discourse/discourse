import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import DButton from "discourse/ui-kit/d-button";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";
import PostEventInvitees from "../modal/post-event-invitees/index.gjs";
import Invitee from "./invitee.gjs";

export default class DiscoursePostEventInvitees extends Component {
  @service modal;

  get goingCount() {
    return this.args.occurrence?.going ?? this.args.event.stats.going;
  }

  get sampleInvitees() {
    if (this.args.occurrence) {
      return (this.args.occurrence.sample_users ?? []).map((user) => ({
        user,
        status: "going",
      }));
    }
    return this.args.event.sampleInvitees;
  }

  get inviteesTitle() {
    return i18n(
      this.args.occurrence?.ended
        ? "discourse_post_event.occurrences.confirmed_count"
        : "discourse_post_event.models.invitee.status.going_count",
      { count: this.goingCount }
    );
  }

  @action
  showInvitees() {
    this.modal.show(PostEventInvitees, {
      model: {
        event: this.args.event,
        readOnlyOccurrence: this.args.occurrence,
        dateLabel: this.args.dateLabel,
        isRecurring: Boolean(this.args.event.recurrence),
        title: this.args.event.title,
        extraClass: this.args.event.extraClass,
      },
    });
  }

  <template>
    {{#unless @event.minimal}}
      {{#if (or @occurrence @event.shouldDisplayInvitees)}}
        <section
          class="event__section event-invitees
            {{if @occurrence 'event-occurrences__attendance'}}"
        >
          <div class="event-invitees-avatars-container">
            <DButton
              class="event-invitees-icon btn-transparent"
              title={{this.inviteesTitle}}
              @action={{this.showInvitees}}
              @translatedAriaLabel={{if
                @occurrence
                (i18n
                  "discourse_post_event.occurrence_participants.view"
                  date=@dateLabel
                )
              }}
            >
              {{dIcon "users"}}
              {{#if this.goingCount}}
                <span class="going">{{this.goingCount}}</span>
              {{/if}}
            </DButton>
            <ul class="event-invitees-avatars">
              {{#each this.sampleInvitees as |invitee|}}
                <Invitee @invitee={{invitee}} />
              {{/each}}
            </ul>
          </div>
          {{#if @occurrence}}
            <span
              aria-atomic="true"
              class="sr-only"
              role="status"
            >{{@dateLabel}}. {{this.inviteesTitle}}.</span>
          {{/if}}
        </section>
      {{else}}
        {{#unless @event.isStandalone}}
          <section class="event__section event-invitees no-rsvp">
            {{dIcon "users"}}
            <p class="no-rsvp-description">{{i18n
                "discourse_post_event.models.invitee.status.going_count.other"
                count="0"
              }}</p>
          </section>
        {{/unless}}
      {{/if}}
    {{/unless}}
  </template>
}
