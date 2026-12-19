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
  const modules = (
    await import(
      /* dynamicChunkName: "admin" */ "discourse/admin/compat-modules"
    )
  ).default;
  return modules[`./${path}`];
}
