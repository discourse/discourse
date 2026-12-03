import Component from "@glimmer/component";
import { service } from "@ember/service";
import SelectEnum from "discourse/components/setting-field/-internals/select-enum";
import { selectOption } from "discourse/ui-kit/select/select-engine";
import { i18n } from "discourse-i18n";

export default class SettingFieldEnum extends Component {
  @service siteSettings;

  /** The picker drawn under the new select controls. */
  SelectControl = SelectEnum;

  get rawChoices() {
    return (
      this.args.definition.valid_values ?? this.args.definition.choices ?? []
    );
  }

  get hasBlankChoice() {
    return this.rawChoices.includes("");
  }

  get includeNone() {
    if (this.hasBlankChoice) {
      return true;
    }

    return this.args.definition.allows_none;
  }

  get choices() {
    return this.rawChoices
      .filter((choice) => choice != null && choice !== "")
      .map((choice) =>
        typeof choice === "object"
          ? { value: String(choice.value), name: choice.name }
          : { value: String(choice), name: String(choice) }
      );
  }

  /**
   * The options the old controls offer. A stored value that is no longer a choice keeps its own
   * option, after a disabled none row, so the browser doesn't select the first choice instead.
   */
  get options() {
    const selected = this.selectedValue;

    if (
      selected === "" ||
      this.choices.some(({ value }) => value === selected)
    ) {
      return this.choices;
    }

    return [
      selectOption(
        { value: selected, name: i18n("admin.settings.none") },
        { disabled: true }
      ),
      ...this.choices,
      { value: selected, name: selected },
    ];
  }

  /**
   * Whether the picker offers a clear button: the setting's default is blank, so the server takes a
   * blank value, and blank isn't already a choice to pick or offered through a none option.
   */
  get clearable() {
    return (
      this.args.definition.default === "" &&
      !this.offersNone &&
      !this.choices.some((choice) => choice.value === "")
    );
  }

  /** Whether the picker offers a none option; a field that isn't required may be left blank. */
  get offersNone() {
    return this.includeNone ?? !this.args.definition.required;
  }

  get selectedValue() {
    return String(this.args.field.value ?? "");
  }

  <template>
    {{! TODO (select-kit-replacement-cleanup): Remove the native select branch after rollout. }}
    {{#if this.siteSettings.enable_new_select_controls}}
      <@field.Control>
        <this.SelectControl
          @ariaLabel={{@field.title}}
          @choices={{this.choices}}
          @clearable={{this.clearable}}
          @disabled={{@field.disabled}}
          @offersNone={{this.offersNone}}
          @onChange={{@field.set}}
          @value={{@field.value}}
        />
      </@field.Control>
    {{else}}
      <@field.Control
        @includeNone={{this.includeNone}}
        @labelField="name"
        @nonePlaceholder={{if this.includeNone (i18n "admin.settings.none")}}
        @options={{this.options}}
        @valueField="value"
      />
    {{/if}}
  </template>
}
