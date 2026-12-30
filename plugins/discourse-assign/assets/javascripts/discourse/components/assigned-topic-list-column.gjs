import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import AssignActionsDropdown from "./assign-actions-dropdown.js";

export default class AssignedTopicListColumn extends Component {
  @service assignmentActions;
  @service router;

  @action
  async unassign(targetId, targetType = "Topic") {
    await this.assignmentActions.unassign(targetId, targetType);
    this.router.refresh();
  }

  @action
  reassign(topic) {
    this.assignmentActions.showAssignModal(topic, {
      onSuccess: () => this.router.refresh(),
    });
  }

  @action
  async removeAssignment(id, topic) {
    await this.assignmentActions.removeAssignment(id, topic);
    this.router.refresh();
  }

  <template>
    {{#if @topic.assigned_to_user}}
      <AssignActionsDropdown
        @assignee={{@topic.assigned_to_user.username}}
        @reassign={{this.reassign}}
        @removeAssignment={{this.removeAssignment}}
        @topic={{@topic}}
        @unassign={{this.unassign}}
      />
    {{else if @topic.assigned_to_group}}
      <AssignActionsDropdown
        @assignee={{@topic.assigned_to_group.name}}
        @group={{true}}
        @reassign={{this.reassign}}
        @removeAssignment={{this.removeAssignment}}
        @topic={{@topic}}
        @unassign={{this.unassign}}
      />
    {{else}}
      <AssignActionsDropdown
        @reassign={{this.reassign}}
        @removeAssignment={{this.removeAssignment}}
        @topic={{@topic}}
        @unassign={{this.unassign}}
      />
    {{/if}}
  </template>
}
