import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { concat } from "@ember/helper";
import { action } from "@ember/object";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";
import { SPACECRAFT } from "../../../../../lib/select-fixtures.js";

export default class SelectionBlockSelectExample extends Component {
  @tracked value = this.args.multiple ? [301, 303] : 301;

  @action
  onChange(value) {
    this.value = value;
  }

  <template>
    <DSelect
      @identifier={{@identifier}}
      @labelField="name"
      @multiple={{@multiple}}
      @onChange={{this.onChange}}
      @options={{SPACECRAFT}}
      @texts={{hash
        placeholder=(i18n
          (if
            @multiple
            "styleguide.sections.select.placeholders.add_spacecraft"
            "styleguide.sections.select.placeholders.find_spacecraft"
          )
        )
      }}
      @value={{this.value}}
    >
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
                {{if craft.mission craft.mission (concat "#" craft.code)}}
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
    </DSelect>
  </template>
}
