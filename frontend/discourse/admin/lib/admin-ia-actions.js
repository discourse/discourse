import { adminIaSections } from "discourse/admin/lib/admin-ia-registry";
import { toggleSettingFor } from "discourse/admin/lib/admin-ia-toggles";

const VERB = /^(turn on|turn off|enable|disable)\s+/;

let toggleables;
function toggleableFeatures() {
  toggleables ??= adminIaSections()
    .flatMap((section) =>
      section.items.flatMap((item) => [
        { name: item.name, setting: toggleSettingFor(item.id) },
        ...(item.tabs ?? []).map((tab) => ({
          name: `${item.name} › ${tab.name}`,
          setting: toggleSettingFor(item.id, tab.id),
        })),
      ])
    )
    .filter((feature) => feature.setting);
  return toggleables;
}

// Spike: actions for the Home command box. "chat" offers to turn Chat on or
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
