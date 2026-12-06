import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { debounce } from "discourse/lib/decorators";
import DButton from "discourse/ui-kit/d-button";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DFilterInput from "discourse/ui-kit/d-filter-input";
import DModal from "discourse/ui-kit/d-modal";
import { i18n } from "discourse-i18n";
import ToggleInvitees from "../toggle-invitees.gjs";
import User from "./post-event-invitees/user.gjs";

export default class OccurrenceParticipants extends Component {
  @service discoursePostEventApi;

  @tracked failed = false;
  @tracked filter = "";
  @tracked loading = false;
  @tracked nextUserId = null;
  @tracked status = "going";
  @tracked users = [];

  #requestId = 0;

  constructor() {
    super(...arguments);
    this.load();
  }

  @debounce(250)
  filterParticipants(event) {
    if (this.isDestroying) {
      return;
    }
    this.filter = event.target.value;
    this.nextUserId = null;
    this.users = [];
    this.load();
  }

  @action
  setStatus(status) {
    if (this.status === status) {
      return;
    }
    this.status = status;
    this.nextUserId = null;
    this.users = [];
    this.load();
  }

  @action
  async load() {
    const requestId = ++this.#requestId;
    const { eventId, startsAt, occurrenceKey } = this.args.model;
    this.loading = true;
    this.failed = false;
    try {
      const { users, next_user_id } =
        await this.discoursePostEventApi.occurrenceParticipants(eventId, {
          ...(occurrenceKey
            ? { occurrence_key: occurrenceKey }
            : { starts_at: startsAt }),
          status: this.status,
          after_user_id: this.nextUserId,
          filter: this.filter,
        });
      if (requestId === this.#requestId && !this.isDestroying) {
        this.users = [...this.users, ...users];
        this.nextUserId = next_user_id;
      }
    } catch {
      if (requestId === this.#requestId && !this.isDestroying) {
        this.failed = true;
      }
    } finally {
      if (requestId === this.#requestId && !this.isDestroying) {
        this.loading = false;
      }
    }
  }

  <template>
    <DModal
      class="post-event-invitees-modal occurrence-participants"
      @closeModal={{@closeModal}}
      @title={{i18n
        "discourse_post_event.occurrence_participants.title"
        date=@model.dateLabel
      }}
    >
      <:body>
        <DFilterInput
          aria-label={{i18n
            "discourse_post_event.invitees_modal.filter_placeholder"
          }}
          placeholder={{i18n
            "discourse_post_event.invitees_modal.filter_placeholder"
          }}
          @filterAction={{this.filterParticipants}}
          @value={{this.filter}}
        />
        <ToggleInvitees
          @ended={{@model.ended}}
          @toggle={{this.setStatus}}
          @viewType={{this.status}}
        />
        <DConditionalLoadingSpinner
          @condition={{and this.loading (not this.users.length)}}
        >
          <ul class="invitees">
            {{#each this.users key="id" as |user|}}
              <li class="invitee"><User @user={{user}} /></li>
            {{else}}
              {{#unless this.failed}}
                <li class="no-users">{{i18n
                    "discourse_post_event.models.invitee.no_users"
                  }}</li>
              {{/unless}}
            {{/each}}
          </ul>
          {{#if this.failed}}
            <p role="alert">{{i18n
                "discourse_post_event.occurrence_participants.load_error"
              }}</p>
            <DButton
              @action={{this.load}}
              @label="discourse_post_event.upcoming_events_list.try_again"
            />
          {{else if this.nextUserId}}
            <DButton
              @action={{this.load}}
              @disabled={{this.loading}}
              @label="discourse_post_event.occurrence_participants.load_more"
            />
          {{/if}}
        </DConditionalLoadingSpinner>
      </:body>
    </DModal>
  </template>
}
