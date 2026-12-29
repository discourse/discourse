/**
 * What a press may focus on its own: form fields, buttons, links and tab stops. An element
 * with a negative `tabindex` is left out. A click would focus it, but it isn't a control.
 */
const FOCUSABLE =
  "a[href], button, input, select, textarea, [contenteditable], [tabindex]:not([tabindex^='-'])";

/**
 * Whether a press lands on something that takes focus itself, such as a search field or a
 * button. A select keeps focus where it is for any other press inside it.
 *
 * @param event - The press.
 * @returns True when the browser's own focus change should stand.
 */
export function pressTakesFocus(event: MouseEvent): boolean {
  return (
    event.target instanceof Element && event.target.closest(FOCUSABLE) !== null
  );
}
