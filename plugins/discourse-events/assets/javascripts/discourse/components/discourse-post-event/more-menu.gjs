import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { fn, hash } from "@ember/helper";
import EmberObject, { action } from "@ember/object";
import { service } from "@ember/service";
import DMenu from "discourse/float-kit/components/d-menu";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { exportEntity } from "discourse/lib/export-csv";
import { cook } from "discourse/lib/text";
import { applyValueTransformer } from "discourse/lib/transformer";
import DButton from "discourse/ui-kit/d-button";
import DCopyButton from "discourse/ui-kit/d-copy-button";
import DDropdownMenu from "discourse/ui-kit/d-dropdown-menu";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import { i18n } from "discourse-i18n";
import addEventToCalendar from "../../lib/add-event-to-calendar.js";
import { occurrenceLink } from "../../lib/occurrence-link.js";
import { buildParams, replaceRaw } from "../../lib/raw-event-helper.js";
import { showPostEventEditor } from "../../lib/show-post-event-editor.js";
import OccurrenceParticipants from "../modal/occurrence-participants.gjs";
import PostEventBulkInvite from "../modal/post-event-bulk-invite.gjs";
import PostEventInviteUserOrGroup from "../modal/post-event-invite-user-or-group.gjs";
import PostEventInvitees from "../modal/post-event-invitees/index.gjs";
import PostEventRecording from "../modal/post-event-recording.gjs";

export default class DiscoursePostEventMoreMenu extends Component {
  @service currentUser;
  @service dialog;
  @service modal;
  @service router;
  @service siteSettings;
  @service store;

  @tracked isSavingEvent = false;

  get expiredOrClosed() {
    return this.args.event.isExpired || this.args.event.isClosed;
  }

  get canActOnEvent() {
    return this.currentUser && this.args.event.canActOnDiscoursePostEvent;
  }

  // One entry per top-level item guard in the template, e.g. an anonymous
  // visitor on an ended event passes none of them.
  get hasItems() {
    return [
      this.dateLink,
      this.canAddToCalendar,
      this.canSendPmToCreator,
      this.canInvite,
      this.canSeeUpcomingEvents,
      this.shouldShowParticipants,
      this.canActOnEvent,
    ].some(Boolean);
  }

  get dateLink() {
    if (this.args.occurrence && this.args.event.post?.url) {
      return occurrenceLink(
        this.args.event,
        this.args.occurrence.occurrence_key ?? this.args.occurrence.starts_at
      );
    }
  }

  get canAddToCalendar() {
    return !this.expiredOrClosed;
  }

  get shouldShowParticipants() {
    return applyValueTransformer(
      "discourse-calendar-event-more-menu-should-show-participants",
      this.canActOnEvent &&
        !this.args.isStandaloneEvent &&
        (this.args.occurrence?.ended
          ? this.args.occurrence.going != null
          : this.args.event.stats?.invited > 0),
      {
        event: this.args.event,
      }
    );
  }

  get canInvite() {
    return (
      !this.expiredOrClosed && this.canActOnEvent && this.args.event.isPublic
    );
  }

  get canSeeUpcomingEvents() {
    return !this.args.event.isClosed && this.args.event.recurrence;
  }

  get canManageRecording() {
    const { event } = this.args;
    return (
      this.canActOnEvent &&
      event.livestream &&
      (event.isExpired || !!event.recordingUrl)
    );
  }

  get canBulkInvite() {
    return !this.expiredOrClosed && !this.args.event.isStandalone;
  }

  get canSendPmToCreator() {
    return (
      this.currentUser &&
      this.currentUser.username !== this.args.event.creator.username
    );
  }

  @action
  addToCalendar(occurrence) {
    this.menuApi.close();

    addEventToCalendar(this.args.event, occurrence, {
      series: !!this.args.occurrence && !occurrence,
    });
  }

  @action
  sendPMToCreator() {
    this.menuApi.close();

    this.args.composePrivateMessage(
      EmberObject.create(this.args.event.creator),
      EmberObject.create(this.args.event.post)
    );
  }

  @action
  upcomingEvents() {
    this.router.transitionTo("discourse-post-event-upcoming-events");
  }

  @action
  registerMenuApi(api) {
    this.menuApi = api;
  }

  @action
  async inviteUserOrGroup() {
    this.menuApi.close();

    try {
      this.modal.show(PostEventInviteUserOrGroup, {
        model: { event: this.args.event },
      });
    } catch (e) {
      popupAjaxError(e);
    }
  }

  @action
  exportPostEvent() {
    this.menuApi.close();

    exportEntity("post_event", {
      name: "post_event",
      id: this.args.event.id,
    });
  }

  @action
  bulkInvite() {
    this.menuApi.close();

    this.modal.show(PostEventBulkInvite, {
      model: {
        event: this.args.event,
        isRecurring: Boolean(this.args.event.recurrence),
      },
    });
  }

  @action
  async openEvent() {
    this.menuApi.close();

    this.dialog.yesNoConfirm({
      message: i18n("discourse_post_event.builder_modal.confirm_open"),
      didConfirm: async () => {
        this.isSavingEvent = true;

        try {
          const post = await this.store.find("post", this.args.event.id);
          this.args.event.isClosed = false;

          const eventParams = buildParams(
            this.args.event.startsAt,
            this.args.event.endsAt,
            this.args.event,
            this.siteSettings
          );

          const newRaw = replaceRaw(eventParams, post.raw);

          if (newRaw) {
            const props = {
              raw: newRaw,
              edit_reason: i18n("discourse_post_event.edit_reason_opened"),
            };

            const cooked = await cook(newRaw);
            props.cooked = cooked.string;
            await post.save(props);
          }
        } catch (e) {
          popupAjaxError(e);
        } finally {
          this.isSavingEvent = false;
        }
      },
    });
  }

  @action
  editPostEvent() {
    this.menuApi.close();

    showPostEventEditor({
      modal: this.modal,
      store: this.store,
      event: this.args.event,
    });
  }

  @action
  manageRecording() {
    this.menuApi.close();

    this.modal.show(PostEventRecording, { model: { event: this.args.event } });
  }

  @action
  showParticipants() {
    this.menuApi.close();

    const occurrence = this.args.occurrence;
    if (occurrence?.ended) {
      return this.modal.show(OccurrenceParticipants, {
        model: {
          eventId: this.args.event.id,
          startsAt: occurrence.starts_at,
          occurrenceKey: occurrence.occurrence_key,
          dateLabel: this.args.dateLabel,
          ended: true,
        },
      });
    }

    this.modal.show(PostEventInvitees, {
      model: {
        event: this.args.event,
        isRecurring: Boolean(this.args.event.recurrence),
        occurrenceKey: occurrence?.occurrence_key,
        title: this.args.event.title,
        extraClass: this.args.event.extraClass,
      },
    });
  }

  @action
  async closeEvent() {
    this.menuApi.close();

    this.dialog.yesNoConfirm({
      message: i18n("discourse_post_event.builder_modal.confirm_close"),
      didConfirm: () => {
        this.isSavingEvent = true;
        return this.store.find("post", this.args.event.id).then((post) => {
          this.args.event.isClosed = true;

          const eventParams = buildParams(
            this.args.event.startsAt,
            this.args.event.endsAt,
            this.args.event,
            this.siteSettings
          );

          const newRaw = replaceRaw(eventParams, post.raw);

          if (newRaw) {
            const props = {
              raw: newRaw,
              edit_reason: i18n("discourse_post_event.edit_reason_closed"),
            };

            return cook(newRaw)
              .then((cooked) => {
                props.cooked = cooked.string;
                return post.save(props);
              })
              .finally(() => {
                this.isSavingEvent = false;
              });
          }
        });
      },
    });
  }

  <template>
    {{#if this.hasItems}}
      <DMenu
        @ariaLabel={{i18n "more_options"}}
        @icon="ellipsis"
        @identifier="discourse-post-event-more-menu"
        @onRegisterApi={{this.registerMenuApi}}
        @title={{i18n "more_options"}}
        @triggerClass={{dConcatClass
          "more-dropdown"
          "btn-small"
          "btn-default"
          (if this.isSavingEvent "--saving")
        }}
      >
        <:content>
          <DDropdownMenu as |dropdown|>
            {{#if this.dateLink}}
              <dropdown.item>
                <DCopyButton
                  @copyClass="btn-transparent event-occurrences__copy"
                  @icon="link"
                  @translatedLabel={{i18n
                    "discourse_post_event.occurrences.copy_link"
                  }}
                  @translatedLabelAfterCopy={{i18n
                    "discourse_post_event.occurrences.link_copied"
                  }}
                  @value={{this.dateLink}}
                />
              </dropdown.item>
            {{/if}}
            {{#if this.canAddToCalendar}}
              {{#if @occurrence}}
                <dropdown.item class="add-occurrence-to-calendar">
                  <DButton
                    @action={{fn this.addToCalendar @occurrence}}
                    @icon="calendar-day"
                    @label="discourse_post_event.occurrences.add_date_to_calendar"
                  />
                </dropdown.item>
              {{/if}}
              <dropdown.item class="add-to-calendar">
                <DButton
                  @action={{fn this.addToCalendar null}}
                  @icon="file"
                  @label={{if
                    @occurrence
                    "discourse_post_event.occurrences.add_series_to_calendar"
                    "discourse_post_event.add_to_calendar"
                  }}
                />
              </dropdown.item>
            {{/if}}

            {{#if this.canSendPmToCreator}}
              <dropdown.item class="send-pm-to-creator">
                <DButton
                  class="btn-transparent"
                  @action={{this.sendPMToCreator}}
                  @icon="envelope"
                  @translatedLabel={{i18n
                    "discourse_post_event.send_pm_to_creator"
                    (hash username=@event.creator.username)
                  }}
                />
              </dropdown.item>
            {{/if}}

            {{#if this.canInvite}}
              <dropdown.item class="invite-user-or-group">
                <DButton
                  class="btn-transparent"
                  @action={{this.inviteUserOrGroup}}
                  @icon="user-plus"
                  @translatedLabel={{i18n "discourse_post_event.invite"}}
                />
              </dropdown.item>
            {{/if}}

            {{#if this.canSeeUpcomingEvents}}
              <dropdown.item class="upcoming-events">
                <DButton
                  class="btn-transparent"
                  @action={{this.upcomingEvents}}
                  @icon="far-calendar-plus"
                  @translatedLabel={{i18n
                    "discourse_post_event.upcoming_events.title"
                  }}
                />
              </dropdown.item>
            {{/if}}

            {{#if this.shouldShowParticipants}}
              <dropdown.item class="show-all-participants">
                <DButton
                  class="btn-transparent"
                  @action={{this.showParticipants}}
                  @icon="user-group"
                  @label="discourse_post_event.show_participants"
                />
              </dropdown.item>

              <dropdown.divider />
            {{/if}}
            {{#if this.canActOnEvent}}
              <dropdown.item class="export-event">
                <DButton
                  class="btn-transparent"
                  @action={{this.exportPostEvent}}
                  @icon="file-csv"
                  @label="discourse_post_event.export_event"
                />
              </dropdown.item>

              {{#if this.canBulkInvite}}
                <dropdown.item class="bulk-invite">
                  <DButton
                    class="btn-transparent"
                    @action={{this.bulkInvite}}
                    @icon="file-arrow-up"
                    @label="discourse_post_event.bulk_invite"
                  />
                </dropdown.item>
              {{/if}}

              {{#if @event.isClosed}}
                <dropdown.item class="open-event">
                  <DButton
                    class="btn-transparent"
                    @action={{this.openEvent}}
                    @disabled={{this.isSavingEvent}}
                    @icon="unlock"
                    @label="discourse_post_event.open_event"
                  />
                </dropdown.item>
              {{else}}
                <dropdown.item class="edit-event">
                  <DButton
                    class="btn-transparent"
                    @action={{this.editPostEvent}}
                    @icon="pencil"
                    @label="discourse_post_event.edit_event"
                  />
                </dropdown.item>

                {{#unless @event.isExpired}}
                  <dropdown.item class="close-event">
                    <DButton
                      class="btn-transparent --danger"
                      @action={{this.closeEvent}}
                      @disabled={{this.isSavingEvent}}
                      @icon="xmark"
                      @label="discourse_post_event.close_event"
                    />
                  </dropdown.item>
                {{/unless}}
              {{/if}}

              {{#if this.canManageRecording}}
                <dropdown.item class="manage-recording">
                  <DButton
                    class="btn-transparent"
                    @action={{this.manageRecording}}
                    @icon="video"
                    @label={{if
                      @event.recordingUrl
                      "discourse_post_event.recording_modal.edit_title"
                      "discourse_post_event.recording.add"
                    }}
                  />
                </dropdown.item>
              {{/if}}
            {{/if}}
          </DDropdownMenu>
        </:content>
      </DMenu>
    {{/if}}
  </template>
}
