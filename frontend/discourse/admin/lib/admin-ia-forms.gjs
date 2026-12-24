import AdminConfigAreaCard from "discourse/admin/components/admin-config-area-card";
import AdminConfigAreasAboutContactInformation from "discourse/admin/components/admin-config-area-cards/about/contact-information";
import AdminConfigAreasAboutExtraGroups from "discourse/admin/components/admin-config-area-cards/about/extra-groups";
import AdminConfigAreasAboutTranslatableGeneralSettings from "discourse/admin/components/admin-config-area-cards/about/translatable-general-settings";
import AdminConfigAreasAboutYourOrganization from "discourse/admin/components/admin-config-area-cards/about/your-organization";
import Components from "discourse/admin/components/admin-config-areas/components";
import AdminDesignWizardLaunch from "discourse/admin/components/admin-design-wizard-launch";
import AdminFeatureApiKeys from "discourse/admin/components/admin-feature-api-keys";
import AdminFeatureBackupsFiles from "discourse/admin/components/admin-feature-backups-files";
import AdminFeatureBackupsLogs from "discourse/admin/components/admin-feature-backups-logs";
import AdminFeatureBadges from "discourse/admin/components/admin-feature-badges";
import AdminFeatureCategories from "discourse/admin/components/admin-feature-categories";
import AdminFeatureColorPalettes from "discourse/admin/components/admin-feature-color-palettes";
import AdminFeatureDashboard from "discourse/admin/components/admin-feature-dashboard";
import AdminFeatureDebug from "discourse/admin/components/admin-feature-debug";
import AdminFeatureDiscourseId from "discourse/admin/components/admin-feature-discourse-id";
import AdminFeatureEmailAdvancedTest from "discourse/admin/components/admin-feature-email-advanced-test";
import AdminFeatureEmailAppearance from "discourse/admin/components/admin-feature-email-appearance";
import AdminFeatureEmailPreview from "discourse/admin/components/admin-feature-email-preview";
import AdminFeatureEmailServerSettings from "discourse/admin/components/admin-feature-email-server-settings";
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
import AdminFeatureReports from "discourse/admin/components/admin-feature-reports";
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

const Overview = <template>
  <AdminFeatureOverview @feature={{@item.id}} />
</template>;

// The email logs' search, and the fields today's links filter by.
const EMAIL_LOG_PARAMS = [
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

// By `item/tab`. `queryParams`: the tab's query params the page reads, which
// old URLs may add. The server lists the tabs that embed a page, and their
// query params, in AdminRedirects::PAGE_TABS; a spec checks they match.
// `clears`: the query params a link to the tab opens without, as today's page
// does; the others come back as they were left. `shares`: those that follow to
// the feature's other tabs that share them.
// `ownsSettings`: the page edits the tab's common settings itself, so the tab
// leaves out its settings list; every setting stays reachable from the tab's
// link to All settings. `isForm`: the page is a purpose-built form that saves
// on its own, so the tab keeps today's settings list under it (a simple form's
// Save bar would compete); under a page that lists things the tab's settings
// are a simple form.
// The card a tab shows to open its page elsewhere (or over this one), as
// wide as a simple form.
const LinkCard = <template>
  <AdminConfigAreaCard
    class="admin-feature-link-card"
    @description={{@description}}
    @translatedHeading={{@heading}}
  >
    <:content>{{yield}}</:content>
  </AdminConfigAreaCard>
</template>;

// The design wizard opens over the page rather than at a URL, in the card a
// `link_card:` tab shows.
const DesignWizardCard = <template>
  <LinkCard @heading={{@tab.name}}><AdminDesignWizardLaunch /></LinkCard>
</template>;

const ADMIN_IA_FORMS = {
  "debug/debug": {
    component: AdminFeatureDebug,
    embedsPage: true,
    isForm: true,
    ownsSettings: true,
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
  "backups/backups": { component: AdminFeatureBackupsFiles, embedsPage: true },
  "backups/logs": { component: AdminFeatureBackupsLogs, embedsPage: true },
  "badges/badges": {
    component: AdminFeatureBadges,
    embedsPage: true,
    clears: ["filter"],
  },
  "branding/fonts": {
    component: AdminFontsForm,
    embedsPage: true,
    isForm: true,
    ownsSettings: true,
  },
  "branding/color-palettes": {
    component: AdminFeatureColorPalettes,
    embedsPage: true,
    clears: ["filter", "type"],
  },
  "dashboard/highlights": {
    component: AdminFeatureDashboard,
    embedsPage: true,
    queryParams: ["end_date", "range", "start_date"],
  },
  // Leads the list that holds the heat settings.
  "discussion/advanced": { component: AdminHeatPresets },
  "discussion/categories": {
    component: AdminFeatureCategories,
    embedsPage: true,
    queryParams: ["type"],
  },
  "discussion/tags": { component: AdminFeatureTagGroups, embedsPage: true },
  "discourse-id/settings": {
    component: AdminFeatureDiscourseId,
    embedsPage: true,
    isForm: true,
  },
  "email-logs/sent": {
    component: EmailLogsSent,
    embedsPage: true,
    clears: EMAIL_LOG_PARAMS,
  },
  "email-logs/skipped": {
    component: EmailLogsSkipped,
    embedsPage: true,
    clears: EMAIL_LOG_PARAMS,
  },
  "email-logs/bounced": {
    component: EmailLogsBounced,
    embedsPage: true,
    clears: EMAIL_LOG_PARAMS,
  },
  "email-logs/received": {
    component: EmailLogsReceived,
    embedsPage: true,
    clears: EMAIL_LOG_PARAMS,
  },
  "email-logs/rejected": {
    component: EmailLogsRejected,
    embedsPage: true,
    clears: EMAIL_LOG_PARAMS,
  },
  "email-settings/advanced-test": {
    component: AdminFeatureEmailAdvancedTest,
    embedsPage: true,
  },
  "email-settings/appearance": {
    component: AdminFeatureEmailAppearance,
    embedsPage: true,
    queryParams: ["field"],
  },
  "email-settings/preview": {
    component: AdminFeatureEmailPreview,
    embedsPage: true,
    queryParams: [
      "email_type",
      "last_seen_at",
      "locale",
      "theme_id",
      "username",
    ],
  },
  "email-settings/server": {
    component: AdminFeatureEmailServerSettings,
    embedsPage: true,
  },
  "email-settings/templates": {
    component: AdminFeatureEmailTemplates,
    embedsPage: true,
    clears: ["filter", "overridden"],
  },
  "embed-on-your-site/crawlers": {
    component: AdminFeatureEmbedding,
    embedsPage: true,
    isForm: true,
  },
  "embed-on-your-site/hosts": {
    component: AdminFeatureEmbedding,
    embedsPage: true,
  },
  "embed-on-your-site/posts-and-topics": {
    component: AdminFeatureEmbedding,
    embedsPage: true,
    isForm: true,
  },
  "emoji-and-reactions/emoji": {
    component: AdminFeatureEmoji,
    embedsPage: true,
  },
  "composer/form-templates": {
    component: AdminFeatureFormTemplates,
    embedsPage: true,
  },
  "tracking-and-seo/permalinks": {
    component: AdminFeaturePermalinks,
    embedsPage: true,
  },
  "interface-and-layout/welcome-banner": {
    component: AdminWelcomeBannerForm,
    embedsPage: true,
    isForm: true,
  },
  "localization/site-texts": {
    component: AdminFeatureSiteTexts,
    embedsPage: true,
    queryParams: [
      "locale",
      "onlySelectedLocale",
      "outdated",
      "overridden",
      "q",
      "theme_id",
      "untranslated",
    ],
  },
  "logs-and-screening/search-logs": {
    component: AdminFeatureSearchLogs,
    embedsPage: true,
    queryParams: ["endDate", "period", "searchType", "startDate"],
  },
  "logs-and-screening/staff-actions": {
    component: AdminFeatureStaffActionLogs,
    embedsPage: true,
    queryParams: ["endDate", "filters", "startDate"],
  },
  "logs-and-screening/screened-emails": {
    component: AdminScreenedEmails,
    embedsPage: true,
  },
  "logs-and-screening/screened-ips": {
    component: AdminScreenedIpAddresses,
    embedsPage: true,
  },
  "logs-and-screening/screened-urls": {
    component: AdminScreenedUrls,
    embedsPage: true,
  },
  "mcp-server/capabilities": { component: AdminFeatureMcp, embedsPage: true },
  "mcp-server/access": { component: AdminFeatureMcp, embedsPage: true },
  "mcp-server/oauth-clients": { component: AdminFeatureMcp, embedsPage: true },
  "mcp-server/authorizations": {
    component: AdminFeatureMcp,
    embedsPage: true,
  },
  "groups/all-groups": {
    component: AdminFeatureGroups,
    embedsPage: true,
    queryParams: ["asc", "filter", "order", "type", "username"],
  },
  "mcp-server/activity": { component: AdminFeatureMcp, embedsPage: true },
  "moderation/flags": { component: AdminFeatureFlags, embedsPage: true },
  "plugins/settings": {
    component: AdminFeaturePlugins,
    embedsPage: true,
    clears: ["filter"],
  },
  "problem-checks/checks": {
    component: AdminFeatureProblemChecks,
    embedsPage: true,
  },
  "problem-checks/problems": {
    component: AdminFeatureProblems,
    embedsPage: true,
  },
  "reports/reports": {
    component: AdminFeatureReports,
    embedsPage: true,
    clears: ["filter", "group"],
  },
  "review/queue": {
    component: AdminFeatureReviewQueue,
    embedsPage: true,
    queryParams: [
      "additional_filters",
      "category_id",
      "claimed_by",
      "flagged_by",
      "from_date",
      "priority",
      "reviewed_by",
      "score_type",
      "sort_order",
      "status",
      "to_date",
      "topic_id",
      "type",
      "username",
    ],
  },
  "review/settings": {
    component: AdminFeatureReviewSettings,
    embedsPage: true,
    isForm: true,
  },
  "themes-and-components/components": {
    component: Components,
    embedsPage: true,
    clears: ["filter", "status"],
    queryParams: ["filter", "status"],
  },
  "themes-and-components/themes": {
    component: AdminFeatureThemes,
    embedsPage: true,
    queryParams: ["repoName", "repoUrl"],
  },
  "themes-and-components/theme-site-settings": {
    component: ThemeSiteSettings,
    embedsPage: true,
  },
  "tracking-and-seo/robots-txt": {
    component: AdminFeatureRobotsTxt,
    embedsPage: true,
  },
  "updates/upcoming-changes": {
    component: AdminFeatureUpcomingChanges,
    embedsPage: true,
    clears: ["enabled", "impactRole", "sort", "status", "type"],
    queryParams: [
      "changeNamesFilter",
      "enabled",
      "impactRole",
      "sort",
      "status",
      "type",
    ],
  },
  "updates/what-s-new": {
    component: AdminFeatureWhatsNew,
    embedsPage: true,
    queryParams: ["scrollTo"],
  },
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
    queryParams: [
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
  "watched-words/block": {
    component: AdminFeatureWatchedWords,
    embedsPage: true,
    queryParams: ["filter"],
    shares: ["filter"],
  },
  "watched-words/censor": {
    component: AdminFeatureWatchedWords,
    embedsPage: true,
    queryParams: ["filter"],
    shares: ["filter"],
  },
  "watched-words/require-approval": {
    component: AdminFeatureWatchedWords,
    embedsPage: true,
    queryParams: ["filter"],
    shares: ["filter"],
  },
  "watched-words/flag": {
    component: AdminFeatureWatchedWords,
    embedsPage: true,
    queryParams: ["filter"],
    shares: ["filter"],
  },
  "watched-words/replace": {
    component: AdminFeatureWatchedWords,
    embedsPage: true,
    queryParams: ["filter"],
    shares: ["filter"],
  },
  "watched-words/link": {
    component: AdminFeatureWatchedWords,
    embedsPage: true,
    queryParams: ["filter"],
    shares: ["filter"],
  },
  "watched-words/tag": {
    component: AdminFeatureWatchedWords,
    embedsPage: true,
    queryParams: ["filter"],
    shares: ["filter"],
  },
  "watched-words/silence": {
    component: AdminFeatureWatchedWords,
    embedsPage: true,
    queryParams: ["filter"],
    shares: ["filter"],
  },
  "webhooks/settings": { component: AdminFeatureWebhooks, embedsPage: true },
  "setup-wizard/design-wizard": {
    component: DesignWizardCard,
    embedsPage: true,
    isForm: true,
  },
};

// Components a simple form's card (`groups:` on the tab in
// admin_features.yml) can name with `component:` to render its settings; a
// card without one shows each setting as a field.
const GROUP_COMPONENTS = {
  "about-contact-information": AdminConfigAreasAboutContactInformation,
  "about-extra-groups": AdminConfigAreasAboutExtraGroups,
  "about-general": AdminConfigAreasAboutTranslatableGeneralSettings,
  "about-your-organization": AdminConfigAreasAboutYourOrganization,
};

const group = ({ id, settings, component, description, required }) => ({
  id,
  heading: `admin.new_navigation.settings_form.groups.${id}`,
  settings,
  component: GROUP_COMPONENTS[component],
  description,
  required,
});

const declaredForms = new Map();

// A tab's form as its feature declares it in admin_features.yml (`groups`: a
// simple form's named cards, in order; `link_card`: a card that opens its
// page elsewhere; `upcoming_change`: the setting its card switches;
// `replaces_page`: the tab stands in for today's page its route opens, so it
// has no button to it, its settings are a simple form, and the redirect map
// sends that page's URL here) and
// the component a plugin registered for it
// (`api.registerAdminFeatureTabComponent`).
function declaredForm(key, tab) {
  const registered = adminFeatureTabComponent(key);
  const groups = tab?.groups;
  const card = tab?.linkCard;
  const setting = tab?.upcomingChange;
  const replacesPage = Boolean(tab?.replacesPage);
  if (!registered && !groups && !card && !setting && !replacesPage) {
    return;
  }
  const cached = declaredForms.get(key);
  if (
    cached &&
    cached.registered === registered &&
    cached.groups === groups &&
    cached.card === card &&
    cached.setting === setting &&
    cached.replacesPage === replacesPage
  ) {
    return cached.form;
  }
  const form = {
    ...(groups && { simpleForm: true, groups: groups.map(group) }),
    ...(card && linkCard(card)),
    ...(setting && upcomingChange(setting)),
    ...(replacesPage && { replacesPage: true, simpleForm: true }),
    ...registered,
  };
  declaredForms.set(key, {
    registered,
    groups,
    card,
    setting,
    replacesPage,
    form,
  });
  return form;
}

// A feature that is an upcoming change (its setting hidden from settings
// lists) is switched on its tab's card, the tab's settings following it. A tab
// named "Settings" doesn't say what its card switches, so there the card goes
// by the change's own name.
const upcomingChange = (setting) => ({
  component: <template>
    <AdminFeatureUpcomingChange
      @heading={{unless (eq @tab.id "settings") @tab.name}}
      @setting={{setting}}
    />
  </template>,
  embedsPage: true,
  isForm: true,
  simpleForm: true,
});

// A tab whose page is elsewhere: a card with a button that opens it, as wide
// as a simple form, the tab's settings following it.
const linkCard = ({ href, description, label }) => ({
  component: <template>
    <LinkCard @description={{description}} @heading={{@tab.name}}>
      <DButton class="btn-default" @href={{getURL href}} @label={{label}} />
    </LinkCard>
  </template>,
  embedsPage: true,
  isForm: true,
  simpleForm: true,
});

/**
 * Whether a tab shows its settings as a simple form (cards, one Save bar),
 * the default kind, also under an embedded page that lists things. A tab
 * with a purpose-built form (`isForm`) keeps today's settings list under it;
 * an Advanced tab is that list.
 *
 * @param {object} item - The feature, from the registry.
 * @param {object} tab - One of its tabs.
 * @returns {boolean}
 */
export function showsSimpleForm(item, tab) {
  if (tab.advanced) {
    return false;
  }
  const form = adminIaForm(item, tab);
  return !form || Boolean(form.simpleForm || (form.embedsPage && !form.isForm));
}

/**
 * What a feature tab renders of its own, instead of a button to today's page.
 * Its `component` is invoked with the tab's `@item` and `@tab`, and with
 * `@queryParams` and `@onChangeQueryParams` for the tab's query params (see
 * the tab's controller); `embedsPage` says it renders in place. Overview
 * tabs (`overview: true` in the registry) show the feature's summary. A tab
 * that declares `groups` (admin_features.yml) is a simple form with those
 * named cards, and a plugin's tab can render a component it registered.
 *
 * @param {object} item - The feature, from the registry.
 * @param {object} tab - One of its tabs.
 * @returns {{ component?: object, clears?: string[], embedsPage?: boolean, isForm?: boolean, queryParams?: string[], shares?: string[], simpleForm?: boolean, groups?: object[], replacesPage?: boolean } | undefined}
 */
export function adminIaForm(item, tab) {
  if (tab?.overview) {
    return { component: Overview, embedsPage: true };
  }
  const key = `${item?.id}/${tab?.id}`;
  return ADMIN_IA_FORMS[key] ?? declaredForm(key, tab);
}

/**
 * The query params a link to a tab opens it without, for the link's query.
 *
 * @param {object} item - The feature, from the registry.
 * @param {object} tab - One of its tabs.
 * @returns {Record<string, null>}
 */
export function clearedQueryParams(item, tab) {
  const names = adminIaForm(item, tab)?.clears ?? [];
  return Object.fromEntries(names.map((name) => [name, null]));
}

/**
 * The query params a link to a tab gives it on another of its feature's tabs:
 * the ones it opens without, and those both tabs share, as they are now.
 *
 * @param {object} item - The feature, from the registry.
 * @param {object} tab - The tab the link opens.
 * @param {string} [currentTabId] - The tab that is open.
 * @param {Record<string, string>} [queryParams] - The open tab's.
 * @returns {Record<string, string | null>}
 */
export function tabLinkQueryParams(item, tab, currentTabId, queryParams) {
  const query = clearedQueryParams(item, tab);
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
