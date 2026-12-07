import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { debounce } from "discourse/lib/decorators";
import DButton from "discourse/ui-kit/d-button";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DFilterInput from "discourse/ui-kit/d-filter-input";
import DModal from "discourse/ui-kit/d-modal";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import { i18n } from "discourse-i18n";
import ToggleInvitees from "../../toggle-invitees.gjs";
import User from "./user.gjs";

const RecurrenceScopeFilter = <template>
  <ul class="nav nav-pills invitees-recurrence-filter">
    <li>
      <button
        class={{if (eq @scope "this_event") "active"}}
        type="button"
        {{on "click" (fn @toggle "this_event")}}
      >
        {{i18n "discourse_post_event.invitees_modal.this_event"}}
      </button>
    </li>
    <li>
      <button
        class={{if (eq @scope "first_event_only") "active"}}
        type="button"
        {{on "click" (fn @toggle "first_event_only")}}
      >
        {{i18n "discourse_post_event.invitees_modal.first_event_only"}}
      </button>
    </li>
    <li>
      <button
        class={{if (eq @scope "this_and_following") "active"}}
        type="button"
        {{on "click" (fn @toggle "this_and_following")}}
      >
        {{i18n "discourse_post_event.models.invitee.this_and_following"}}
      </button>
    </li>
  </ul>
</template>;

export default class PostEventInviteesModal extends Component {
  @service discoursePostEventApi;

  @tracked filter = "";
  @tracked failed = false;
  @tracked isLoading = false;
  @tracked recurrenceScope = "this_event";
  @tracked type = "going";
  @tracked inviteesList;

  #requestId = 0;

  constructor() {
    super(...arguments);
    this.fetchInvitees();
  }

  get canManage() {
    return (
      !(
        this.args.model.occurrenceKey && this.recurrenceScope === "this_event"
      ) &&
      !this.args.model.readOnlyOccurrence &&
      this.args.model.event.canActOnDiscoursePostEvent
    );
  }

  get hasSuggestedUsers() {
    return this.canManage && this.inviteesList?.suggestedUsers?.length > 0;
  }

  get hasResults() {
    return this.inviteesList?.invitees?.length > 0 || this.hasSuggestedUsers;
  }

  get title() {
    if (this.args.model.readOnlyOccurrence) {
      return i18n("discourse_post_event.occurrence_participants.title", {
        date: this.args.model.dateLabel,
      });
    }
    return i18n(
      `discourse_post_event.invitees_modal.${
        this.args.model.title || "title_invited"
      }`
    );
  }

  get recurringForNewInvitee() {
    if (!this.args.model.isRecurring || this.type !== "going") {
      return false;
    }

    return (
      this.recurrenceScope === "this_and_following" ||
      (this.recurrenceScope === "this_event" &&
        this.args.model.event.isFutureOccurrence)
    );
  }

  get showRecurrenceScopes() {
    return (
      !this.args.model.readOnlyOccurrence &&
      this.args.model.isRecurring &&
      this.type === "going"
    );
  }

  @action
  toggleType(type) {
    if (this.type === type) {
      return;
    }
    this.type = type;
    this.recurrenceScope = "this_event";
    this.#reload();
  }

  @action
  toggleRecurrenceScope(scope) {
    this.recurrenceScope = scope;
    this.#reload();
  }

  @debounce(250)
  onFilterChanged(event) {
    if (this.isDestroying) {
      return;
    }
    this.filter = event.target.value;
    this.#reload();
  }

  @action
  async removeInvitee(invitee) {
    await this.discoursePostEventApi.leaveEvent(this.args.model.event, invitee);

    this.inviteesList.remove(invitee);
  }

  @action
  async addInvitee(user) {
    const invitee = await this.discoursePostEventApi.joinEvent(
      this.args.model.event,
      {
        status: this.type,
        recurring: this.recurringForNewInvitee,
        user_id: user.id,
      }
    );

    this.inviteesList.add(invitee);
  }

  @action
  async fetchInvitees() {
    const requestId = ++this.#requestId;
    this.isLoading = true;
    this.failed = false;
    const list = await this.#loadList().catch(() => null);
    if (this.isDestroying || requestId !== this.#requestId) {
      return;
    }
    if (list) {
      this.inviteesList = list;
    }
    this.failed = !list;
    this.isLoading = false;
  }

  #reload() {
    if (this.args.model.readOnlyOccurrence) {
      this.inviteesList = null;
    }
    return this.fetchInvitees();
  }

  async #loadList() {
    const { event, readOnlyOccurrence, occurrenceKey } = this.args.model;
    if (!readOnlyOccurrence) {
      return this.discoursePostEventApi.listEventInvitees(event, {
        type: this.type,
        filter: this.filter,
        recurrence_scope: this.recurrenceScope,
        occurrence_key: occurrenceKey,
      });
    }

    const previous = this.inviteesList;
    const { users, next_user_id } =
      await this.discoursePostEventApi.occurrenceParticipants(event.id, {
        occurrence_key: readOnlyOccurrence.occurrence_key,
        starts_at: readOnlyOccurrence.starts_at,
        status: this.type,
        after_user_id: previous?.nextUserId,
        filter: this.filter,
      });
    return {
      invitees: [
        ...(previous?.invitees ?? []),
        ...users.map((user) => ({ user })),
      ],
      nextUserId: next_user_id,
    };
  }

  <template>
    <DModal
      class={{dConcatClass
        (if
          @model.readOnlyOccurrence
          "occurrence-participants"
          (or @model.extraClass "invited")
        )
        "post-event-invitees-modal"
      }}
      @closeModal={{@closeModal}}
      @title={{this.title}}
    >
      <:body>
        <DFilterInput
          aria-label={{i18n
            "discourse_post_event.invitees_modal.filter_placeholder"
          }}
          class={{unless @model.readOnlyOccurrence "filter"}}
          placeholder={{i18n
            "discourse_post_event.invitees_modal.filter_placeholder"
          }}
          @filterAction={{this.onFilterChanged}}
          @value={{this.filter}}
        />

        <ToggleInvitees
          @ended={{@model.readOnlyOccurrence.ended}}
          @toggle={{this.toggleType}}
          @viewType={{this.type}}
        />
        {{#if this.showRecurrenceScopes}}
          <RecurrenceScopeFilter
            @scope={{this.recurrenceScope}}
            @toggle={{this.toggleRecurrenceScope}}
          />
        {{/if}}
        <DConditionalLoadingSpinner
          @condition={{and this.isLoading (not this.inviteesList.nextUserId)}}
        >
          {{#if this.hasResults}}
            <ul class="invitees">
              {{#each this.inviteesList.invitees as |invitee|}}
                <li class="invitee">
                  <User @user={{invitee.user}} />

                  {{#if this.canManage}}
                    <DButton
                      class="btn-transparent btn-danger remove-invitee"
                      title={{i18n
                        "discourse_post_event.invitees_modal.remove_invitee"
                      }}
                      @action={{fn this.removeInvitee invitee}}
                      @icon="trash-can"
                    />
                  {{/if}}
                </li>
              {{/each}}
            </ul>
            {{#if this.hasSuggestedUsers}}
              <ul class="possible-invitees">
                {{#each this.inviteesList.suggestedUsers as |user|}}
                  <li class="invitee">
                    <User @user={{user}} />

                    {{#if this.canManage}}
                      <DButton
                        class="btn-default add-invitee"
                        title={{i18n
                          "discourse_post_event.invitees_modal.add_invitee"
                        }}
                        @action={{fn this.addInvitee user}}
                        @icon="plus"
                      />
                    {{/if}}
                  </li>
                {{/each}}
              </ul>
            {{/if}}
          {{else if (not this.failed)}}
            <p class="no-users">
              {{i18n "discourse_post_event.models.invitee.no_users"}}
            </p>
          {{/if}}
          {{#if this.failed}}
            <p role="alert">{{i18n
                "discourse_post_event.occurrence_participants.load_error"
              }}</p>
            <DButton
              @action={{this.fetchInvitees}}
              @label="discourse_post_event.upcoming_events_list.try_again"
            />
          {{else if this.inviteesList.nextUserId}}
            <DButton
              @action={{this.fetchInvitees}}
              @disabled={{this.isLoading}}
              @label="discourse_post_event.occurrence_participants.load_more"
            />
          {{/if}}
        </DConditionalLoadingSpinner>
      </:body>
    </DModal>
  </template>
}
