import AdminAreaSettings from "discourse/admin/components/admin-area-settings";
import AdminConfigAreaCard from "discourse/admin/components/admin-config-area-card";
import AdminConfigAreasAboutContactInformation from "discourse/admin/components/admin-config-area-cards/about/contact-information";
import AdminConfigAreasAboutExtraGroups from "discourse/admin/components/admin-config-area-cards/about/extra-groups";
import AdminConfigAreasAboutTranslatableGeneralSettings from "discourse/admin/components/admin-config-area-cards/about/translatable-general-settings";
import AdminConfigAreasAboutYourOrganization from "discourse/admin/components/admin-config-area-cards/about/your-organization";
import Components from "discourse/admin/components/admin-config-areas/components";
import AdminDesignWizardLaunch from "discourse/admin/components/admin-design-wizard-launch";
import AdminFeatureAllowed from "discourse/admin/components/admin-feature-allowed";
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
import DButton from "discourse/ui-kit/d-button";

const Overview = <template>
  <AdminFeatureOverview @feature={{@item.id}} />
</template>;

// The settings of an area, as today's page for that area lists them.
const areaForm = (area) => <template>
  <AdminAreaSettings
    @area={{area}}
    @hideFilter={{true}}
    @showBreadcrumb={{false}}
  />
</template>;

// Today's routes check these permissions; a tab renders the page only for
// users who have them.
const allowedIf = (permissions, Page) => <template>
  <AdminFeatureAllowed @permissions={{permissions}}><Page
    /></AdminFeatureAllowed>
</template>;

// By `item/tab`. `queryParams`: the tab's query params the page reads, which
// old URLs may add. The server lists the tabs that embed a page, and their
// query params, in AdminRedirects::PAGE_TABS; a spec checks they match.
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
  "api-keys/api-keys": { component: AdminFeatureApiKeys, embedsPage: true },
  "backups/backups": { component: AdminFeatureBackupsFiles, embedsPage: true },
  "backups/logs": { component: AdminFeatureBackupsLogs, embedsPage: true },
  "badges/badges": { component: AdminFeatureBadges, embedsPage: true },
  "branding/fonts": {
    component: AdminFontsForm,
    embedsPage: true,
    isForm: true,
    ownsSettings: true,
  },
  "branding/color-palettes": {
    component: AdminFeatureColorPalettes,
    embedsPage: true,
  },
  "dashboard/highlights": {
    component: AdminFeatureDashboard,
    embedsPage: true,
    queryParams: ["end_date", "range", "start_date"],
  },
  "discussion/categories": {
    component: AdminFeatureCategories,
    embedsPage: true,
    queryParams: ["type"],
  },
  "discussion/tags": { component: AdminFeatureTagGroups, embedsPage: true },
  "discourse-id/settings": {
    component: AdminFeatureDiscourseId,
    embedsPage: true,
  },
  "email-logs/sent": { component: EmailLogsSent, embedsPage: true },
  "email-logs/skipped": { component: EmailLogsSkipped, embedsPage: true },
  "email-logs/bounced": { component: EmailLogsBounced, embedsPage: true },
  "email-logs/received": { component: EmailLogsReceived, embedsPage: true },
  "email-logs/rejected": { component: EmailLogsRejected, embedsPage: true },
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
    queryParams: ["period", "searchType"],
  },
  "logs-and-screening/staff-actions": {
    component: AdminFeatureStaffActionLogs,
    embedsPage: true,
    queryParams: ["filters"],
  },
  "logs-and-screening/screened-emails": {
    component: allowedIf(["can_see_emails"], AdminScreenedEmails),
    embedsPage: true,
  },
  "logs-and-screening/screened-ips": {
    component: allowedIf(["can_see_ip"], AdminScreenedIpAddresses),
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
  "plugins/settings": { component: AdminFeaturePlugins, embedsPage: true },
  "problem-checks/checks": {
    component: AdminFeatureProblemChecks,
    embedsPage: true,
  },
  "problem-checks/problems": {
    component: AdminFeatureProblems,
    embedsPage: true,
  },
  "reports/reports": { component: AdminReports, embedsPage: true },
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
  },
  "watched-words/censor": {
    component: AdminFeatureWatchedWords,
    embedsPage: true,
    queryParams: ["filter"],
  },
  "watched-words/require-approval": {
    component: AdminFeatureWatchedWords,
    embedsPage: true,
    queryParams: ["filter"],
  },
  "watched-words/flag": {
    component: AdminFeatureWatchedWords,
    embedsPage: true,
    queryParams: ["filter"],
  },
  "watched-words/replace": {
    component: AdminFeatureWatchedWords,
    embedsPage: true,
    queryParams: ["filter"],
  },
  "watched-words/link": {
    component: AdminFeatureWatchedWords,
    embedsPage: true,
    queryParams: ["filter"],
  },
  "watched-words/tag": {
    component: AdminFeatureWatchedWords,
    embedsPage: true,
    queryParams: ["filter"],
  },
  "watched-words/silence": {
    component: AdminFeatureWatchedWords,
    embedsPage: true,
    queryParams: ["filter"],
  },
  "webhooks/settings": { component: AdminFeatureWebhooks, embedsPage: true },
  "setup-wizard/design-wizard": {
    component: DesignWizardCard,
    embedsPage: true,
    isForm: true,
  },
};

// A login provider's tab (a plugin's, on today's
// /admin/config/login-and-authentication/<area> page) renders that page's
// settings in place: they are `admin_level: form`, so the tab has no list
// of its own. No plugin names in core: any tab on that route qualifies.
const LOGIN_PROVIDER_ROUTE = "adminConfig.login.plugin-tab";
const loginProviderForms = new Map();

function loginProviderForm(tab) {
  const area = tab?.route === LOGIN_PROVIDER_ROUTE && tab.routeModels?.[0];
  if (!area) {
    return;
  }
  if (!loginProviderForms.has(area)) {
    loginProviderForms.set(area, {
      component: areaForm(area),
      embedsPage: true,
      isForm: true,
      ownsSettings: true,
    });
  }
  return loginProviderForms.get(area);
}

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
// lists) is switched on its tab's card.
const upcomingChange = (setting) => ({
  component: <template>
    <AdminFeatureUpcomingChange @heading={{@tab.name}} @setting={{setting}} />
  </template>,
  embedsPage: true,
  isForm: true,
  ownsSettings: true,
});

// A tab whose page is elsewhere: a card with a button that opens it, as wide
// as a simple form, the tab's settings following it.
const linkCard = ({ href, description, label }) => ({
  component: <template>
    <LinkCard @description={{description}} @heading={{@tab.name}}>
      <DButton class="btn-default" @href={{href}} @label={{label}} />
    </LinkCard>
  </template>,
  embedsPage: true,
  isForm: true,
  simpleForm: true,
});

/**
 * Whether a tab shows its settings as a simple form (cards, one Save bar),
 * the default kind, also under an embedded page that lists things. A tab
 * with a purpose-built form (`isForm`) keeps today's settings list under it.
 *
 * @param {object} item - The feature, from the registry.
 * @param {object} tab - One of its tabs.
 * @returns {boolean}
 */
export function showsSimpleForm(item, tab) {
  const form = adminIaForm(item, tab);
  return !form || Boolean(form.simpleForm || (form.embedsPage && !form.isForm));
}

/**
 * What a feature tab renders of its own, instead of a button to today's page.
 * Its `component` is invoked with the tab's `@item` and `@tab`, and with
 * `@queryParams` and `@onChangeQueryParams` for the tab's query params (see
 * the tab's controller); `embedsPage` says it renders in place. Overview
 * tabs (`overview: true` in the registry) show the feature's summary, and a
 * login provider's tab its page's settings. A tab that declares `groups`
 * (admin_features.yml) is a simple form with those named cards, and a
 * plugin's tab can render a component it registered.
 *
 * @param {object} item - The feature, from the registry.
 * @param {object} tab - One of its tabs.
 * @returns {{ component?: object, embedsPage?: boolean, isForm?: boolean, queryParams?: string[], simpleForm?: boolean, groups?: object[], replacesPage?: boolean } | undefined}
 */
export function adminIaForm(item, tab) {
  if (tab?.overview) {
    return { component: Overview, embedsPage: true };
  }
  const key = `${item?.id}/${tab?.id}`;
  return (
    ADMIN_IA_FORMS[key] ?? loginProviderForm(tab) ?? declaredForm(key, tab)
  );
}
