import Component from "@glimmer/component";
import type Owner from "@ember/owner";
import { service } from "@ember/service";
import { assertNoRemovedTextArgs } from "discourse/ui-kit/select/-internals/engine/select-texts";
import DSelect, {
  type DSelectSignature,
} from "discourse/ui-kit/select/d-select";
import type { MultiSelectRecipeArg } from "discourse/ui-kit/select/recipes/-internals/recipe-args";
import type {
  SelectCoreTexts,
  SelectTexts,
} from "discourse/ui-kit/select/select-engine";
import { i18n } from "discourse-i18n";

/** A locale as the site's locale settings list it. */
export interface LocaleRecord {
  /** The locale code, such as `pt_BR`, which is the value. */
  value: string;
  /** The language's name in the interface language, with its own name after it. */
  name: string;
}

/** The site settings the picker reads. */
interface LocaleSettings {
  available_locales: LocaleRecord[];
}

/** The locale picker's arguments and the engine's forwarded presentation contract. */
interface DSelectLocaleSignature {
  Args: Pick<
    DSelectSignature["Args"],
    | "ariaLabelledBy"
    | "clearMode"
    | "describedBy"
    | "disabled"
    | "id"
    | "invalid"
    | "maximum"
    | "multiple"
    | "noneOption"
    | "onChange"
    | "value"
    | "variant"
    | MultiSelectRecipeArg
  > & {
    /** The locales offered; defaults to every locale the site supports. */
    locales?: LocaleRecord[];
    /** The picker's texts, over its defaults. */
    texts?: SelectCoreTexts;
  };
  Element: HTMLElement;
}

/** Picks one or several of the site's locales, held by code. */
export default class DSelectLocale extends Component<DSelectLocaleSignature> {
  @service declare siteSettings: LocaleSettings;

  /** The picker's texts: "Language" while it holds at most one, otherwise "Languages". */
  kindTexts: SelectTexts = {
    ariaLabel: (_values, context) =>
      context.multiple && this.args.maximum !== 1
        ? i18n("select_locale.languages")
        : i18n("select_locale.language"),
  };

  constructor(owner: Owner, args: DSelectLocaleSignature["Args"]) {
    super(owner, args);
    assertNoRemovedTextArgs("DSelectLocale", args);
  }

  get locales(): LocaleRecord[] {
    return this.args.locales ?? this.siteSettings.available_locales;
  }

  <template>
    <DSelect
      ...attributes
      @ariaLabelledBy={{@ariaLabelledBy}}
      @clearMode={{@clearMode}}
      @describedBy={{@describedBy}}
      @disabled={{@disabled}}
      @id={{@id}}
      @identifier={{@identifier}}
      @instanceContext={{@instanceContext}}
      @invalid={{@invalid}}
      @kind="select-locale"
      @kindTexts={{this.kindTexts}}
      @legacyKind={{@legacyKind}}
      @lockedValues={{@lockedValues}}
      @maximum={{@maximum}}
      @multiple={{@multiple}}
      @noneOption={{@noneOption}}
      @onChange={{@onChange}}
      @options={{this.locales}}
      @texts={{@texts}}
      @value={{@value}}
      @valueField="value"
      @variant={{@variant}}
    />
  </template>
}
