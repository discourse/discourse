import { waitForPromise } from "@ember/test-waiters";

/**
 * Loads a modal's code, then shows it.
 *
 * @param {Object} modal - the modal service
 * @param {() => Promise<{ default: Component }>} loader - calls `import()` with a literal path
 * @param {Object} [opts] - options for `modal.show`
 * @returns {Promise} resolves when the modal closes, like `modal.show`
 */
export default async function showLazyModal(modal, loader, opts) {
  const { default: component } = await waitForPromise(loader());
  return modal.show(component, opts);
}
