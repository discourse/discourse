import Component from "@glimmer/component";
import { createCache, getValue } from "@glimmer/tracking/primitives/cache";
import { action } from "@ember/object";
import { guidFor } from "@ember/object/internals";
import { service } from "@ember/service";
import type SiteSettingsService from "discourse/services/site-settings";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { sameSettings } from "discourse/ui-kit/select/-internals/engine/select-option";
import type { SelectOptionAttributes } from "discourse/ui-kit/select/-internals/engine/types";
import SelectEngine, {
  type SelectRecord as SelectRecordModel,
  type SelectRow,
} from "discourse/ui-kit/select/select-engine";

interface SelectOptionContentSignature {
  /** The component's arguments. */
  Args: {
    /** The select's engine. */
    engine: SelectEngine;
    /** The row to draw. */
    descriptor: SelectRow;
    /**
     * The resolved option's icon, drawn before its content; omitted when a group block draws the
     * row.
     */
    icon?: string;
    /** Additional descriptions, such as the option's group header. */
    describedBy?: string;
    /** Stable id of the limit message describing cap-disabled options. */
    limitId?: string;
    /**
     * The roving highlight, driven from `DSelect` tracked state rather than the modifier's
     * imperative class, so it is rendered by the template and survives a re-render (the
     * windowed list re-renders rows out from under an out-of-band `classList` mutation).
     */
    active?: boolean;
    /** The last sticky row, which draws the rule under the sticky zone. */
    stickyLast?: boolean;
    /**
     * When true, the whole control is disabled/read-only and no option may be activated,
     * regardless of the row's own flag. Closing the overlay on lock is asynchronous (it
     * awaits the exit animation), so an option can stay clickable for that window — the
     * lock has to gate the activation itself, not only the close.
     */
    locked?: boolean;
  };
  /** The option's `<li>`. */
  Element: HTMLLIElement;
  /** The component's blocks. */
  Blocks: {
    /** Draws the option's label, given its record. */
    default: [SelectRecordModel];
  };
}

/**
 * One listbox option. A click runs `engine.activate`; keyboard activation clicks the row, so both
 * share one path. The highlight comes from `@active`.
 */
export default class SelectOptionContent extends Component<SelectOptionContentSignature> {
  /**
   * TODO(typescript-pending): Remove the extension when the settings factory exposes runtime keys.
   */
  @service
  declare siteSettings: SiteSettingsService & {
    support_mixed_text_direction: boolean;
  };

  /** The id of the option's description. */
  descriptionId = `d-select-option-description-${guidFor(this)}`;

  /** The id of the option's label. */
  labelId = `d-select-option-label-${guidFor(this)}`;

  /** The id of the hint read for a locked value. */
  lockedHintId = `d-select-option-locked-${guidFor(this)}`;

  /**
   * Descriptor wrappers are rebuilt by the list even when row extension inputs are unchanged.
   */
  #attributes?: {
    engine: SelectEngine;
    descriptor: SelectRow;
    cache: ReturnType<typeof createCache<SelectOptionAttributes>>;
  };

  /** The classes and title the `optionAttributes` steps give this row. */
  get customAttributes(): SelectOptionAttributes {
    return this.#resolveAttributes(this.args.engine, this.args.descriptor);
  }

  /** The label the row's resolved option shows. */
  get name(): string {
    const { resolved, record } = this.args.descriptor;
    return resolved ? resolved.label : this.args.engine.getRecordLabel(record);
  }

  /** The description the row's resolved option shows, if any. */
  get description(): string | undefined {
    const { resolved, option } = this.args.descriptor;
    return resolved ? resolved.description : option.description;
  }

  /**
   * The option's `aria-describedby` ids: `@describedBy`, its description, the limit message when
   * the cap disables it, and the hint when its value is locked.
   */
  get describedBy(): string | undefined {
    return (
      [
        this.args.describedBy,
        this.description ? this.descriptionId : undefined,
        this.args.descriptor.flags.capDisabled ? this.args.limitId : undefined,
        this.args.descriptor.flags.locked ? this.lockedHintId : undefined,
      ]
        .filter(Boolean)
        .join(" ") || undefined
    );
  }

  /** The descriptor id as a DOM attribute, including an empty value for the none row. */
  get value(): string {
    return String(this.args.descriptor.value ?? "");
  }

  /**
   * Ignores clicks on a disabled row or a locked control; keyboard activation arrives as a click
   * too.
   */
  @action
  handleClick(): void {
    if (this.args.locked || this.args.descriptor.flags.disabled) {
      return;
    }
    this.args.engine.activate(this.args.descriptor.option);
  }

  /**
   * Rebuilds the attributes only when the row's record, resolved option, settings, or
   * selected/disabled flags change.
   */
  #resolveAttributes(
    engine: SelectEngine,
    descriptor: SelectRow
  ): SelectOptionAttributes {
    const previous = this.#attributes;
    if (
      !previous ||
      previous.engine !== engine ||
      previous.descriptor.record !== descriptor.record ||
      previous.descriptor.resolved !== descriptor.resolved ||
      !sameSettings(
        previous.descriptor.option.settings,
        descriptor.option.settings
      ) ||
      previous.descriptor.flags.selected !== descriptor.flags.selected ||
      previous.descriptor.flags.disabled !== descriptor.flags.disabled
    ) {
      this.#attributes = {
        engine,
        descriptor,
        cache: createCache(() => engine.optionAttributes(descriptor)),
      };
    }
    return getValue(this.#attributes!.cache)!;
  }

  <template>
    {{#let this.customAttributes as |custom|}}
      <li
        aria-describedby={{this.describedBy}}
        aria-labelledby={{if this.description this.labelId}}
        aria-selected={{unless
          @descriptor.flags.action
          (if @descriptor.flags.selected "true" "false")
        }}
        class={{dConcatClass
          "d-select__option"
          (if @active "--active")
          (if @descriptor.flags.sticky "--sticky")
          (if @stickyLast "--sticky-last")
          (if @descriptor.flags.selected "--selected")
          (if @descriptor.flags.locked "--locked")
          (if @descriptor.flags.create "--create")
          (if @descriptor.flags.none "--none")
          (if @descriptor.flags.groupHeader "--action-header")
          (if @descriptor.flags.groupFooter "--action-footer")
          custom.classes
        }}
        data-name={{this.name}}
        data-value={{this.value}}
        role="option"
        title={{custom.title}}
        ...attributes
        {{on "click" this.handleClick}}
      >
        {{! The row's name comes from its contents, so markers stay hidden; aria-selected
          carries the state. }}
        {{#if @descriptor.flags.action}}
          {{! An action row never becomes a value, so a marker would claim a state it cannot have. }}
        {{else if @descriptor.flags.create}}
          {{! The create row's plus takes the marker's place. }}
        {{else if @engine.showsSelectionMarkers}}
          {{#if @engine.selectedIcon}}
            {{dIcon
              @engine.selectedIcon
              class="d-select__option-selected-icon"
            }}
          {{else}}
            {{! The hollow square pair reads as a checkbox, and the solid variant is absent from
            the icon sprite. The checked glyph sits over the box and the stylesheet shows it, so
            toggling keeps both and the tick can animate in and out. }}
            <span class="d-select__option-selected-icon --checkbox">
              {{dIcon "far-square"}}
              {{dIcon "far-square-check" class="d-select__option-tick"}}
            </span>
          {{/if}}
        {{/if}}
        {{#if @icon}}
          {{dIcon @icon class="d-select__option-icon"}}
        {{/if}}
        {{#if this.description}}
          <span class="d-select__option-content">
            <span id={{this.labelId}}>{{yield @descriptor.record}}</span>
            <span
              class="d-select__option-description"
              dir={{if this.siteSettings.support_mixed_text_direction "auto"}}
              id={{this.descriptionId}}
            >
              {{this.description}}
            </span>
          </span>
        {{else}}
          {{yield @descriptor.record}}
        {{/if}}
        {{#if @descriptor.flags.locked}}
          {{! Hidden, so it stays out of the option's name and is read only as its description. }}
          <span
            class="d-select__option-locked-hint"
            hidden
            id={{this.lockedHintId}}
          >
            {{~@engine.text "lockedHint" (hash item=this.name)~}}
          </span>
        {{/if}}
      </li>
    {{/let}}
  </template>
}
