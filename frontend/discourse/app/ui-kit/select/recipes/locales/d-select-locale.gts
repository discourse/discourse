import Component from "@glimmer/component";
import { action } from "@ember/object";
import type Owner from "@ember/owner";
import { service } from "@ember/service";
import { removeAccents } from "discourse/lib/utilities";
import { assertNoRemovedTextArgs } from "discourse/ui-kit/select/-internals/engine/select-texts";
import DSelect, {
  type DSelectSignature,
} from "discourse/ui-kit/select/d-select";
import type { MultiSelectRecipeArg } from "discourse/ui-kit/select/recipes/-internals/recipe-args";
import type {
  SelectCoreTexts,
  SelectOptionLike,
  SelectRecord,
  SelectTexts,
} from "discourse/ui-kit/select/select-engine";
import { i18n } from "discourse-i18n";

/** A locale as the site's locale settings list it. */
export interface LocaleRecord extends SelectRecord {
  /** The locale code, such as `pt_BR`, which is the value. */
  value: string;
  /** The language's name in the interface language, with its own name after it. */
  name: string;
  /** The language's name in itself, such as "Português (Brasil)". */
  native_name: string;
  /** The language's name in the interface language. */
  localized_name: string;
}

/** The site settings the picker reads. */
interface LocaleSettings {
  available_locales: LocaleRecord[];
}

/** The language tag a locale code stands for: `pt_BR` is `pt-BR`. */
function languageTag(record: SelectRecord | null | undefined) {
  return (record as LocaleRecord | null | undefined)?.value?.replaceAll(
    "_",
    "-"
  );
}

/** A locale's name in its own language, when it differs from its name in the interface language. */
function ownName(record: SelectRecord | null | undefined) {
  const locale = record as LocaleRecord | null | undefined;
  return locale?.native_name !== locale?.localized_name
    ? locale?.native_name
    : undefined;
}

/** Folds case and accents, so "francais" finds "Français". */
function fold(text: string): string {
  return removeAccents(text).toLowerCase();
}

/** The locale picker's arguments and the engine's forwarded presentation contract. */
interface DSelectLocaleSignature {
  Args: Pick<
    DSelectSignature["Args"],
    | "ariaLabelledBy"
    | "ariaRequired"
    | "clearMode"
    | "describedBy"
    | "disabled"
    | "icon"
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
    /** The locales offered, plain or wrapped with settings; defaults to every locale the site supports. */
    locales?: SelectOptionLike<LocaleRecord>[];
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

  get locales(): SelectOptionLike<LocaleRecord>[] {
    return this.args.locales ?? this.siteSettings.available_locales;
  }

  /** An empty code, which a user's locale holds while it follows the site's, holds no locale. */
  get value() {
    return this.args.value === "" ? null : this.args.value;
  }

  @action
  matches(record: SelectRecord, term: string): boolean {
    const { native_name, localized_name } = record as LocaleRecord;
    const folded = fold(term);
    return [native_name, localized_name].some((name) =>
      fold(name).includes(folded)
    );
  }

  <template>
    <DSelect
      ...attributes
      @ariaLabelledBy={{@ariaLabelledBy}}
      @ariaRequired={{@ariaRequired}}
      @clearMode={{@clearMode}}
      @describedBy={{@describedBy}}
      @disabled={{@disabled}}
      @filterBy={{this.matches}}
      @icon={{@icon}}
      @id={{@id}}
      @identifier={{@identifier}}
      @instanceContext={{@instanceContext}}
      @invalid={{@invalid}}
      @kind="select-locale"
      @kindTexts={{this.kindTexts}}
      @labelField="localized_name"
      @lockedValues={{@lockedValues}}
      @maximum={{@maximum}}
      @multiple={{@multiple}}
      @noneOption={{@noneOption}}
      @onChange={{@onChange}}
      @options={{this.locales}}
      @selectedIcon={{@selectedIcon}}
      @texts={{@texts}}
      @value={{this.value}}
      @valueField="value"
      @variant={{@variant}}
    >
      <:option as |option|>
        <span class="d-select-locale__option">
          {{~option.label~}}
          {{#let (ownName option.record) as |native|}}
            {{#if native}}
              <span
                class="d-select-locale__native"
                lang={{languageTag option.record}}
              >
                {{~native~}}
              </span>
            {{/if}}
          {{/let}}
        </span>
      </:option>
    </DSelect>
  </template>
}
