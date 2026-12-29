import Component from "@glimmer/component";
import { cached } from "@glimmer/tracking";
import { assert } from "@ember/debug";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { makeArray } from "discourse/lib/helpers";
import { removeAccents } from "discourse/lib/utilities";
import type Site from "discourse/models/site";
import DSelect, {
  type DSelectSignature,
} from "discourse/ui-kit/select/d-select";
import type { MultiSelectRecipeArg } from "discourse/ui-kit/select/recipes/-internals/recipe-args";
import {
  groupFullName,
  GroupOption,
  type GroupShape,
} from "discourse/ui-kit/select/recipes/groups/-internals/group-renderers";
import {
  type SelectCoreTexts,
  type SelectOption,
  selectOption,
  type SelectOptionLike,
  type SelectRecord,
  type SelectTexts,
  type SelectValue,
} from "discourse/ui-kit/select/select-engine";
import { i18n } from "discourse-i18n";

/**
 * The groups everyone belongs to implicitly, signed in or not. They have no members, so the
 * server's group search leaves them out unless asked for them.
 */
const PSEUDOGROUP_NAMES = new Set(["anonymous_users", "logged_in_users"]);

/** A group the picker offers; `automatic` decides whether `@automatic={{false}}` drops it. */
type GroupSource = GroupShape & { automatic?: boolean };

/** The group picker's arguments and the engine's forwarded presentation contract. */
interface DSelectGroupSignature {
  Args: Pick<
    DSelectSignature["Args"],
    | "ariaLabelledBy"
    | "ariaRequired"
    | "caretIcon"
    | "clearMode"
    | "describedBy"
    | "disabled"
    | "extraOptions"
    | "icon"
    | "id"
    | "invalid"
    | "maximum"
    | "maxVisibleChips"
    | "minimum"
    | "noneOption"
    | "onClose"
    | "variant"
    | MultiSelectRecipeArg
  > & {
    /** Held group ids, or names with `@emit="names"`. */
    value?: number | string | readonly (number | string)[] | null;
    /** Holds several groups; defaults to one, as DSelect does. */
    multiple?: boolean;
    /** Holds and emits group names instead of ids. Names and string ids can't be told apart, so both follow it. */
    emit?: "names";
    /** Offers automatic groups; defaults to true. */
    automatic?: boolean;
    /** Offers the everyone group; defaults to true. */
    everyone?: boolean;
    /** Offers the anonymous and logged-in users pseudogroups; defaults to true. */
    pseudogroups?: boolean;
    /** Ids of groups never offered; a held one stays selected. */
    exclude?: readonly number[];
    /** Ids of the only groups offered. */
    only?: readonly number[];
    /**
     * Groups to offer instead of the site's, as records or options, for a call site that loads
     * its own list. The other filters still apply, to action options too.
     */
    options?: readonly SelectOptionLike<GroupSource>[];
    /** The picker's texts, over its defaults. */
    texts?: SelectCoreTexts;
    /** Receives the held ids or names: an array when multiple, otherwise one or `null`. */
    onChange?: (value: (number | string)[] | number | string | null) => void;
  };
  Element: HTMLElement;
  Blocks: Pick<DSelectSignature["Blocks"], "option" | "selection" | "footer">;
}

/** Group names are one option in any case, as the server matches them; ids are unaffected. */
function caseInsensitiveKey(key: string): string {
  return key.toLowerCase();
}

/** The name a group's row shows. */
function shownName(option: SelectOption<GroupSource>): string {
  return option.label ?? option.record.name;
}

/** Folds case and accents, so "equipe" finds "Équipe". */
function fold(text: string): string {
  return removeAccents(text).toLowerCase();
}

/** Finds a group by either of the names its row shows. */
function matchesEitherName(record: SelectRecord, term: string): boolean {
  const group = record as SelectRecord & GroupShape;
  return [groupFullName(group), group.name].some(
    (name) => name && fold(name).includes(fold(term))
  );
}

/** Picks from the site's groups, filtered locally. */
export default class DSelectGroup extends Component<DSelectGroupSignature> {
  @service declare site: Site;

  /** The picker's texts: "Group" while it holds at most one, otherwise "Groups". */
  kindTexts: SelectTexts = {
    ariaLabel: (_values, context) =>
      context.multiple && this.args.maximum !== 1
        ? i18n("select_group.groups")
        : i18n("select_group.group"),
  };

  /**
   * The caller's groups, or the site's, after the filters, sorted by the label shown.
   */
  @cached
  get options(): SelectOption<GroupSource>[] {
    const exclude = new Set(this.args.exclude ?? []);
    const only = this.args.only ? new Set(this.args.only) : undefined;
    return this._allGroups
      .filter(
        ({ record: group }) =>
          (this.args.automatic !== false || !group.automatic) &&
          (this.args.everyone !== false || group.name !== "everyone") &&
          (this.args.pseudogroups !== false ||
            !PSEUDOGROUP_NAMES.has(group.name)) &&
          !exclude.has(group.id!) &&
          (!only || only.has(group.id!))
      )
      .sort((a, b) => shownName(a).localeCompare(shownName(b)));
  }

  /**
   * The caller's groups, or the site's, before the filters: a group is labelled by its full name
   * and described by its name, under the caller's own settings.
   */
  @cached
  get _allGroups(): SelectOption<GroupSource>[] {
    return (this.args.options ?? (this.site.groups as GroupSource[])).map(
      (entry) => {
        const option = selectOption(entry);
        const fullName = groupFullName(option.record);
        return option.with({
          label: fullName,
          description: fullName && option.record.name,
          ...option.settings,
        });
      }
    );
  }

  /**
   * The held groups, found before the filters, so one the filters leave out keeps its name.
   */
  get heldGroups(): SelectOption<GroupSource>[] {
    const held = new Set(
      makeArray(this.args.value as number | string | (number | string)[]).map(
        (value) => caseInsensitiveKey(String(value))
      )
    );
    return this._allGroups.filter(({ record }) =>
      held.has(caseInsensitiveKey(String(record[this.valueField])))
    );
  }

  /** Groups are held by id, or by name under `@emit="names"`. */
  get valueField() {
    return this.args.emit === "names" ? "name" : "id";
  }

  get selectedValue() {
    assert(
      'DSelectGroup: @emit must be "names" or undefined',
      this.args.emit === undefined || this.args.emit === "names"
    );
    const values = makeArray(
      this.args.value as number | string | (number | string)[] | null
    );
    return this.args.multiple ? values : (values[0] ?? null);
  }

  @action
  onChange(value: SelectValue) {
    const values = makeArray(value) as (number | string)[];
    this.args.onChange?.(this.args.multiple ? values : (values[0] ?? null));
  }

  <template>
    {{! TODO (select-kit-replacement-cleanup): Retain the legacy family class during rollout. }}
    <DSelect
      class="d-select-group"
      ...attributes
      @ariaLabelledBy={{@ariaLabelledBy}}
      @ariaRequired={{@ariaRequired}}
      @caretIcon={{@caretIcon}}
      @clearMode={{@clearMode}}
      @contentClass={{@contentClass}}
      @describedBy={{@describedBy}}
      @disabled={{@disabled}}
      @extraOptions={{@extraOptions}}
      @filterBy={{matchesEitherName}}
      @icon={{@icon}}
      @id={{@id}}
      @identifier={{@identifier}}
      @instanceContext={{@instanceContext}}
      @invalid={{@invalid}}
      @kind="select-group"
      @kindContext={{hash value=@value exclude=@exclude only=@only}}
      @kindTexts={{this.kindTexts}}
      @lockedValues={{@lockedValues}}
      @markerIcon={{@markerIcon}}
      @maximum={{@maximum}}
      @maxVisibleChips={{@maxVisibleChips}}
      @minimum={{@minimum}}
      @multiple={{@multiple}}
      @noneOption={{@noneOption}}
      @normalizeKey={{caseInsensitiveKey}}
      @onChange={{this.onChange}}
      @onClose={{@onClose}}
      @options={{this.options}}
      @suppressFooter={{not (has-block "footer")}}
      @texts={{@texts}}
      @value={{this.selectedValue}}
      @valueField={{this.valueField}}
      @valueRecords={{this.heldGroups}}
      @variant={{@variant}}
    >
      <:option as |option config|>
        {{#if (has-block "option")}}
          {{yield option config to="option"}}
        {{else}}
          <GroupOption @option={{option}} @record={{option.record}} />
        {{/if}}
      </:option>
      <:selection as |option config|>
        {{#if (has-block "selection")}}
          {{yield option config to="selection"}}
        {{else}}
          {{option.label}}
        {{/if}}
      </:selection>
      <:footer as |state config|>
        {{yield state config to="footer"}}
      </:footer>
    </DSelect>
  </template>
}
