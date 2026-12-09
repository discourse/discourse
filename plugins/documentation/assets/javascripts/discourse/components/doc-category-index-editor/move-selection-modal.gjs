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

  get positions() {
    return this.destination.targets.map((target) =>
      target
        ? i18n("documentation.move_selection.before", {
            item:
              target.title ||
              target.href ||
              i18n(
                "documentation.category_settings.sidebar_structure_editor.first_section_no_title"
              ),
          })
        : i18n("documentation.move_selection.end")
    );
  }

  get groups() {
    const groups = [];
    for (const [index, destination] of this.args.model.destinations.entries()) {
      const label = destination.parentLabel;
      if (!groups.length || groups.at(-1).label !== label) {
        groups.push({ label, options: [] });
      }
      groups
        .at(-1)
        .options.push({ value: String(index), label: destination.label });
    }
    return groups;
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
              <field.Control @includeNone={{false}} as |select|>
                {{#each this.groups as |group|}}
                  {{#if group.label}}
                    <optgroup label={{group.label}}>
                      {{#each group.options as |option|}}
                        <select.Option
                          @value={{option.value}}
                        >{{option.label}}</select.Option>
                      {{/each}}
                    </optgroup>
                  {{else}}
                    {{#each group.options as |option|}}
                      <select.Option
                        @value={{option.value}}
                      >{{option.label}}</select.Option>
                    {{/each}}
                  {{/if}}
                {{/each}}
              </field.Control>
            </form.Field>
            <form.Field
              @format="full"
              @name="position"
              @onSet={{this.changePosition}}
              @title={{i18n "documentation.move_selection.position"}}
              @type="select"
              as |field|
            >
              <field.Control @includeNone={{false}} as |select|>
                {{#each this.positions as |position index|}}
                  <select.Option @value={{index}}>{{position}}</select.Option>
                {{/each}}
              </field.Control>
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
