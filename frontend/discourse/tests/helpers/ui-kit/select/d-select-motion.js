import { find, findAll, getRootElement, waitUntil } from "@ember/test-helpers";

/**
 * Turns the select's motion on, slowed so far that an exit never ends on its own during a test.
 * The tests' stylesheet turns it off on the root; pair this with `normalMotion` in a `finally`.
 */
export function slowMotion() {
  getRootElement().style.setProperty("--d-select-motion", "1000");
}

/** Gives the root back the tests' motion, which is off. */
export function normalMotion() {
  getRootElement().style.removeProperty("--d-select-motion");
}

/** Ends every running exit at once, then waits for the select to drop what was exiting. */
export async function finishExits() {
  findAll(".--exiting").forEach((element) =>
    element.getAnimations().forEach((animation) => animation.finish())
  );
  await waitUntil(() => !find(".--exiting"), { timeout: 1000 });
}
