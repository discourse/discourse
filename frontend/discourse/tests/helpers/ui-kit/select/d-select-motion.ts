import { find, findAll, getRootElement, waitUntil } from "@ember/test-helpers";

/**
 * Turns the select's motion on, slowed so far that an exit never ends on its own during a test.
 * The tests' stylesheet turns it off on the root; pair this with `normalMotion` in a `finally`.
 */
export function slowMotion(): void {
  (getRootElement() as HTMLElement).style.setProperty(
    "--d-select-motion",
    "1000"
  );
}

/** Gives the root back the tests' motion, which is off. */
export function normalMotion(): void {
  (getRootElement() as HTMLElement).style.removeProperty("--d-select-motion");
}

/** Ends every running exit at once, then waits for the select to drop what was exiting. */
export async function finishExits(): Promise<void> {
  findAll(".--exiting").forEach((element) =>
    element.getAnimations().forEach((animation) => animation.finish())
  );
  await waitUntil(() => !find(".--exiting"), { timeout: 1000 });
}

/**
 * Lifts the test page's rule that turns every transition off, so the stylesheet's own
 * transitions run. Returns a function that puts the rule back; call it in a `finally`.
 */
export function allowTransitions(): () => number {
  for (const sheet of Array.from(document.styleSheets)) {
    let rules: CSSRuleList;
    try {
      rules = sheet.cssRules;
    } catch {
      continue;
    }
    for (let index = 0; index < rules.length; index++) {
      // Rules other than style rules have no selector, so the first check skips them.
      const rule = rules[index] as CSSStyleRule;
      if (
        rule.selectorText === "#ember-testing *" &&
        rule.style.getPropertyValue("transition") === "none"
      ) {
        const text = rule.cssText;
        sheet.deleteRule(index);
        return () => sheet.insertRule(text, index);
      }
    }
  }
  throw new Error("The test page's transition override was not found");
}

/** Ends the element's running transitions at once. */
export function finishTransitions(element: Element): void {
  element
    .getAnimations()
    .filter((animation) => (animation as CSSTransition).transitionProperty)
    .forEach((animation) => animation.finish());
}
