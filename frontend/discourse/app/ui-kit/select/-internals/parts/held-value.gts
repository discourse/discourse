import type { TemplateOnlyComponent } from "@ember/component/template-only";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import SelectEngine, {
  type SelectRecord,
  type SelectResolvedOption,
} from "discourse/ui-kit/select/select-engine";

interface HeldValueSignature {
  Args: {
    record: SelectRecord;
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
  Blocks: {
    selection?: [option: SelectResolvedOption];
    unresolved?: [option: SelectResolvedOption];
  };
}

/**
 * A held value as the select shows it: its icon, then the call site's block or the built-in
 * label. The label is the held option's `label`, the same text the typeahead input, the
 * trigger's accessible name and announcements use, so every surface says the same words. An
 * unresolved value reads as "Unknown item (id)" unless a consumer named it.
 *
 * The visible text is the whole message on purpose: no tooltip or screen-reader-only text adds
 * to it, because a `title` here is never announced (focus sits on the enclosing trigger or
 * chip) and hidden text would tell screen readers something sighted users never see. The icon
 * is decorative, since the label beside it names the value.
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
