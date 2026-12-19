// What plugins add to the new admin navigation with `api.addAdminFeature` and
// `api.addAdminFeatureTab`. The navigation lives in the admin bundle and reads
// these once it loads, so the initial load only carries this list.
let registrations = { features: [], tabs: [] };

export function registerAdminFeature(options) {
  registrations.features.push(options);
}

export function registerAdminFeatureTab(options) {
  registrations.tabs.push(options);
}

export function adminFeatureRegistrations() {
  return registrations;
}

export function resetAdminFeatureRegistrations() {
  registrations = { features: [], tabs: [] };
}
