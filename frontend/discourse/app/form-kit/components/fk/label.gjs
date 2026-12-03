import { fn } from "@ember/helper";
import { on } from "@ember/modifier";

/** Native labels only forward clicks to labelable elements. */
function focusControl(fieldId, event) {
  const label = event.currentTarget;
  if (!fieldId || event.defaultPrevented) {
    return;
  }
  const interactive = event.target.closest?.(
    'a[href], button, input, select, textarea, summary, [tabindex], [role="button"], [contenteditable]:not([contenteditable="false"])'
  );
  if (interactive && label.contains(interactive)) {
    return;
  }
  const control = label.ownerDocument.getElementById(fieldId);
  if (!control || label.control || control.isContentEditable) {
    return;
  }
  control.focus();
}

const FKLabel = <template>
  <label
    for={{@fieldId}}
    ...attributes
    {{on "click" (fn focusControl @fieldId)}}
  >
    {{yield}}
  </label>
</template>;

export default FKLabel;
