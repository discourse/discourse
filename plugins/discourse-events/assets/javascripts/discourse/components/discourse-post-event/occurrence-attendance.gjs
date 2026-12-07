import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { userPath } from "discourse/lib/url";
import DButton from "discourse/ui-kit/d-button";
import dAvatar from "discourse/ui-kit/helpers/d-avatar";
import { i18n } from "discourse-i18n";
import PostEventInvitees from "../modal/post-event-invitees/index.gjs";

export default class OccurrenceAttendance extends Component {
  @service modal;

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

  @action
  showParticipants() {
    this.modal.show(PostEventInvitees, {
      model: {
        event: this.args.event,
        readOnlyOccurrence: this.args.occurrence,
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
      <div class="event-occurrences__avatars">
        {{#each @occurrence.sample_users as |user|}}
          <a
            aria-label={{user.username}}
            data-user-card={{user.username}}
            href={{userPath user.username}}
          >
            {{dAvatar user imageSize="small"}}
          </a>
        {{/each}}
      </div>
      <span aria-atomic="true" class="sr-only" role="status">{{@dateLabel}}.
        {{this.participationLabel}}.</span>
    </section>
  </template>
}
