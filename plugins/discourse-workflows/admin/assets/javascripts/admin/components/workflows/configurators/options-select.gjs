import Component from "@glimmer/component";
import { bind } from "discourse/lib/decorators";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";

const STATIC_LIMIT = 10;

/**
 * The translation keys that ask for a choice, instead of naming what no choice means. Such a text
 * is a placeholder, never an option.
 */
const PROMPT_KEY = /(_placeholder|\.select_[^.]+)$/;

function typedRecord(text) {
  const name = text.trim();
  return { id: name, name };
}

function unresolvedRecord(id) {
  return { id, name: String(id) };
}

/**
 * Picks a field's value from `@options`, or from what `@load` answers. `@fixed` says the options
 * come from the node's schema, so their number never grows. `@none` is the key of the text shown
 * while nothing is held, and `@noneLabel` a text to show instead. With `@allowCreate` a typed text
 * is a value too. `@resolveValues` names a held value while the caller's options load.
 */
export default class OptionsSelect extends Component {
  get clearMode() {
    if (this.args.multiple || this.noneOption) {
      return undefined;
    }
    return this.args.required ? "never" : "button";
  }

  get noneOption() {
    return Boolean(
      !this.args.multiple &&
      !this.args.required &&
      this.noneText &&
      !PROMPT_KEY.test(this.args.none)
    );
  }

  get noneText() {
    return this.args.noneLabel || (this.args.none && i18n(this.args.none));
  }

  get resolveValues() {
    return (
      this.args.resolveValues ??
      (this.args.load ? this.resolveFromLoad : undefined)
    );
  }

  get texts() {
    return {
      ariaLabel: this.args.field?.title,
      ...(this.noneOption
        ? { noneLabel: this.noneText }
        : { placeholder: this.noneText || undefined }),
    };
  }

  /** An unset field is stored as an empty string or not at all. */
  get value() {
    return this.args.value === "" ? null : this.args.value;
  }

  get variant() {
    return this.args.fixed && this.args.options.length < STATIC_LIMIT
      ? "static"
      : undefined;
  }

  /** Names held values from the list as it is before any search. */
  @bind
  async resolveFromLoad(values) {
    const ids = values.map(String);
    const options = (await this.args.load(null)) || [];
    return options.filter(({ id }) => ids.includes(String(id)));
  }

  <template>
    <DSelect
      ...attributes
      @allowCreate={{@allowCreate}}
      @ariaLabelledBy={{@labelledBy}}
      @ariaRequired={{@field.required}}
      @clearMode={{this.clearMode}}
      @createOption={{if @allowCreate typedRecord}}
      @createUnresolvedRecord={{unresolvedRecord}}
      @describedBy={{@field.describedBy}}
      @disabled={{@field.disabled}}
      @id={{@field.id}}
      @invalid={{if @field.error true false}}
      @load={{@load}}
      @loadContext={{@loadContext}}
      @multiple={{@multiple}}
      @noneOption={{this.noneOption}}
      @onChange={{@onChange}}
      @options={{unless @load @options}}
      @resolveValues={{this.resolveValues}}
      @texts={{this.texts}}
      @value={{this.value}}
      @variant={{this.variant}}
    />
  </template>
}
