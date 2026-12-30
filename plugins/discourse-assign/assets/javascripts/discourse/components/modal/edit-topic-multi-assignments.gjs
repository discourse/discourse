import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DButton from "discourse/ui-kit/d-button";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DModal from "discourse/ui-kit/d-modal";
import DModalCancel from "discourse/ui-kit/d-modal-cancel";
import { i18n } from "discourse-i18n";
import { topicAssignmentTitle } from "../../lib/topic-assignment-editor.js";
import TopicAssignments from "../topic-assignments.gjs";

export default class EditTopicMultiAssignments extends Component {
  @service assignmentActions;
  @service siteSettings;

  @tracked editor;
  @tracked saving = false;

  formApi = { submit: () => {} };

  constructor() {
    super(...arguments);
    if (this.args.model.collectionData) {
      this.editor = this.args.model.collectionData;
    } else {
      this.#loadAssignments();
    }
  }

  get title() {
    return this.args.model.title ?? topicAssignmentTitle(this.topic);
  }

  get topic() {
    return this.args.model.topic;
  }

  @action
  submit() {
    return this.formApi.submit();
  }

  @action
  async saveCollection(data) {
    this.saving = true;
    try {
      if (this.args.model.onSave) {
        await this.args.model.onSave(data.assignments);
      } else {
        await this.assignmentActions.replaceTopicAssignments(
          this.topic,
          data.assignments
        );
      }
      this.args.model.onSuccess?.();
      this.args.closeModal();
    } catch (error) {
      popupAjaxError(error);
    } finally {
      this.saving = false;
    }
  }

  async #loadAssignments() {
    try {
      const editor = await this.assignmentActions.refreshTopicAssignments(
        this.topic
      );
      if (!this.isDestroying) {
        this.editor = {
          ...editor,
          assignments: editor.topic_assignments.map((assignment) => ({
            id: assignment.id,
            username:
              assignment.assigned_to_type === "User"
                ? assignment.assigned_to.username
                : null,
            group_name:
              assignment.assigned_to_type === "Group"
                ? assignment.assigned_to.name
                : null,
            avatar_template: assignment.assigned_to.avatar_template,
            flair_url: assignment.assigned_to.flair_url,
            flair_bg_color: assignment.assigned_to.flair_bg_color,
            flair_color: assignment.assigned_to.flair_color,
            note: assignment.note || "",
            status: assignment.status,
            showNote: Boolean(assignment.note),
          })),
        };
      }
    } catch (error) {
      popupAjaxError(error);
      this.args.closeModal();
    }
  }

  <template>
    <DModal class="assign" @closeModal={{@closeModal}} @title={{this.title}}>
      <:body>
        {{#if
          (and
            (gt this.topic.topic_assignments.length 1)
            (not this.siteSettings.assign_allow_multiple_topic_assignees)
          )
        }}
          <div class="alert alert-info">
            {{i18n "discourse_assign.multi_topic_assignments_disabled"}}
          </div>
        {{/if}}
        {{#if this.editor}}
          <TopicAssignments
            @allowNotes={{@model.allowNotes}}
            @allowStatuses={{@model.allowStatuses}}
            @collectionData={{this.editor}}
            @formApi={{this.formApi}}
            @onSubmit={{this.saveCollection}}
            @topicId={{this.topic.id}}
            @useDefaultSearch={{@model.useDefaultSearch}}
          />
        {{else}}
          <DConditionalLoadingSpinner @condition={{true}} />
        {{/if}}
      </:body>
      <:footer>
        <DButton
          class="btn-primary"
          @action={{this.submit}}
          @disabled={{or this.saving (not this.editor)}}
          @label="discourse_assign.save_assignments"
        />

        <DModalCancel @close={{@closeModal}} />
      </:footer>
    </DModal>
  </template>
}
