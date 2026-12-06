import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { userPath } from "discourse/lib/url";
import DButton from "discourse/ui-kit/d-button";
import dAvatar from "discourse/ui-kit/helpers/d-avatar";
import I18n, { i18n } from "discourse-i18n";
import OccurrenceParticipants from "../modal/occurrence-participants.gjs";

const MAX_VISIBLE_PLACES = 5;

export default class OccurrenceAttendance extends Component {
  @service modal;

  get availableSeats() {
    return Math.max(
      0,
      this.args.event.maxAttendees - this.args.occurrence.going
    );
  }

  get availabilityLabel() {
    const capacity = this.args.event.maxAttendees;
    if (!capacity || this.args.occurrence.ended) {
      return;
    }
    const count = this.availableSeats;
    if (capacity <= MAX_VISIBLE_PLACES) {
      return count
        ? i18n("discourse_post_event.occurrences.available_seats", { count })
        : i18n("discourse_post_event.occurrences.no_seats");
    }
    const formattedCapacity = I18n.toNumber(capacity, { precision: 0 });
    return count
      ? i18n("discourse_post_event.occurrences.available_seats_with_capacity", {
          count,
          available: I18n.toNumber(count, { precision: 0 }),
          capacity: formattedCapacity,
        })
      : i18n("discourse_post_event.occurrences.no_seats_with_capacity", {
          capacity: formattedCapacity,
        });
  }

  get participationLabel() {
    const { going, interested } = this.args.occurrence;
    if (this.args.occurrence.ended) {
      return i18n("discourse_post_event.occurrences.confirmed_count", {
        count: going,
      });
    }
    return i18n("discourse_post_event.occurrences.participation_counts", {
      going: i18n("discourse_post_event.models.invitee.status.going_count", {
        count: going,
      }),
      interested: i18n(
        "discourse_post_event.models.invitee.status.interested_count",
        { count: interested }
      ),
    });
  }

  get showsIndividualPlaces() {
    const capacity = this.args.event.maxAttendees;
    return (
      !this.args.occurrence.ended &&
      capacity > 0 &&
      capacity <= MAX_VISIBLE_PLACES
    );
  }

  get visibleUsers() {
    return (this.args.occurrence.sample_users ?? []).slice(
      0,
      MAX_VISIBLE_PLACES
    );
  }

  get additionalGuests() {
    return Math.max(0, this.args.occurrence.going - this.visibleUsers.length);
  }

  get seatMarkers() {
    return Array.from({ length: this.availableSeats }, (_, index) => index);
  }

  @action
  showParticipants() {
    this.modal.show(OccurrenceParticipants, {
      model: {
        eventId: this.args.event.id,
        startsAt: this.args.occurrence.starts_at,
        occurrenceKey: this.args.occurrence.occurrence_key,
        ended: this.args.occurrence.ended,
        dateLabel: this.args.dateLabel,
      },
    });
  }

  <template>
    <section class="event__section event-occurrences__attendance">
      <DButton
        class="btn-flat"
        @action={{this.showParticipants}}
        @icon="users"
        @translatedAriaLabel={{i18n
          "discourse_post_event.occurrence_participants.view"
          date=@dateLabel
        }}
        @translatedLabel={{this.participationLabel}}
      />
      <div class="event-seats">
        <div class="event-seats__places">
          {{#each this.visibleUsers as |user|}}
            <a
              aria-label={{user.username}}
              data-user-card={{user.username}}
              href={{userPath user.username}}
            >
              {{dAvatar user imageSize="small"}}
            </a>
          {{/each}}
          {{#if (and this.showsIndividualPlaces this.additionalGuests)}}
            <span
              aria-hidden="true"
              class="event-seats__additional"
            >+{{this.additionalGuests}}</span>
          {{/if}}
          {{#if this.showsIndividualPlaces}}
            {{#each this.seatMarkers key="@identity"}}
              <span aria-hidden="true" class="event-seats__empty"></span>
            {{/each}}
          {{/if}}
        </div>
        <span aria-atomic="true" role="status">
          <span class="sr-only">{{@dateLabel}}.
            {{this.participationLabel}}.</span>
          {{#if this.availabilityLabel}}
            <span
              class="event-seats__availability"
            >{{this.availabilityLabel}}</span>
          {{/if}}
        </span>
      </div>
    </section>
  </template>
}
