import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import Form from "discourse/components/form";
import DButton from "discourse/ui-kit/d-button";
import DModal from "discourse/ui-kit/d-modal";
import DModalCancel from "discourse/ui-kit/d-modal-cancel";
import { i18n } from "discourse-i18n";

export default class MoveSelectionModal extends Component {
  @tracked destinationIndex = 0;
  @tracked positionIndex = (this.destination?.targets.length ?? 0) - 1;
  data = { destination: "0", position: String(this.positionIndex) };

  get destination() {
    return this.args.model.destinations[this.destinationIndex];
  }

  get destinationOptions() {
    return this.args.model.destinations.map((destination, index) => ({
      value: String(index),
      label: destination.label,
    }));
  }

  get positionOptions() {
    return this.destination.targets.map((target, index) => ({
      value: String(index),
      label: target
        ? i18n("documentation.move_selection.before", {
            item:
              target.title ||
              target.href ||
              i18n(
                "documentation.category_settings.sidebar_structure_editor.first_section_no_title"
              ),
          })
        : i18n("documentation.move_selection.end"),
    }));
  }

  @action
  changeDestination(value, field) {
    field.set(field.name, value);
    this.destinationIndex = Number(value);
    this.positionIndex = this.destination.targets.length - 1;
    field.set("position", String(this.positionIndex));
  }

  @action
  changePosition(value, field) {
    field.set(field.name, value);
    this.positionIndex = Number(value);
  }

  @action
  move() {
    if (this.destination) {
      this.args.model.move(
        this.destination,
        this.destination.targets[this.positionIndex]
      );
      this.args.closeModal();
    }
  }

  <template>
    <DModal
      @closeModal={{@closeModal}}
      @title={{i18n "documentation.move_selection.title"}}
    >
      <:body>
        {{#if this.destination}}
          <Form @data={{this.data}} as |form|>
            <form.Field
              @format="full"
              @name="destination"
              @onSet={{this.changeDestination}}
              @title={{i18n "documentation.move_selection.destination"}}
              @type="select"
              as |field|
            >
              <field.Control
                @includeNone={{false}}
                @labelField="label"
                @options={{this.destinationOptions}}
                @valueField="value"
              />
            </form.Field>
            <form.Field
              @format="full"
              @name="position"
              @onSet={{this.changePosition}}
              @title={{i18n "documentation.move_selection.position"}}
              @type="select"
              as |field|
            >
              <field.Control
                @includeNone={{false}}
                @labelField="label"
                @options={{this.positionOptions}}
                @valueField="value"
              />
            </form.Field>
          </Form>
        {{else}}
          <p>{{i18n "documentation.move_selection.no_destinations"}}</p>
        {{/if}}
      </:body>
      <:footer>
        {{#if this.destination}}
          <DButton
            class="btn-primary"
            @action={{this.move}}
            @label="documentation.move_selection.move"
          />
        {{/if}}
        <DModalCancel @close={{@closeModal}} />
      </:footer>
    </DModal>
  </template>
}
