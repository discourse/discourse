import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import DSelect from "discourse/ui-kit/select/d-select";
import { selectOption } from "discourse/ui-kit/select/select-engine";
import { i18n } from "discourse-i18n";
import { FLEET, fleetLabels } from "../../../../../lib/select-fixtures.js";

export default class GroupFooterSelectExample extends Component {
  @tracked value = [];

  /** Ends each group with an action that adds all of its craft; the label names the group. */
  @action
  groupFooter(key, options) {
    return selectOption(
      {
        id: `kind:${key}`,
        name: i18n("styleguide.sections.select.content.group_footer_label", {
          group: this.kindLabel(key),
        }),
      },
      { onSelect: (_record, control) => control.selectMany(options) }
    );
  }

  @action
  groupHeader(key) {
    return this.kindLabel(key);
  }

  @action
  onChange(value) {
    this.value = value;
  }

  @action
  kindLabel(key) {
    return fleetLabels()[key] ?? key;
  }

  <template>
    <DSelect
      @groupBy="kind"
      @groupFooter={{this.groupFooter}}
      @groupHeader={{this.groupHeader}}
      @identifier="sg-group-footer"
      @labelField="name"
      @multiple={{true}}
      @onChange={{this.onChange}}
      @options={{FLEET}}
      @texts={{hash
        placeholder=(i18n
          "styleguide.sections.select.placeholders.find_spacecraft"
        )
      }}
      @value={{this.value}}
    >
      <:groupFooter as |option config group|>
        <span class="select-examples__group-footer">
          {{dIcon "plus"}}
          {{i18n
            "styleguide.sections.select.content.group_footer_label"
            group=(this.kindLabel group.key)
          }}
        </span>
      </:groupFooter>
    </DSelect>
  </template>
}
