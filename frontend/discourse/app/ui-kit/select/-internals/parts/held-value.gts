import type { TemplateOnlyComponent } from "@ember/component/template-only";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import SelectEngine, {
  type SelectRecord,
  type SelectResolvedOption,
} from "discourse/ui-kit/select/select-engine";

interface HeldValueSignature {
  /** The component's arguments. */
  Args: {
    /** The held record. */
    record: SelectRecord;
    /** The select's engine, which resolves the record's option. */
    engine: SelectEngine;
    /** Draws the held option's icon before its label. */
    icon?: boolean;
    /** `false` draws only the icon. */
    label?: boolean;
    /** Whether the call site supplied a `:selection` block. */
    selectionBlock?: boolean;
    /** Whether the call site supplied an `:unresolved` block. */
    unresolvedBlock?: boolean;
  };
  /** The call site's blocks, passed through. */
  Blocks: {
    /** Draws the held option in place of its label. */
    selection?: [option: SelectResolvedOption];
    /** Draws a held value that couldn't be resolved. */
    unresolved?: [option: SelectResolvedOption];
  };
}

/**
 * A held value as the select shows it: its icon, then the call site's block or the held option's
 * label. Adds no title or hidden text: the visible label is the whole message.
 */
const HeldValue: TemplateOnlyComponent<HeldValueSignature> = <template>
  {{#let (@engine.heldOption @record) as |held|}}
    {{#if @icon}}
      {{#if held.icon}}
        {{dIcon held.icon class="d-select__selection-icon"}}
      {{/if}}
    {{/if}}
    {{#unless (eq @label false)}}
      {{#if held.unresolved}}
        {{#if @unresolvedBlock}}
          {{yield held to="unresolved"}}
        {{else}}
          <span class="d-select__unresolved">
            {{~held.label~}}
          </span>
        {{/if}}
      {{else if @selectionBlock}}
        {{yield held to="selection"}}
      {{else}}
        {{held.label}}
      {{/if}}
    {{/unless}}
  {{/let}}
</template>;

export default HeldValue;
