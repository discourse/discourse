import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DButton from "discourse/ui-kit/d-button";
import DModal from "discourse/ui-kit/d-modal";
import DModalCancel from "discourse/ui-kit/d-modal-cancel";
import {
  singleAssigneeAssignments,
  topicAssignmentTitle,
} from "../../lib/topic-assignment-editor.js";
import TopicAssignments from "../topic-assignments.gjs";

export default class EditTopicAssignments extends Component {
  @service assignmentActions;

  assignments = singleAssigneeAssignments(this.args.model.topic);

  get title() {
    return topicAssignmentTitle(this.args.model.topic);
  }

  @action
  async submit() {
    try {
      for (const assignment of this.assignments) {
        if (assignment.isEdited) {
          await this.assignmentActions.putAssignment(assignment);
        }
      }
      this.args.model.onSuccess?.();
      this.args.closeModal();
    } catch (error) {
      popupAjaxError(error);
    }
  }

  <template>
    <DModal class="assign" @closeModal={{@closeModal}} @title={{this.title}}>
      <:body>
        <TopicAssignments
          @assignments={{this.assignments}}
          @onSubmit={{this.submit}}
        />
      </:body>
      <:footer>
        <DButton
          class="btn-primary"
          @action={{this.submit}}
          @label="discourse_assign.assign_modal.assign"
        />
        <DModalCancel @close={{@closeModal}} />
      </:footer>
    </DModal>
  </template>
}
