// Spike: purpose-built forms and embedded pages for a tab, by `item/tab`.
// `embedsPage`: today's page is rendered in the tab, replacing its "open
// today's page" button. `ownsSettings`: the form shows the tab's settings, so
// the common settings list is hidden. Every setting stays reachable from the
// tab's link to All settings.
import AdminAboutYourSiteForm from "discourse/admin/components/admin-about-your-site-form";
import AdminAreaSettings from "discourse/admin/components/admin-area-settings";
import Components from "discourse/admin/components/admin-config-areas/components";
import EmojisList from "discourse/admin/components/admin-config-areas/emojis-list";
import FlagsSwitch from "discourse/admin/components/admin-config-areas/flags-switch";
import AdminFeatureBadges from "discourse/admin/components/admin-feature-badges";
import AdminFeatureGroups from "discourse/admin/components/admin-feature-groups";
import AdminFeatureThemes from "discourse/admin/components/admin-feature-themes";
import AdminFeatureUsers from "discourse/admin/components/admin-feature-users";
import AdminFeatureWatchedWords from "discourse/admin/components/admin-feature-watched-words";
import AdminHeatPresets from "discourse/admin/components/admin-heat-presets";

const areaForm = (area) => <template>
  <AdminAreaSettings @area={{area}} @showBreadcrumb={{false}} />
</template>;

const watchedWords = (actionKey) => <template>
  <AdminFeatureWatchedWords @actionKey={{actionKey}} />
</template>;

const WATCHED_WORD_ACTIONS = [
  "block",
  "censor",
  "require_approval",
  "flag",
  "replace",
  "link",
  "tag",
  "silence",
];

const ADMIN_IA_FORMS = {
  "about-your-site/general": {
    component: AdminAboutYourSiteForm,
    embedsPage: true,
    ownsSettings: true,
  },
  "about-your-site/legal": {
    component: areaForm("legal"),
    embedsPage: true,
    ownsSettings: true,
  },
  "about-your-site/site-admin": {
    component: areaForm("site_admin"),
    embedsPage: true,
    ownsSettings: true,
  },
  "badges/badges": { component: AdminFeatureBadges, embedsPage: true },
  "discussion/posting": { component: AdminHeatPresets },
  "emoji-and-reactions/emoji": { component: EmojisList, embedsPage: true },
  "moderation/flags": { component: FlagsSwitch, embedsPage: true },
  "themes-and-components/components": {
    component: Components,
    embedsPage: true,
  },
  "themes-and-components/themes": {
    component: AdminFeatureThemes,
    embedsPage: true,
  },
  "groups/all-groups": { component: AdminFeatureGroups, embedsPage: true },
  "users/all-users": { component: AdminFeatureUsers, embedsPage: true },
  ...Object.fromEntries(
    WATCHED_WORD_ACTIONS.map((actionKey) => [
      `watched-words/${actionKey.replace("_", "-")}`,
      { component: watchedWords(actionKey), embedsPage: true },
    ])
  ),
};

export function adminIaForm(item, tab) {
  return ADMIN_IA_FORMS[`${item?.id}/${tab.id}`];
}
