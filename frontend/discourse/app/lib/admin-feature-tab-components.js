// Spike: the components plugins register for their admin features' tabs
// (`api.registerAdminFeatureTabComponent`), by `item/tab`, with the form
// flags admin-ia-forms.gjs reads (`embedsPage`, `ownsSettings`, `isForm`, `simpleForm`).
let tabComponents = new Map();

export function registerAdminFeatureTabComponent(key, component, flags = {}) {
  tabComponents.set(key, { component, ...flags });
}

export function adminFeatureTabComponent(key) {
  return tabComponents.get(key);
}

export function resetAdminFeatureTabComponents() {
  tabComponents = new Map();
}
