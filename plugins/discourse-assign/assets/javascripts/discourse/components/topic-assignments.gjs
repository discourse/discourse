import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import ComboBox from "discourse/select-kit/components/combo-box";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";
import Assignment from "./assignment.gjs";

export default class TopicAssignments extends Component {
  @service siteSettings;

  @tracked selectedAssignment = this.args.assignments.find((a) => a.id === 0);

  get assignmentOptions() {
    return this.args.assignments.map((a) => this.#toComboBoxOption(a));
  }

  @action
  selectAssignment(id) {
    this.selectedAssignment = this.args.assignments.find((a) => a.id === id);
  }

  #toComboBoxOption(assignment) {
    const option = { id: assignment.id };
    if (assignment.targetType === "Topic") {
      option.name = i18n("edit_assignments_modal.topic");
    } else {
      option.name = `${i18n("edit_assignments_modal.post")} #${
        assignment.postNumber
      }`;
    }
    return option;
  }

  <template>
    <div class="control-group target">
      <label id="assignment-target-label">
        {{~i18n "discourse_assign.assign_modal.assignment_label"~}}
      </label>
      {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
      {{#if this.siteSettings.enable_new_select_controls}}
        <DSelect
          @ariaLabelledBy="assignment-target-label"
          @clearMode="never"
          @onChange={{this.selectAssignment}}
          @options={{this.assignmentOptions}}
          @value={{this.selectedAssignment.id}}
        />
      {{else}}
        <ComboBox
          @content={{this.assignmentOptions}}
          @onChange={{this.selectAssignment}}
          @value={{this.selectedAssignment.id}}
        />
      {{/if}}
    </div>
    <Assignment
      @assignment={{this.selectedAssignment}}
      @onSubmit={{@onSubmit}}
      @showValidationErrors={{false}}
    />
  </template>
}
