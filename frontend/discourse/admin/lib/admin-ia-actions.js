import { adminIaSections } from "discourse/admin/lib/admin-ia-registry";
import { toggleSettingFor } from "discourse/admin/lib/admin-ia-toggles";
import getURL from "discourse/lib/get-url";
import { i18n } from "discourse-i18n";

const VERB = /^(turn on|turn off|enable|disable)\s+/;

// Not cached: plugins can add features after the first call.
function toggleableFeatures() {
  return adminIaSections()
    .flatMap((section) =>
      section.items
        .filter((item) => !item.shortcut)
        .flatMap((item) => [
          { name: item.name, setting: toggleSettingFor(item.id) },
          ...(item.tabs ?? []).map((tab) => ({
            name: `${item.name} › ${tab.name}`,
            setting: toggleSettingFor(item.id, tab.id),
          })),
        ])
    )
    .filter((feature) => feature.setting);
}

// Spike: admin actions for the command center. "chat" offers to turn Chat on or
// off (whichever it isn't); "turn off chat" only offers that. `isOn(setting)`
// is undefined for settings the site doesn't have.
export function homeActions(filter, isOn, limit = 3) {
  const query = filter.trim().toLowerCase();
  if (!query) {
    return [];
  }

  const verb = query.match(VERB)?.[1];
  const want = verb ? ["turn on", "enable"].includes(verb) : undefined;
  const term = query.replace(VERB, "");

  const toggles = toggleableFeatures()
    .filter(
      (feature) =>
        isOn(feature.setting) !== undefined &&
        feature.name.toLowerCase().includes(term)
    )
    .map((feature) => ({ ...feature, on: !isOn(feature.setting) }))
    .filter((action) => want === undefined || action.on === want)
    .slice(0, limit);

  return [
    ...toggles.map(({ name, setting, on }) => ({
      type: "toggle",
      name,
      setting,
      on,
    })),
    { type: "search", term: filter.trim() },
  ];
}

// Command center items for `homeActions`, given the admin-feature-toggles
// service: toggles switch in place, the search opens All settings.
export function actionItems(filter, toggles) {
  const isOn = (setting) =>
    toggles.has(setting) ? toggles.isOn(setting) : undefined;

  return homeActions(filter, isOn).map((action) =>
    action.type === "toggle"
      ? {
          id: `admin-feature-toggle:${action.setting}`,
          label: i18n(
            `admin.new_navigation.actions.${action.on ? "turn_on" : "turn_off"}`,
            { name: action.name }
          ),
          icon: action.on ? "toggle-on" : "toggle-off",
          group: "admin",
          modes: ["default", "admin", "commands"],
          perform: () => toggles.toggle(action.setting),
        }
      : {
          id: `admin-all-settings:${action.term}`,
          label: i18n("admin.new_navigation.actions.search_all_settings", {
            term: action.term,
          }),
          icon: "gear",
          group: "search",
          modes: ["default", "admin"],
          url: getURL(
            `/admin/all-settings?filter=${encodeURIComponent(action.term)}`
          ),
        }
  );
}
