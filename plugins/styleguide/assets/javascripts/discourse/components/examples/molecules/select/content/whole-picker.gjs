import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";
import { FLEET, fleetLabels } from "../../../../../lib/select-fixtures.js";

export default class WholePickerSelectExample extends Component {
  @tracked value = [];

  @action
  groupIcon(key) {
    return (
      { observatories: "binoculars", planetary: "earth-americas" }[key] ??
      "box-archive"
    );
  }

  @action
  groupHeader(key) {
    return fleetLabels()[key] ?? key;
  }

  @action
  onChange(value) {
    this.value = value;
  }

  <template>
    <DSelect
      @groupBy="kind"
      @groupHeader={{this.groupHeader}}
      @identifier="sg-content-picker"
      @labelField="name"
      @multiple={{true}}
      @onChange={{this.onChange}}
      @options={{FLEET}}
      @texts={{hash
        placeholder=(i18n
          "styleguide.sections.select.content.picker_placeholder"
        )
      }}
      @value={{this.value}}
    >
      <:groupHeader as |option config group|>
        <span class="select-examples__group-header">
          {{dIcon (this.groupIcon group.key)}}
          {{option.label}}
        </span>
      </:groupHeader>
      <:option as |option|>
        {{#let option.record as |craft|}}
          <span class="select-examples__row --identity">
            <svg
              aria-hidden="true"
              class="select-examples__craft"
              style={{craft.glyphStyle}}
              viewBox="0 0 48 48"
            >
              <use
                href="/plugins/styleguide/images/glyph.svg#select-craft"
              ></use>
            </svg>
            <span class="select-examples__details">
              <span class="select-examples__primary">{{option.label}}</span>
              <span class="select-examples__secondary">
                {{if craft.status craft.status craft.mission}}
              </span>
            </span>
          </span>
        {{/let}}
      </:option>
      <:selection as |option|>
        <span class="select-examples__row --glyph">
          <svg
            aria-hidden="true"
            class="select-examples__craft --small"
            style={{option.record.glyphStyle}}
            viewBox="0 0 48 48"
          >
            <use href="/plugins/styleguide/images/glyph.svg#select-craft"></use>
          </svg>
          {{option.label}}
        </span>
      </:selection>
      <:footer as |state|>
        <span class="select-examples__footer-count">
          {{i18n
            "styleguide.sections.select.content.picker_selected"
            count=state.value.length
          }}
        </span>
      </:footer>
    </DSelect>
  </template>
}
