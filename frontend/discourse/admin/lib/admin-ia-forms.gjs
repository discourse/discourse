// Spike: purpose-built forms and embedded pages for a tab, by `item/tab`.
// `embedsPage`: today's page is rendered in the tab, replacing its "open
// today's page" button. `replacesPage`: the tab stands in for today's page
// without rendering it (no button; today's URL opens the tab).
// `ownsSettings`: the form shows the tab's settings, so the common settings
// list is hidden; the rest are on the feature's Advanced tab and in All
// settings. `pageRoutes`: more of today's routes the tab embeds, mapped to the
// tab's query params.
// `isForm`: the embedded page is a purpose-built form, as wide as a simple
// form (today's config pages keep forms at the content width).
import AdminAreaSettings from "discourse/admin/components/admin-area-settings";
import AdminConfigAreaCard from "discourse/admin/components/admin-config-area-card";
import AdminConfigAreasAboutContactInformation from "discourse/admin/components/admin-config-area-cards/about/contact-information";
import AdminConfigAreasAboutExtraGroups from "discourse/admin/components/admin-config-area-cards/about/extra-groups";
import AdminConfigAreasAboutTranslatableGeneralSettings from "discourse/admin/components/admin-config-area-cards/about/translatable-general-settings";
import AdminConfigAreasAboutYourOrganization from "discourse/admin/components/admin-config-area-cards/about/your-organization";
import Components from "discourse/admin/components/admin-config-areas/components";
import AdminDesignWizardLaunch from "discourse/admin/components/admin-design-wizard-launch";
import AdminEmailAdvancedTest from "discourse/admin/components/admin-email-advanced-test";
import AdminEmailServerSettings from "discourse/admin/components/admin-email-server-settings";
import AdminFeatureAllowed from "discourse/admin/components/admin-feature-allowed";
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
import DButton from "discourse/ui-kit/d-button";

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

// A feature that is an upcoming change (its setting hidden from settings
// lists) is switched on its tab's card.
const upcomingChange = (setting, heading) => ({
  component: <template>
    <AdminFeatureUpcomingChange @heading={{heading}} @setting={{setting}} />
  </template>,
  embedsPage: true,
  isForm: true,
  ownsSettings: true,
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

const LOGIN_PROVIDER_ROUTE = "adminConfig.login.plugin-tab";

// A simple form: the tab's settings in titled cards with one Save. A group
// can describe its card, and render its settings with its own `component`.
const group = (
  heading,
  settings,
  { component, description, required } = {}
) => ({
  id: heading,
  heading: `admin.new_navigation.settings_form.groups.${heading}`,
  settings,
  component,
  description,
  required,
});
const simpleForm = (...groups) => ({ simpleForm: true, groups });
const credentials = (...settings) => simpleForm(group("credentials", settings));

// An ad network's tab: its setup, then a card per ad slot (the slots House ads
// uses) with that slot's settings, `slot` in each of `fields`' names.
const AD_SLOTS = [
  "above_site_header",
  "topic_list_top",
  "topic_above_post_stream",
  "topic_above_suggested",
  "post_bottom",
];
const adNetwork = (setup, fields, nthPost) =>
  simpleForm(
    group("ad_network_setup", setup),
    ...AD_SLOTS.map((slot) =>
      group(
        slot,
        [
          ...(slot === "post_bottom" ? [nthPost] : []),
          ...fields.map((field) => field(slot)),
        ],
        { description: `admin.adplugin.house_ads.${slot}.description` }
      )
    )
  );

export const ADMIN_IA_FORMS = {
  "about-your-site/community": simpleForm(
    group(
      "about",
      [
        "title",
        "site_description",
        "extended_site_description",
        "short_site_description",
        "about_banner_image",
      ],
      {
        component: AdminConfigAreasAboutTranslatableGeneralSettings,
        required: ["title"],
      }
    ),
    group(
      "team",
      [
        "about_page_extra_groups",
        "about_page_extra_groups_initial_members",
        "about_page_extra_groups_order",
        "about_page_extra_groups_show_description",
        "about_page_hidden_groups",
      ],
      {
        component: AdminConfigAreasAboutExtraGroups,
        description: "admin.config_areas.about.team_description",
        required: ["about_page_extra_groups_order"],
      }
    )
  ),
  "about-your-site/organization": simpleForm(
    group("your_organization", ["company_name", "company_url"], {
      component: AdminConfigAreasAboutYourOrganization,
      description: "admin.config_areas.about.your_organization_description",
    }),
    group(
      "contact",
      [
        "community_owner",
        "contact_email",
        "contact_url",
        "site_contact_username",
        "site_contact_group_name",
      ],
      { component: AdminConfigAreasAboutContactInformation }
    )
  ),
  "about-your-site/legal": simpleForm(
    group("policy_pages", ["tos_url", "privacy_policy_url", "faq_url"]),
    group("privacy", ["log_anonymizer_details", "display_eu_visitor_stats"])
  ),
  "about-your-site/site-admin": simpleForm(
    group("site_notice", ["global_notice"]),
    group("discourse_updates", ["version_checks", "new_version_emails"]),
    group("sharing_with_discourse", [
      "share_anonymized_statistics",
      "include_in_discourse_discover",
      "enable_powered_by_discourse",
    ])
  ),
  "api-keys/settings": simpleForm(
    group("api_keys", [
      "revoke_api_keys_unused_days",
      "api_key_default_allowed_ips",
    ]),
    group("webhook_events", [
      "retain_web_hook_events_period_days",
      "retain_web_hook_events_aggregate_days",
      "retry_web_hook_events",
    ])
  ),
  "email-settings/settings": simpleForm(
    group("sender", ["notification_email", "email_site_title", "email_prefix"]),
    group("sending", [
      "disable_emails",
      "max_emails_per_day_per_user",
      "unsubscribe_via_email",
    ]),
    group("digests", ["disable_digest_emails", "digest_topics"]),
    group("colors", ["email_accent_bg_color", "email_link_color"])
  ),
  "groups/group-permissions": simpleForm(
    group("topics", [
      "create_topic_allowed_groups",
      "personal_message_enabled_groups",
      "shared_drafts_allowed_groups",
    ]),
    group("posts", [
      "edit_post_allowed_groups",
      "whispers_allowed_groups",
      "here_mention_allowed_groups",
      "post_links_allowed_groups",
      "embedded_media_post_allowed_groups",
    ]),
    group("tags", ["create_tag_allowed_groups", "tag_topic_allowed_groups"]),
    group("accounts", [
      "uploaded_avatars_allowed_groups",
      "invite_allowed_groups",
    ]),
    group("moderators", ["enable_category_group_moderation"])
  ),
  "interface-and-layout/navigation": simpleForm(
    group("sidebar", [
      "navigation_menu",
      "default_navigation_menu_categories",
      "default_navigation_menu_tags",
      "default_sidebar_show_count_of_new_items",
    ]),
    group("mobile_footer", ["mobile_footer_navigation_tabs"])
  ),
  "localization/languages": simpleForm(
    group("member_languages", [
      "default_locale",
      "allowed_user_locales",
      "set_locale_from_accept_language_header",
      "support_mixed_text_direction",
    ]),
    group("translated_content", [
      "content_localization_enabled",
      "content_localization_supported_locales",
      "content_localization_language_switcher",
    ]),
    group("usernames", ["unicode_usernames"])
  ),
  "mcp-server/settings": simpleForm(
    group("access", [
      "mcp_oauth_dynamic_client_registration",
      "mcp_access_token_lifetime_minutes",
      "mcp_global_rate_limit_per_minute",
    ])
  ),
  "security/settings": simpleForm(
    group("site_security", [
      "force_https",
      "content_security_policy",
      "cors_origins",
      "allowed_iframes",
      "use_admin_ip_allowlist",
    ]),
    group("moderators", [
      "moderators_manage_categories",
      "moderators_view_emails",
      "moderators_change_trust_levels",
    ])
  ),
  "single-sign-on/discourseconnect": simpleForm(
    group("discourse_connect_client", [
      "discourse_connect_url",
      "discourse_connect_secret",
      "discourse_connect_overrides_groups",
    ]),
    group("discourse_connect_provider", [
      "enable_discourse_connect_provider",
      "discourse_connect_provider_secrets",
    ])
  ),
  "spam/settings": simpleForm(
    group("links", [
      "add_rel_nofollow_to_user_content",
      "newuser_spam_host_threshold",
      "allowed_spam_host_domains",
    ]),
    group("new_accounts", [
      "max_new_accounts_per_registration_ip",
      "auto_silence_fast_typers_on_first_post",
    ]),
    group("flagged_posts", ["hide_post_sensitivity"])
  ),
  "tracking-and-seo/search-engines": simpleForm(
    group("indexing", [
      "allow_index_in_robots_txt",
      "enable_sitemap",
      "google_site_verification_token",
      "exclude_rel_nofollow_domains",
    ])
  ),
  "uploads-and-previews/onebox": simpleForm(
    group("links", [
      "blocked_onebox_domains",
      "max_oneboxes_per_post",
      "allowed_inline_onebox_domains",
      "enable_inline_onebox_on_all_domains",
    ]),
    group("credentials", [
      "facebook_app_access_token",
      "github_onebox_access_tokens",
    ])
  ),
  "user-defaults/settings": simpleForm(
    group("email", [
      "default_email_digest_frequency",
      "default_email_level",
      "default_email_messages_level",
      "default_email_mailing_list_mode",
    ]),
    group("privacy", ["default_hide_profile", "default_hide_presence"]),
    group("tags", ["default_tags_watching", "default_tags_muted"]),
    group("interface", [
      "default_other_external_links_in_new_tab",
      "default_title_count_mode",
    ])
  ),
  "users/settings": simpleForm(
    group("usernames_and_names", [
      "min_username_length",
      "username_change_period",
      "enable_names",
      "full_name_requirement",
    ]),
    group("accounts", [
      "min_password_length",
      "email_editable",
      "invite_expiry_days",
      "allow_anonymous_mode",
    ]),
    group("profiles", [
      "enable_user_directory",
      "hide_user_profiles_from_public",
      "enable_user_status",
    ])
  ),
  "debug/debug": {
    component: AdminFeatureDebug,
    embedsPage: true,
    isForm: true,
    ownsSettings: true,
  },
  "gamification/settings": simpleForm(
    group("scoring", [
      "scorable_categories",
      "like_received_score_value",
      "solution_score_value",
      "post_created_score_value",
      "score_ranking_strategy",
    ])
  ),
  "patreon/settings": simpleForm(
    group("credentials", [
      "patreon_client_id",
      "patreon_client_secret",
      "patreon_creator_discourse_username",
      "patreon_creator_access_token",
    ]),
    group("accounts", [
      "patreon_login_enabled",
      "patreon_donation_prompt_enabled",
    ])
  ),
  "post-voting/settings": simpleForm(
    group("voting", [
      "post_voting_undo_vote_action_window",
      "post_voting_enable_likes_on_answers",
    ]),
    group("comments", [
      "post_voting_comment_enabled",
      "post_voting_comment_limit_per_post",
      "flag_posts_voting_comments_allowed_groups",
    ])
  ),
  "rss-polling/settings": simpleForm(
    group("polling", [
      "rss_polling_frequency",
      "rss_polling_feed_request_timeout",
      "rss_polling_use_pubdate",
      "rss_polling_update_tags",
    ]),
    group("logging", ["rss_polling_verbose_logging"])
  ),
  "security/captcha": simpleForm(
    group("provider", ["discourse_captcha_provider"]),
    group("credentials", [
      "hcaptcha_site_key",
      "hcaptcha_secret_key",
      "recaptcha_v3_site_key",
      "recaptcha_v3_secret_key",
    ])
  ),
  "single-sign-on/lti": simpleForm(
    group("provider", [
      "lti_authorization_endpoint",
      "lti_platform_issuer_id",
      "lti_platform_public_key",
      "lti_client_ids",
    ]),
    group("accounts", ["lti_email_verified"])
  ),
  "single-sign-on/oauth2": simpleForm(
    group("credentials", ["oauth2_client_id", "oauth2_client_secret"]),
    group("provider", [
      "oauth2_authorize_url",
      "oauth2_token_url",
      "oauth2_user_json_url",
      "oauth2_scope",
    ]),
    group("login_button", ["oauth2_button_title"])
  ),
  "single-sign-on/openid-connect": simpleForm(
    group("provider", [
      "openid_connect_discovery_document",
      "openid_connect_authorize_scope",
    ]),
    group("credentials", [
      "openid_connect_client_id",
      "openid_connect_client_secret",
    ])
  ),
  "social-login/amazon": simpleForm(
    group("credentials", [
      "login_with_amazon_client_id",
      "login_with_amazon_client_secret",
      "login_with_amazon_scope",
    ]),
    group("accounts", [
      "login_with_amazon_overrides_email",
      "login_with_amazon_user_can_connect",
      "login_with_amazon_user_can_revoke",
    ])
  ),
  "social-login/apple": credentials(
    "apple_client_id",
    "apple_team_id",
    "apple_key_id",
    "apple_pem"
  ),
  "social-login/microsoft": simpleForm(
    group("credentials", [
      "microsoft_auth_client_id",
      "microsoft_auth_client_secret",
      "microsoft_auth_tenant_id",
    ]),
    group("accounts", ["microsoft_auth_email_verified"])
  ),
  "solved/settings": simpleForm(
    group("who_can_use", [
      "accept_all_solutions_allowed_groups",
      "allow_solved_on_all_topics",
    ]),
    group("interface", [
      "show_who_marked_solved",
      "show_filter_by_solved_status",
      "prioritize_solved_topics_in_search",
    ]),
    group("topics", ["solved_topics_auto_close_hours"])
  ),
  "subscriptions/settings": simpleForm(
    group("stripe", [
      "discourse_subscriptions_public_key",
      "discourse_subscriptions_secret_key",
      "discourse_subscriptions_webhook_secret",
      "discourse_subscriptions_currency",
    ]),
    group("interface", ["discourse_subscriptions_extra_nav_subscribe"]),
    group("campaign", [
      "discourse_subscriptions_campaign_enabled",
      "discourse_subscriptions_campaign_product",
      "discourse_subscriptions_campaign_type",
      "discourse_subscriptions_campaign_goal",
      "discourse_subscriptions_campaign_banner_location",
      "discourse_subscriptions_campaign_banner_bg_image",
      "discourse_subscriptions_campaign_banner_shadow_color",
      "discourse_subscriptions_campaign_show_contributors",
    ])
  ),
  "trust-levels/settings": simpleForm(
    group("starting_level", [
      "default_trust_level",
      "default_invitee_trust_level",
    ]),
    group("promotion_requirements", [
      "tl1_requires_read_posts",
      "tl2_requires_days_visited",
      "tl3_requires_days_visited",
      "tl3_promotion_min_duration",
    ]),
    group("promotion_messages", [
      "send_tl1_welcome_message",
      "send_tl2_promotion_message",
    ])
  ),
  "updates/experimental": simpleForm(
    group("composer", [
      "enable_auto_grid_images",
      "enable_rich_text_paste",
      "enable_form_templates",
    ]),
    group("illegal_content", [
      "dsa_reporting_enabled",
      "dsa_notice_group",
      "dsa_community_rules",
      "dsa_moderation_appeal_email",
    ])
  ),
  "styleguide/styleguide": {
    component: <template>
      <AdminConfigAreaCard
        class="admin-feature-styleguide"
        @description="admin.new_navigation.debug.styleguide.description"
        @heading="admin.new_navigation.debug.styleguide.title"
      >
        <:content>
          <DButton
            class="btn-default"
            @href="/styleguide"
            @label="admin.new_navigation.debug.styleguide.open"
          />
        </:content>
      </AdminConfigAreaCard>
    </template>,
    embedsPage: true,
    isForm: true,
    ...simpleForm(),
  },
  "ads/general": simpleForm(
    group("where_ads_hide", [
      "no_ads_for_personal_messages",
      "no_ads_for_restricted_categories",
      "no_ads_for_groups",
      "no_ads_for_categories",
      "no_ads_for_tags",
    ]),
    group("house_ads", [
      "house_ads_frequency",
      "house_ads_after_nth_topic",
      "house_ads_after_nth_post",
      "house_ads_after_nth_root",
      "ad_plugin_routes_enabled",
    ]),
    group("ads_txt", ["ads_txt"]),
    group("ad_tracking", ["ad_plugin_enable_tracking"])
  ),
  "ads/adsense": adNetwork(
    ["adsense_publisher_code", "adsense_exclude_groups"],
    [
      (slot) => `adsense_${slot}_code`,
      (slot) => `adsense_${slot}_ad_sizes`,
      (slot) => `adsense_mobile_${slot}_code`,
      (slot) => `adsense_mobile_${slot}_ad_size`,
    ],
    "adsense_nth_post_code"
  ),
  // The plugin renders today's DFP category list as a card after the settings
  // (admin-feature-tab-after-settings), so the tab replaces that page. Its
  // new/edit pages stay today's.
  "ads/dfp-gam": {
    ...adNetwork(
      ["dfp_publisher_id", "dfp_publisher_id_mobile", "dfp_exclude_groups"],
      [
        (slot) => `dfp_${slot}_code`,
        (slot) => `dfp_${slot}_ad_sizes`,
        (slot) => `dfp_mobile_${slot}_code`,
        (slot) => `dfp_mobile_${slot}_ad_sizes`,
        (slot) => `dfp_target_${slot}_key_code`,
        (slot) => `dfp_target_${slot}_value_code`,
      ],
      "dfp_nth_post_code"
    ),
    replacesPage: true,
    pageRoutes: { "adminPlugins.show.dfpSettings.index": () => ({}) },
  },
  "ads/amazon": adNetwork(
    ["amazon_exclude_groups"],
    [
      (slot) => `amazon_${slot}_src_code`,
      (slot) => `amazon_${slot}_ad_width_code`,
      (slot) => `amazon_${slot}_ad_height_code`,
      (slot) => `amazon_mobile_${slot}_src_code`,
      (slot) => `amazon_mobile_${slot}_ad_width_code`,
      (slot) => `amazon_mobile_${slot}_ad_height_code`,
    ],
    "amazon_nth_post_code"
  ),
  "ads/adbutler": adNetwork(
    [
      "adbutler_publisher_id",
      "adbutler_adserver_hostname",
      "adbutler_exclude_groups",
    ],
    [
      (slot) => `adbutler_${slot}_zone_id`,
      (slot) => `adbutler_mobile_${slot}_zone_id`,
    ],
    "adbutler_nth_post"
  ),
  "ads/carbon-ads": simpleForm(
    group("ad_network_setup", [
      "carbonads_serve_id",
      "carbonads_placement",
      "carbonads_exclude_groups",
    ]),
    group("ad_slots", [
      "carbonads_above_site_header_enabled",
      "carbonads_topic_list_top_enabled",
      "carbonads_above_post_stream_enabled",
    ])
  ),
  "assign/settings": simpleForm(
    group("who_can_use", ["assign_allowed_on_groups", "assigns_public"]),
    group("assignments", [
      "unassign_on_close",
      "reassign_on_open",
      "max_assigned_topics",
      "remind_assigns_frequency",
    ]),
    group("statuses", ["enable_assign_status", "assign_statuses"])
  ),
  "chat/settings": simpleForm(
    group("who_can_chat", [
      "enable_public_channels",
      "chat_allowed_groups",
      "direct_message_enabled_groups",
      "chat_allow_uploads",
    ]),
    group("retention", [
      "chat_channel_retention_days",
      "chat_dm_retention_days",
      "chat_allow_archiving_channels",
    ])
  ),
  "composer/formatting": simpleForm(
    group("text_formatting", [
      "details_enabled",
      "spoiler_enabled",
      "enable_markdown_footnotes",
      "checklist_enabled",
    ]),
    group("rich_content", [
      "discourse_math_enabled",
      "discourse_graphviz_enabled",
      "discourse_local_dates_enabled",
      "lazy_videos_enabled",
    ])
  ),
  "composer/polls": simpleForm(
    group("who_can_use", ["poll_create_allowed_groups"]),
    group("polls", [
      "poll_maximum_options",
      "poll_edit_window_mins",
      "poll_default_public",
    ]),
    group("results", [
      "poll_groupable_user_fields",
      "poll_export_data_explorer_query_id",
      "poll_export_ranked_choice_data_explorer_query_id",
    ])
  ),
  "emoji-and-reactions/reactions": simpleForm(
    group("reactions", [
      "discourse_reactions_enabled_reactions",
      "discourse_reactions_allow_any_emoji",
      "discourse_reactions_excluded_from_like",
    ]),
    group("like_button", [
      "discourse_reactions_like_icon",
      "discourse_reactions_reaction_for_like",
      "discourse_reactions_desaturated_reaction_panel",
    ])
  ),
  "events/settings": simpleForm(
    group("events", [
      "discourse_post_event_enabled",
      "discourse_post_event_allowed_on_groups",
    ]),
    group("calendar", [
      "calendar_categories",
      "events_calendar_categories",
      "holiday_calendar_topic_id",
      "calendar_first_day_of_week",
      "sidebar_show_upcoming_events",
    ])
  ),
  "github/settings": simpleForm(
    group("links", [
      "github_linkback_enabled",
      "github_linkback_projects",
      "github_linkback_access_token",
      "github_permalinks_enabled",
      "github_pr_status_enabled",
    ]),
    group("badges", ["github_badges_enabled", "github_badges_repos"])
  ),
  "live/settings": simpleForm(
    group("who_can_use", [
      "live_allowed_groups",
      "live_create_room_allowed_groups",
      "live_direct_calls_allowed_groups",
      "live_video_allowed_groups",
      "live_screen_share_allowed_groups",
    ]),
    group("rooms", [
      "live_max_room_participants",
      "live_livekit_recording_enabled",
      "live_subtitles_enabled",
      "live_chat_enabled",
    ])
  ),
  "zendesk/settings": simpleForm(
    group("credentials", [
      "zendesk_url",
      "zendesk_jobs_api_token",
      "zendesk_jobs_email",
    ]),
    group("who_can_use", ["zendesk_create_ticket_allowed_groups"]),
    group("sync", [
      "zendesk_autogenerate_categories",
      "sync_comments_from_zendesk",
    ])
  ),
  "backups/settings": simpleForm(
    group("schedule", [
      "enable_backups",
      "backup_frequency",
      "backup_time_of_day",
      "maximum_backups",
    ]),
    group("storage", [
      "backup_location",
      "s3_backup_bucket",
      "backup_with_uploads",
    ]),
    group("restore", ["allow_restore"])
  ),
  "embed-on-your-site/settings": simpleForm(
    group("embedded_topics", [
      "embed_any_origin",
      "embed_topics_list",
      "embed_set_canonical_url",
      "embed_full_app",
    ])
  ),
  "emoji-and-reactions/gifs": simpleForm(
    group("provider", [
      "klipy_api_key",
      "klipy_content_filter",
      "klipy_country",
      "klipy_locale",
    ]),
    group("results", [
      "klipy_file_detail",
      "klipy_max_results_limit",
      "klipy_limit_infinite_search_results",
    ])
  ),
  "interface-and-layout/settings": simpleForm(
    group("homepage", ["default_homepage", "top_menu", "categories_topics"]),
    group("header_and_colors", [
      "short_title",
      "interface_color_selector",
      "enable_welcome_banner",
    ])
  ),
  "moderation/settings": simpleForm(
    group("flags", [
      "flag_post_allowed_groups",
      "max_flags_per_day",
      "num_flaggers_to_close_topic",
      "auto_respond_to_flag_actions",
    ]),
    group("illegal_content", [
      "allow_all_users_to_flag_illegal_content",
      "email_address_to_report_illegal_content",
    ])
  ),
  "notifications/settings": simpleForm(
    group("push_notifications", [
      "push_notifications_prompt",
      "enable_desktop_push_notifications",
      "push_notifications_icon",
    ]),
    group("mentions_and_edits", [
      "max_mentions_per_post",
      "max_users_notified_per_group_mention",
      "disable_system_edit_notifications",
    ])
  ),
  "rate-limits/settings": simpleForm(
    group("wait_between_posts", [
      "rate_limit_create_topic",
      "rate_limit_create_post",
    ]),
    group("daily_limits", [
      "max_topics_per_day",
      "max_likes_per_day",
      "max_edits_per_day",
      "max_invites_per_day",
    ]),
    group("first_day", ["max_topics_in_first_day", "max_replies_in_first_day"])
  ),
  "search/settings": simpleForm(
    group("who_can_search", [
      "allow_anonymous_search",
      "min_search_term_length",
    ]),
    group("results", [
      "search_experience",
      "search_default_sort_order",
      "search_ignore_accents",
    ]),
    group("logging", ["log_search_queries"])
  ),
  "sign-up-and-login/settings": simpleForm(
    group("who_can_join", [
      "allow_new_registrations",
      "invite_only",
      "must_approve_users",
      "login_required",
    ]),
    group("how_people_log_in", [
      "enable_local_logins",
      "enable_local_logins_via_email",
      "allow_passkeys_for_2fa",
      "enforce_second_factor",
    ]),
    group("email_domains", [
      "blocked_email_domains",
      "allowed_email_domains",
      "auto_approve_email_domains",
    ])
  ),
  "social-login/discord": credentials("discord_client_id", "discord_secret"),
  "social-login/facebook": credentials(
    "facebook_app_id",
    "facebook_app_secret"
  ),
  "social-login/github": credentials(
    "github_client_id",
    "github_client_secret"
  ),
  "social-login/google": simpleForm(
    group("credentials", [
      "google_oauth2_client_id",
      "google_oauth2_client_secret",
    ]),
    group("hosted_domain", [
      "google_oauth2_hd",
      "google_oauth2_hd_groups",
      "google_oauth2_hd_groups_allowed",
      "google_oauth2_hd_groups_service_account_admin_email",
      "google_oauth2_hd_groups_service_account_json",
    ])
  ),
  "social-login/linkedin": credentials(
    "linkedin_oidc_client_id",
    "linkedin_oidc_client_secret"
  ),
  "social-login/twitter": credentials(
    "twitter_consumer_key",
    "twitter_consumer_secret"
  ),
  "uploads-and-previews/files": simpleForm(
    group("sizes_and_types", [
      "max_image_size_kb",
      "max_attachment_size_kb",
      "authorized_extensions",
      "authorized_extensions_for_staff",
    ]),
    group("images", [
      "download_remote_images_to_local",
      "block_hotlinked_media",
      "strip_image_metadata",
      "default_avatars",
    ]),
    group("storage", [
      "enable_s3_uploads",
      "s3_upload_bucket",
      "s3_cdn_url",
      "secure_uploads",
    ])
  ),
  "tracking-and-seo/analytics": simpleForm(
    group("google_analytics", [
      "ga_version",
      "ga_universal_tracking_code",
      "gtm_container_id",
    ])
  ),
  "api-keys/api-keys": { component: AdminFeatureApiKeys, embedsPage: true },
  "backups/backups": { component: backups("backups"), embedsPage: true },
  "backups/logs": { component: backups("logs"), embedsPage: true },
  "badges/badges": { component: AdminFeatureBadges, embedsPage: true },
  "branding/logo": logo("logo"),
  "branding/mobile": logo("mobile"),
  "branding/email-and-social": logo("email-and-social"),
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
  "composer/form-templates": {
    component: AdminFeatureFormTemplates,
    embedsPage: true,
  },
  "discussion/categories": {
    component: AdminFeatureCategories,
    embedsPage: true,
  },
  "discussion/tags": { component: AdminFeatureTagGroups, embedsPage: true },
  // The wizard is outside the admin; its tab says what it is and opens it,
  // as Debug's cards do.
  "setup-wizard/setup-wizard": {
    component: <template>
      <AdminConfigAreaCard
        class="admin-feature-setup-wizard"
        @description="admin.new_navigation.setup_wizard.description"
        @heading="admin.new_navigation.registry.tabs.setup_wizard.setup_wizard.name"
      >
        <:content>
          <DButton
            class="btn-default"
            @href="/wizard"
            @label="admin.new_navigation.setup_wizard.open"
          />
        </:content>
      </AdminConfigAreaCard>
    </template>,
    embedsPage: true,
  },
  "setup-wizard/design-wizard": {
    component: AdminDesignWizardLaunch,
    embedsPage: true,
  },
  "dashboard/highlights": {
    component: AdminFeatureDashboard,
    embedsPage: true,
  },
  "discussion/posting": simpleForm(
    group("topics", [
      "min_topic_title_length",
      "max_topic_title_length",
      "allow_uncategorized_topics",
      "topic_featured_link_enabled",
      "auto_close_topics_post_count",
    ]),
    group("posts", ["min_post_length", "max_post_length"]),
    group("mentions_and_edits", [
      "enable_mentions",
      "here_mention",
      "post_edit_time_limit",
      "edit_history_visible_to_public",
    ]),
    group("reading", ["suggested_topics", "nested_replies_enabled"]),
    group("sharing", ["share_links", "enable_page_publishing"])
  ),
  // The heat thresholds' presets, above the list that holds them.
  "discussion/advanced": { component: AdminHeatPresets },
  "email-logs/sent": { component: EmailLogsSent, embedsPage: true },
  "email-logs/skipped": { component: EmailLogsSkipped, embedsPage: true },
  "email-logs/bounced": { component: EmailLogsBounced, embedsPage: true },
  "email-logs/received": { component: EmailLogsReceived, embedsPage: true },
  "email-logs/rejected": { component: EmailLogsRejected, embedsPage: true },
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
  },
  "logs-and-screening/screened-emails": {
    component: allowedIf(["can_see_emails"], AdminScreenedEmails),
    embedsPage: true,
  },
  "logs-and-screening/screened-ips": {
    component: allowedIf(["can_see_ip"], AdminScreenedIpAddresses),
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
  "moderation/flags": { component: AdminFeatureFlags, embedsPage: true },
  "themes-and-components/components": {
    component: Components,
    embedsPage: true,
  },
  "themes-and-components/themes": {
    component: AdminFeatureThemes,
    embedsPage: true,
  },
  "themes-and-components/theme-site-settings": {
    component: ThemeSiteSettings,
    embedsPage: true,
  },
  "interface-and-layout/welcome-banner": {
    component: AdminWelcomeBannerForm,
    embedsPage: true,
    isForm: true,
  },
  "groups/all-groups": { component: AdminFeatureGroups, embedsPage: true },
  "webhooks/settings": { component: AdminFeatureWebhooks, embedsPage: true },
  "users/all-users": { component: AdminFeatureUsers, embedsPage: true },
  "user-fields/user-fields": {
    component: AdminFeatureUserFields,
    embedsPage: true,
  },
  "updates/upcoming-changes": {
    component: AdminFeatureUpcomingChanges,
    embedsPage: true,
  },
  "updates/what-s-new": { component: AdminFeatureWhatsNew, embedsPage: true },
  "plugins/settings": {
    component: AdminFeaturePlugins,
    embedsPage: true,
  },
  "reports/reports": { component: AdminReports, embedsPage: true },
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
  "anniversaries/rewind": upcomingChange(
    "discourse_rewind_enabled",
    "admin.new_navigation.registry.tabs.anniversaries.rewind.name"
  ),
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
      { component: watchedWords(actionKey), embedsPage: true },
    ])
  ),
};

// A login provider's settings page (a plugin's, at
// /admin/config/login-and-authentication/<area>) renders in its tab.
const loginProviderForms = new Map();

function loginProviderForm(tab) {
  const area = tab.route === LOGIN_PROVIDER_ROUTE && tab.routeModels?.[0];
  if (!area) {
    return;
  }
  if (!loginProviderForms.has(area)) {
    loginProviderForms.set(area, {
      component: areaForm(area),
      embedsPage: true,
      ownsSettings: true,
    });
  }
  return loginProviderForms.get(area);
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
  return ADMIN_IA_FORMS[`${item?.id}/${tab.id}`] ?? loginProviderForm(tab);
}
