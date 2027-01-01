/** Whether the element is a temporary stand-in for a scroll view's focused input. */
export function isCloneElement(element: Element | null | undefined): boolean {
  return element?.getAttribute("data-d-scroll-clone") === "true";
}
