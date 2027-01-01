const NON_TEXT_INPUT_TYPES = new Set([
  "checkbox",
  "radio",
  "range",
  "color",
  "file",
  "image",
  "button",
  "submit",
  "reset",
]);

/** Whether focusing this element can bring up the on-screen keyboard. */
export default function isTextInput(
  element: EventTarget | null
): element is HTMLElement {
  if (!element) {
    return false;
  }

  if (
    element instanceof HTMLInputElement &&
    !NON_TEXT_INPUT_TYPES.has(element.type)
  ) {
    return true;
  }

  if (element instanceof HTMLTextAreaElement) {
    return true;
  }

  if (element instanceof HTMLElement && element.isContentEditable) {
    return true;
  }

  return false;
}
