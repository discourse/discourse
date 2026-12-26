// Spike: purpose-built forms and embedded pages for a tab, by `item/tab`.
// Simple forms are data: `groups:` on the tab in config/admin_features.yml
// or a plugin's (see declaredForm).
// `embedsPage`: today's page is rendered in the tab, replacing its "open
// today's page" button. `replacesPage`: the tab stands in for today's page
// without rendering it (no button; today's URL opens the tab).
// `ownsSettings`: the form shows the tab's settings, so the common settings
// list is hidden; the rest are on the feature's Advanced tab and in All
// settings. `pageRoutes`: more of today's routes the tab embeds, mapped to the
// tab's query params.
// `isForm`: the embedded page is a purpose-built form, as wide as a simple
// form (today's config pages keep forms at the content width).
import AdminConfigAreaCard from "discourse/admin/components/admin-config-area-card";
import AdminConfigAreasAboutContactInformation from "discourse/admin/components/admin-config-area-cards/about/contact-information";
import AdminConfigAreasAboutExtraGroups from "discourse/admin/components/admin-config-area-cards/about/extra-groups";
import AdminConfigAreasAboutTranslatableGeneralSettings from "discourse/admin/components/admin-config-area-cards/about/translatable-general-settings";
import AdminConfigAreasAboutYourOrganization from "discourse/admin/components/admin-config-area-cards/about/your-organization";
import Components from "discourse/admin/components/admin-config-areas/components";
import AdminDesignWizardLaunch from "discourse/admin/components/admin-design-wizard-launch";
import AdminEmailAdvancedTest from "discourse/admin/components/admin-email-advanced-test";
import AdminEmailServerSettings from "discourse/admin/components/admin-email-server-settings";
import AdminFeatureApiKeys from "discourse/admin/components/admin-feature-api-keys";
import AdminFeatureBackups from "discourse/admin/components/admin-feature-backups";
import AdminFeatureBadges from "discourse/admin/components/admin-feature-badges";
import AdminFeatureCategories from "discourse/admin/components/admin-feature-categories";
import AdminFeatureColorPalettes from "discourse/admin/components/admin-feature-color-palettes";
import AdminFeatureDashboard from "discourse/admin/components/admin-feature-dashboard";
import AdminFeatureDebug from "discourse/admin/components/admin-feature-debug";
import AdminFeatureDiscourseId from "discourse/admin/components/admin-feature-discourse-id";
import AdminFeatureEmailAppearance from "discourse/admin/components/admin-feature-email-appearance";
import AdminFeatureEmailPreview from "discourse/admin/components/admin-feature-email-preview";
import AdminFeatureEmailTemplates from "discourse/admin/components/admin-feature-email-templates";
import AdminFeatureEmbedding from "discourse/admin/components/admin-feature-embedding";
import AdminFeatureEmoji from "discourse/admin/components/admin-feature-emoji";
import AdminFeatureFlags from "discourse/admin/components/admin-feature-flags";
import AdminFeatureFormTemplates from "discourse/admin/components/admin-feature-form-templates";
import AdminFeatureGroups from "discourse/admin/components/admin-feature-groups";
import AdminFeatureMcp from "discourse/admin/components/admin-feature-mcp";
import AdminFeatureOverview from "discourse/admin/components/admin-feature-overview";
import AdminFeaturePermalinks from "discourse/admin/components/admin-feature-permalinks";
import AdminFeaturePlugins from "discourse/admin/components/admin-feature-plugins";
import AdminFeatureProblemChecks from "discourse/admin/components/admin-feature-problem-checks";
import AdminFeatureProblems from "discourse/admin/components/admin-feature-problems";
import AdminFeatureReviewQueue from "discourse/admin/components/admin-feature-review-queue";
import AdminFeatureReviewSettings from "discourse/admin/components/admin-feature-review-settings";
import AdminFeatureRobotsTxt from "discourse/admin/components/admin-feature-robots-txt";
import AdminFeatureSearchLogs from "discourse/admin/components/admin-feature-search-logs";
import AdminFeatureSiteTexts from "discourse/admin/components/admin-feature-site-texts";
import AdminFeatureStaffActionLogs from "discourse/admin/components/admin-feature-staff-action-logs";
import AdminFeatureTagGroups from "discourse/admin/components/admin-feature-tag-groups";
import AdminFeatureThemes from "discourse/admin/components/admin-feature-themes";
import AdminFeatureUpcomingChange from "discourse/admin/components/admin-feature-upcoming-change";
import AdminFeatureUpcomingChanges from "discourse/admin/components/admin-feature-upcoming-changes";
import AdminFeatureUserFields from "discourse/admin/components/admin-feature-user-fields";
import AdminFeatureUsers from "discourse/admin/components/admin-feature-users";
import AdminFeatureWatchedWords from "discourse/admin/components/admin-feature-watched-words";
import AdminFeatureWebhooks from "discourse/admin/components/admin-feature-webhooks";
import AdminFeatureWhatsNew from "discourse/admin/components/admin-feature-whats-new";
import AdminFontsForm from "discourse/admin/components/admin-fonts-form";
import AdminHeatPresets from "discourse/admin/components/admin-heat-presets";
import AdminLogoForm from "discourse/admin/components/admin-logo-form";
import AdminReports from "discourse/admin/components/admin-reports";
import AdminScreenedEmails from "discourse/admin/components/admin-screened-emails";
import AdminScreenedIpAddresses from "discourse/admin/components/admin-screened-ip-addresses";
import AdminScreenedUrls from "discourse/admin/components/admin-screened-urls";
import AdminWelcomeBannerForm from "discourse/admin/components/admin-welcome-banner-form";
import EmailLogsBounced from "discourse/admin/components/email-logs/bounced";
import EmailLogsReceived from "discourse/admin/components/email-logs/received";
import EmailLogsRejected from "discourse/admin/components/email-logs/rejected";
import EmailLogsSent from "discourse/admin/components/email-logs/sent";
import EmailLogsSkipped from "discourse/admin/components/email-logs/skipped";
import ThemeSiteSettings from "discourse/admin/components/theme-site-settings";
import { adminFeatureTabComponent } from "discourse/lib/admin-feature-tab-components";
import getURL from "discourse/lib/get-url";
import DButton from "discourse/ui-kit/d-button";

const EMAIL_LOG_FILTERS = [
  "address",
  "email_type",
  "error",
  "filter",
  "from",
  "reply_key",
  "subject",
  "to",
  "type",
  "user",
];

const watchedWords = (actionKey) => <template>
  <AdminFeatureWatchedWords
    @actionKey={{actionKey}}
    @onChangeQueryParams={{@onChangeQueryParams}}
    @queryParams={{@queryParams}}
  />
</template>;

const embedding = (page) => <template>
  <AdminFeatureEmbedding @page={{page}} />
</template>;

const backups = (tab) => <template>
  <AdminFeatureBackups @tab={{tab}} />
</template>;

const mcp = (tab) => <template><AdminFeatureMcp @tab={{tab}} /></template>;

// A tab turned on by an upcoming change (its setting hidden from settings
// lists) has a card with it, the tab's settings following it.
const upcomingChange = (setting, heading) => ({
  component: <template>
    <AdminFeatureUpcomingChange @heading={{heading}} @setting={{setting}} />
  </template>,
  embedsPage: true,
  isForm: true,
  simpleForm: true,
});

const logo = (section) => ({
  component: <template><AdminLogoForm @section={{section}} /></template>,
  embedsPage: true,
  isForm: true,
  ownsSettings: true,
});

// Overview tabs (`overview` in the registry): the
// feature's summary.
const overview = (feature) => <template>
  <AdminFeatureOverview @feature={{feature}} />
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

// A simple form: the tab's settings in titled cards with one Save. A group
// (`groups:` on the tab in admin_features.yml) can describe its card, and
// render its settings with its own component, named by `component:`.
const GROUP_COMPONENTS = {
  "about-general": AdminConfigAreasAboutTranslatableGeneralSettings,
  "about-extra-groups": AdminConfigAreasAboutExtraGroups,
  "about-your-organization": AdminConfigAreasAboutYourOrganization,
  "about-contact-information": AdminConfigAreasAboutContactInformation,
};

// The card that leads a feature's first tab with what its switch can't be
// turned on without. Its tab says so if there's nothing else on it.
export const setupGroup = (item, { titled = true, component } = {}) => ({
  id: "setup",
  heading: titled
    ? "admin.new_navigation.settings_form.groups.setup"
    : undefined,
  settings: item.setupSettings ?? [],
  setupOf: item,
  component,
});

const group = ({ id, settings, component, description, required }) => ({
  id,
  heading: `admin.new_navigation.settings_form.groups.${id}`,
  settings,
  component: GROUP_COMPONENTS[component],
  description,
  required,
});

// The card a tab shows to open its page elsewhere (or over this one), as
// wide as a simple form.
const LinkCard = <template>
  <AdminConfigAreaCard
    class="admin-feature-link-card"
    @description={{@description}}
    @heading={{@heading}}
  >
    <:content>{{yield}}</:content>
  </AdminConfigAreaCard>
</template>;

// `clears`: the query params a link to the tab opens without, as on today's
// page; the others come back as they were left. `shares`: those that follow to
// the feature's other tabs that share them.
const ADMIN_IA_FORMS = {
  "debug/debug": {
    component: AdminFeatureDebug,
    embedsPage: true,
    isForm: true,
    simpleForm: true,
  },
  "api-keys/api-keys": {
    component: AdminFeatureApiKeys,
    embedsPage: true,
    clears: [
      "created_by_id",
      "created_from",
      "created_through",
      "uses_default",
    ],
  },
  "backups/backups": { component: backups("backups"), embedsPage: true },
  "backups/logs": { component: backups("logs"), embedsPage: true },
  "badges/badges": {
    component: AdminFeatureBadges,
    embedsPage: true,
    clears: ["filter"],
  },
  "logo/logo": logo("logo"),
  "logo/mobile": logo("mobile"),
  "logo/email-and-social": logo("email-and-social"),
  "fonts/fonts": {
    component: AdminFontsForm,
    embedsPage: true,
    isForm: true,
    ownsSettings: true,
  },
  "color-palettes/color-palettes": {
    component: AdminFeatureColorPalettes,
    embedsPage: true,
    clears: ["filter", "type"],
  },
  "composer/form-templates": {
    component: AdminFeatureFormTemplates,
    embedsPage: true,
  },
  "categories/categories": {
    component: AdminFeatureCategories,
    embedsPage: true,
  },
  "tags/tags": { component: AdminFeatureTagGroups, embedsPage: true },
  // Opens over the page rather than at a URL, in the card a `link_card:`
  // tab shows.
  "setup-wizard/design-wizard": {
    component: <template>
      <LinkCard
        @description="design_wizard.launch_description"
        @heading="admin.new_navigation.registry.tabs.setup_wizard.design_wizard.name"
      ><AdminDesignWizardLaunch /></LinkCard>
    </template>,
    embedsPage: true,
    isForm: true,
  },
  "dashboard/highlights": {
    component: AdminFeatureDashboard,
    embedsPage: true,
  },
  // The heat thresholds' presets, above the list that holds them.
  "posting/advanced": { component: AdminHeatPresets },
  "email-logs/sent": {
    component: EmailLogsSent,
    embedsPage: true,
    clears: EMAIL_LOG_FILTERS,
  },
  "email-logs/skipped": {
    component: EmailLogsSkipped,
    embedsPage: true,
    clears: EMAIL_LOG_FILTERS,
  },
  "email-logs/bounced": {
    component: EmailLogsBounced,
    embedsPage: true,
    clears: EMAIL_LOG_FILTERS,
  },
  "email-logs/received": {
    component: EmailLogsReceived,
    embedsPage: true,
    clears: EMAIL_LOG_FILTERS,
  },
  "email-logs/rejected": {
    component: EmailLogsRejected,
    embedsPage: true,
    clears: EMAIL_LOG_FILTERS,
  },
  "email-settings/advanced-test": {
    component: AdminEmailAdvancedTest,
    embedsPage: true,
  },
  "email-settings/appearance": {
    component: AdminFeatureEmailAppearance,
    embedsPage: true,
    pageRoutes: {
      "adminCustomizeEmailStyle.edit": ({ field_name }) =>
        field_name === "html" ? {} : { field: field_name },
    },
  },
  "email-settings/preview": {
    component: AdminFeatureEmailPreview,
    embedsPage: true,
  },
  "email-settings/templates": {
    component: AdminFeatureEmailTemplates,
    embedsPage: true,
    clears: ["filter", "overridden"],
  },
  "email-settings/server": {
    component: AdminEmailServerSettings,
    embedsPage: true,
  },
  "embed-on-your-site/hosts": {
    component: embedding("hosts"),
    embedsPage: true,
  },
  "embed-on-your-site/posts-and-topics": {
    component: embedding("posts-and-topics"),
    embedsPage: true,
    isForm: true,
  },
  "embed-on-your-site/crawlers": {
    component: embedding("crawlers"),
    embedsPage: true,
    isForm: true,
  },
  "emoji-and-reactions/emoji": {
    component: AdminFeatureEmoji,
    embedsPage: true,
  },
  "localization/site-texts": {
    component: AdminFeatureSiteTexts,
    embedsPage: true,
  },
  "discourse-id/settings": {
    component: AdminFeatureDiscourseId,
    embedsPage: true,
    isForm: true,
    ownsSettings: true,
  },
  "logs-and-screening/screened-emails": {
    component: AdminScreenedEmails,
    embedsPage: true,
  },
  "logs-and-screening/screened-ips": {
    component: AdminScreenedIpAddresses,
    embedsPage: true,
  },
  "logs-and-screening/staff-actions": {
    component: AdminFeatureStaffActionLogs,
    embedsPage: true,
  },
  "logs-and-screening/screened-urls": {
    component: AdminScreenedUrls,
    embedsPage: true,
  },
  "logs-and-screening/search-logs": {
    component: AdminFeatureSearchLogs,
    embedsPage: true,
  },
  ...Object.fromEntries(
    [
      "capabilities",
      "access",
      "oauth-clients",
      "authorizations",
      "activity",
    ].map((tab) => [
      `mcp-server/${tab}`,
      { component: mcp(tab), embedsPage: true },
    ])
  ),
  "flags-and-moderation/flags": {
    component: AdminFeatureFlags,
    embedsPage: true,
  },
  "components/components": {
    component: Components,
    embedsPage: true,
    clears: ["filter", "status"],
  },
  "themes/themes": {
    component: AdminFeatureThemes,
    embedsPage: true,
  },
  "themes/theme-site-settings": {
    component: ThemeSiteSettings,
    embedsPage: true,
  },
  "welcome-banner/welcome-banner": {
    component: AdminWelcomeBannerForm,
    embedsPage: true,
    isForm: true,
  },
  "groups/all-groups": { component: AdminFeatureGroups, embedsPage: true },
  "webhooks/settings": { component: AdminFeatureWebhooks, embedsPage: true },
  "users/all-users": {
    component: AdminFeatureUsers,
    embedsPage: true,
    clears: [
      "account_type",
      "activation",
      "asc",
      "filter",
      "list",
      "order",
      "username",
    ],
  },
  "user-fields/user-fields": {
    component: AdminFeatureUserFields,
    embedsPage: true,
  },
  "updates/upcoming-changes": {
    component: AdminFeatureUpcomingChanges,
    embedsPage: true,
    clears: ["enabled", "impactRole", "sort", "status", "type"],
  },
  "updates/what-s-new": { component: AdminFeatureWhatsNew, embedsPage: true },
  "plugins/settings": {
    component: AdminFeaturePlugins,
    embedsPage: true,
    clears: ["filter"],
  },
  "reports/reports": {
    component: AdminReports,
    embedsPage: true,
    clears: ["filter", "group"],
  },
  "problem-checks/problems": {
    component: AdminFeatureProblems,
    embedsPage: true,
  },
  "problem-checks/checks": {
    component: AdminFeatureProblemChecks,
    embedsPage: true,
  },
  "review/queue": { component: AdminFeatureReviewQueue, embedsPage: true },
  "review/settings": {
    component: AdminFeatureReviewSettings,
    embedsPage: true,
    isForm: true,
  },
  "tracking-and-seo/permalinks": {
    component: AdminFeaturePermalinks,
    embedsPage: true,
  },
  "tracking-and-seo/robots-txt": {
    component: AdminFeatureRobotsTxt,
    embedsPage: true,
  },
  ...Object.fromEntries(
    WATCHED_WORD_ACTIONS.map((actionKey) => [
      `watched-words/${actionKey.replace("_", "-")}`,
      {
        component: watchedWords(actionKey),
        embedsPage: true,
        shares: ["filter"],
      },
    ])
  ),
};

const declaredForms = new Map();

// A tab's form as its feature declares it in admin_features.yml (`groups`: a
// simple form; `upcoming_change`: the setting on its card; `link_card`:
// a card that opens its page elsewhere; `replaces_page` with the
// `page_routes` it stands in for) and the component a plugin registered for
// it (`api.registerAdminFeatureTabComponent`).
function declaredForm(key, tab) {
  const registered = adminFeatureTabComponent(key);
  const { groups, upcomingChange: setting, pageRoutes, linkCard: card } = tab;
  if (!registered && !groups && !setting && !card && !tab.replacesPage) {
    return;
  }
  const cached = declaredForms.get(key);
  if (
    cached &&
    cached.registered === registered &&
    cached.groups === groups &&
    cached.setting === setting &&
    cached.pageRoutes === pageRoutes &&
    cached.card === card
  ) {
    return cached.form;
  }
  const name = `admin.new_navigation.registry.tabs.${key.replaceAll("-", "_").replace("/", ".")}.name`;
  const form = {
    ...(groups && { simpleForm: true, groups: groups.map(group) }),
    // "Settings" or "Advanced" doesn't say what the tab's card turns on, so
    // the card goes by the change's own name.
    ...(setting &&
      upcomingChange(
        setting,
        tab.id === "settings" || tab.advanced ? undefined : name
      )),
    ...(card && linkCard(name, card)),
    ...(tab.replacesPage && {
      replacesPage: true,
      pageRoutes: Object.fromEntries(
        (pageRoutes ?? []).map((route) => [route, () => ({})])
      ),
    }),
    ...registered,
  };
  declaredForms.set(key, {
    registered,
    groups,
    setting,
    pageRoutes,
    card,
    form,
  });
  return form;
}

// A tab whose page is elsewhere: a card with a button that opens it, as wide
// as a simple form, the tab's settings following it.
const linkCard = (heading, { href, description, label }) => ({
  component: <template>
    <LinkCard @description={{description}} @heading={{heading}}>
      <DButton class="btn-default" @href={{getURL href}} @label={{label}} />
    </LinkCard>
  </template>,
  embedsPage: true,
  isForm: true,
  simpleForm: true,
});

// The query params a link to the tab opens it without, for the link's query.
export function clearedParams(item, tab) {
  const names = adminIaForm(item, tab)?.clears ?? [];
  return Object.fromEntries(names.map((name) => [name, null]));
}

// The query params a link gives another of the feature's tabs: the ones it
// opens without, and those both tabs share, as they are now.
export function tabLinkParams(item, tab, currentTabId, queryParams) {
  const query = clearedParams(item, tab);
  const current = item.tabs.find(({ id }) => id === currentTabId);
  if (current && current !== tab) {
    const shared = adminIaForm(item, current)?.shares ?? [];
    for (const name of adminIaForm(item, tab)?.shares ?? []) {
      if (shared.includes(name)) {
        query[name] = queryParams?.[name] ?? null;
      }
    }
  }
  return query;
}

// The tab renders or replaces today's page, so it has no Manage button and
// today's URL opens it.
export function replacesPage(form) {
  return Boolean(form?.embedsPage || form?.replacesPage);
}

// A tab shows its settings as a simple form unless its form is a
// purpose-built one (its page keeps them as a list); the Advanced tab is the
// dense list.
export function showsSimpleForm(item, tab) {
  if (tab.advanced) {
    return false;
  }
  // A purpose-built form keeps the dense list under it: one that leads the
  // list, or a page that saves on its own (a second Save would compete).
  const form = adminIaForm(item, tab);
  return !form || Boolean(form.simpleForm || (form.embedsPage && !form.isForm));
}

export function adminIaForm(item, tab) {
  if (tab.overview) {
    return { component: overview(item.id), embedsPage: true };
  }
  const key = `${item?.id}/${tab.id}`;
  return ADMIN_IA_FORMS[key] ?? declaredForm(key, tab);
}
