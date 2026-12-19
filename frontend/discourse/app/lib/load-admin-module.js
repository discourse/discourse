import { waitForPromise } from "@ember/test-waiters";

/**
 * Loads a module from the admin bundle. Staff load that bundle at boot, so
 * this costs them nothing, and unlike `import()` of the module itself it
 * doesn't split the initial load into more chunks.
 *
 * @param {string} path - The module's path in the admin bundle, e.g.
 * `lib/admin-ia-page`.
 * @returns {Promise<Object>} The module's exports.
 */
export default async function loadAdminModule(path) {
  const promise = import(
    /* dynamicChunkName: "admin" */ "discourse/admin/compat-modules"
  );
  waitForPromise(promise);
  const modules = (await promise).default;
  return modules[`./${path}`];
}
