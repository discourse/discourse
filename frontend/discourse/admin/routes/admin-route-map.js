/* eslint-disable ember/route-path-style */
export default function () {
  this.route("admin", function () {
    this.route("dashboard", { path: "/" });
    this.route("adminSiteTraffic", {
      path: "/dashboard/site-traffic-explorer",
      resetNamespace: true,
    });

    this.route(
      "adminSiteSettings",
      { path: "/site_settings", resetNamespace: true },
      function () {
        this.route("adminSiteSettingsCategory", {
          path: "category/:category_id",
          resetNamespace: true,
        });
      }
    );

    this.route(
      "adminEmailLogs",
      { path: "/email-logs", resetNamespace: true },
      function () {
        this.route("sent", { path: "/" });
        this.route("skipped");
        this.route("bounced");
        this.route("received");
        this.route("rejected");
      }
    );

    this.route(
      "adminEmail",
      { path: "/email", resetNamespace: true },
      function () {
        this.route("settings", { path: "/" });
        this.route("serverSettings", { path: "/server-settings" });
        this.route("previewDigest", { path: "/preview" });
        this.route("previewDigestLegacy", { path: "/preview-digest" });
        this.route("advancedTest", { path: "/advanced-test" });
        this.route(
          "adminEmailTemplates",
          { path: "/templates", resetNamespace: true },
          function () {
            this.route("edit", { path: "/:id" });
          }
        );
      }
    );

    this.route(
      "adminCustomize",
      { path: "/customize", resetNamespace: true },
      function () {
        this.route("colors");
        this.route("colors-show", { path: "/colors/:scheme_id" });
        this.route(
          "adminCustomizeThemes",
          { path: "/:type", resetNamespace: true },
          function () {
            this.route("show", { path: "/:theme_id" }, function () {
              this.route("schema", { path: "schema/:setting_name" });
            });
            this.route("edit", { path: "/:theme_id/:target/:field_name/edit" });
          }
        );
        this.route(
          "adminSiteText",
          { path: "/site_texts", resetNamespace: true },
          function () {
            this.route("edit", { path: "/:id" });
          }
        );
        this.route(
          "adminEmbedding",
          {
            path: "/embedding",
            resetNamespace: true,
          },
          function () {
            this.route("index", { path: "/" });
            this.route("settings");
            this.route("postsAndTopics", { path: "/posts_and_topics" });
            this.route("crawlers");
            this.route("new");
            this.route("edit", { path: "/:id" });
          }
        );
        this.route("adminCustomizeRobotsTxt", {
          path: "/robots",
          resetNamespace: true,
        });
        this.route(
          "adminCustomizeEmailStyle",
          { path: "/email_style", resetNamespace: true },
          function () {
            this.route("edit", { path: "/:field_name" });
          }
        );
        this.route(
          "adminCustomizeFormTemplates",
          { path: "/form-templates", resetNamespace: true },
          function () {
            this.route("new");
            this.route("edit", { path: "/:id" });
            this.route("translations", { path: "/:id/translations" });
          }
        );
        this.route(
          "adminWatchedWords",
          { path: "/watched_words", resetNamespace: true },
          function () {
            this.route("action", { path: "/action/:action_id" });
          }
        );
      }
    );

    this.route("adminApi", { path: "/api", resetNamespace: true }, function () {
      this.route(
        "adminApiKeys",
        { path: "/keys", resetNamespace: true },
        function () {
          this.route("settings");
          this.route("show", { path: "/:api_key_id" });
          this.route("new");
        }
      );

      this.route(
        "adminWebHooks",
        { path: "/web_hooks", resetNamespace: true },
        function () {
          this.route("new");
          this.route("show", { path: "/:web_hook_id" });
          this.route("edit", { path: "/:web_hook_id/edit" });
        }
      );
    });

    this.route(
      "admin.backups",
      { path: "/backups", resetNamespace: true },
      function () {
        this.route("logs");
        this.route("settings");
      }
    );

    this.route(
      "adminProblemChecks",
      { path: "/problem-checks", resetNamespace: true },
      function () {
        this.route("index", { path: "/" });
      }
    );

    this.route(
      "adminReports",
      { path: "/reports", resetNamespace: true },
      function () {
        this.route("index", { path: "/" });
        this.route("show", { path: ":type" });
        this.route("dashboardSettings", { path: "dashboard-settings" });
      }
    );

    this.route(
      "adminLogs",
      { path: "/logs", resetNamespace: true },
      function () {
        this.route("staffActionLogs", { path: "/staff_action_logs" });
        this.route("screenedEmails", { path: "/screened_emails" });
        this.route("screenedIpAddresses", { path: "/screened_ip_addresses" });
        this.route("screenedUrls", { path: "/screened_urls" });
        this.route(
          "adminSearchLogs",
          { path: "/search_logs", resetNamespace: true },
          function () {
            this.route("index", { path: "/" });
            this.route("term");
          }
        );
      }
    );

    this.route("adminBotsNew", {
      path: "/users/bots/new",
      resetNamespace: true,
    });

    this.route(
      "adminUsers",
      { path: "/users", resetNamespace: true },
      function () {
        this.route("settings");
        this.route(
          "adminUser",
          { path: "/:user_id/:username", resetNamespace: true },
          function () {
            this.route("badges");
            this.route("tl3Requirements", { path: "/tl3_requirements" });
          }
        );

        this.route(
          "adminUsersList",
          { path: "/list", resetNamespace: true },
          function () {
            this.route("show", { path: "/:filter" });
          }
        );
      }
    );

    this.route(
      "adminBadges",
      { path: "/badges", resetNamespace: true },
      function () {
        this.route("settings");
        this.route("award", { path: "/award/:badge_id" });
        this.route("show", { path: "/:badge_id" });
      }
    );

    this.route(
      "adminGroups",
      { path: "/groups", resetNamespace: true },
      function () {
        this.route("settings");
      }
    );

    this.route(
      "adminConfig",
      { path: "/config", resetNamespace: true },
      function () {
        this.route("flags", function () {
          this.route("index", { path: "/" });
          this.route("new");
          this.route("edit", { path: "/:flag_id" });
          this.route("settings");
        });

        this.route("about");
        this.route("upcomingChanges", { path: "/upcoming-changes" });

        this.route("login", { path: "/login-and-authentication" }, function () {
          this.route("settings", {
            path: "/",
          });
          this.route("authenticators");
          this.route("discourseconnect");
          this.route("discourse-id");
          // Lets plugins register routes via register_admin_config_login_route
          this.route("plugin-tab", {
            path: "/*wildcard",
          });
        });
        this.route("content", function () {
          this.route("categoriesAndTags", { path: "/" });
          this.route("settings");
          this.route("sharing");
          this.route("postsAndTopics", { path: "/posts-and-topics" });
          this.route("statsAndThresholds", { path: "/stats-and-thresholds" });
        });
        this.route(
          "categoryManagement",
          { path: "/category-management" },
          function () {
            this.route("index", {
              path: "/",
            });
            this.route("settings");
            this.route("type", {
              path: "/:category_type_id",
            });
          }
        );
        this.route("localization", function () {
          this.route("settings", {
            path: "/",
          });
        });
        this.route("notifications", function () {
          this.route("settings", {
            path: "/",
          });
        });
        this.route("search", function () {
          this.route("settings", {
            path: "/",
          });
        });
        this.route("legal", function () {
          this.route("settings", {
            path: "/",
          });
        });
        this.route("experimental", function () {
          this.route("settings", {
            path: "/",
          });
        });
        this.route("other", function () {
          this.route("settings", {
            path: "/",
          });
        });
        this.route("files", function () {
          this.route("settings", {
            path: "/",
          });
        });
        this.route("interface", function () {
          this.route("settings", {
            path: "/",
          });
        });
        this.route(
          "groupPermissions",
          { path: "/group-permissions" },
          function () {
            this.route("settings", {
              path: "/",
            });
          }
        );
        this.route("userDefaults", { path: "user-defaults" }, function () {
          this.route("settings", {
            path: "/",
          });
        });
        this.route("siteAdmin", { path: "/site-admin" }, function () {
          this.route("settings", {
            path: "/",
          });
        });
        this.route("trustLevels", { path: "/trust-levels" }, function () {
          this.route("settings", {
            path: "/",
          });
        });
        this.route("customize", function () {
          this.route("themes");
          this.route("components");
          this.route("themeSiteSettings", { path: "/theme-site-settings" });
        });
        this.route(
          "adminAnalytics",
          { path: "/analytics-and-seo", resetNamespace: true },
          function () {
            this.route("settings", {
              path: "/",
            });
          }
        );
        this.route(
          "adminPermalinks",
          { path: "/permalinks", resetNamespace: true },
          function () {
            this.route("new");
            this.route("index", { path: "/" });
            this.route("settings");
            this.route("edit", { path: "/:permalink_id" });
          }
        );
        this.route(
          "adminUserFields",
          { path: "/user-fields", resetNamespace: true },
          function () {
            this.route("new");
            this.route("edit", { path: "/:id/edit" });
            this.route("index", { path: "/" });
          }
        );
        this.route(
          "adminEmojis",
          { path: "/emoji", resetNamespace: true },
          function () {
            this.route("new");
            this.route("import");
            this.route("index", { path: "/" });
            this.route("settings");
          }
        );
        this.route("developer", function () {
          this.route("settings", { path: "/" });
        });
        this.route("mcp", function () {
          this.route("index", { path: "/" });
          this.route("access", function () {
            this.route("index", { path: "/" });
            this.route("new");
            this.route("edit", { path: "/:group_id/edit" });
          });
          this.route("capabilities");
          this.route("clients", function () {
            this.route("index", { path: "/" });
            this.route("new");
            this.route("edit", { path: "/:id/edit" });
            this.route("show", { path: "/:id" });
          });
          this.route("authorizations");
          this.route("activity");
          this.route("settings");
        });
        this.route("logo");
        this.route("fonts");
        this.route("gifs", function () {
          this.route("settings", { path: "/" });
        });
        this.route("adminWelcomeBanner", { path: "/welcome-banner" });
        this.route("navigation", function () {
          this.route("settings", { path: "/" });
        });
        this.route("onebox", function () {
          this.route("settings", { path: "/" });
        });
        this.route("rate-limits", function () {
          this.route("settings", { path: "/" });
        });
        this.route("security", function () {
          this.route("settings", { path: "/" });
        });
        this.route("spam", function () {
          this.route("settings", { path: "/" });
        });

        this.route(
          "colorPalettes",
          {
            path: "/colors",
          },
          function () {
            this.route("show", {
              path: "/:palette_id",
            });
          }
        );
      }
    );
    this.route("schema", { path: "schema/:setting_name" });
    this.route(
      "adminPlugins",
      { path: "/plugins", resetNamespace: true },
      function () {
        this.route("index", { path: "/" });
        this.route("show", { path: "/:plugin_id" }, function () {
          this.route("settings");
        });
      }
    );

    this.route("admin.whatsNew", {
      path: "/whats-new",
      resetNamespace: true,
    });

    this.route(
      "adminSection",
      { path: "/section", resetNamespace: true },
      function () {
        this.route("account");
      }
    );

    this.route(
      "adminSearch",
      { path: "/search", resetNamespace: true },
      function () {
        this.route("index", { path: "/" });
      }
    );

    this.route("adminMenu", { path: "/menu", resetNamespace: true });
    this.route("adminAllSettings", {
      path: "/all-settings",
      resetNamespace: true,
    });
    this.route("adminExplore", { path: "/explore", resetNamespace: true });
    this.route("adminHistory", { path: "/history", resetNamespace: true });
    this.route("adminRecentChanges", {
      path: "/recent-changes",
      resetNamespace: true,
    });
    this.route("adminDashboard", { path: "/dashboard", resetNamespace: true });

    this.route(
      "adminFeatures",
      { path: "/features", resetNamespace: true },
      function () {
        this.route("section", { path: "/:section_id" });
        this.route("item", { path: "/:section_id/:item_id" }, function () {
          this.route("tab", { path: "/:tab_id" });
        });
      }
    );

    // Detail pages under a feature tab, while the new admin navigation is on
    // (U1). Today's routes for them stay; see lib/admin-detail-routes.
    this.route("adminFormTemplateNew", {
      path: "/features/community/composer/form-templates/new",
      resetNamespace: true,
    });
    this.route("adminFormTemplateEdit", {
      path: "/features/community/composer/form-templates/:id",
      resetNamespace: true,
    });
    this.route("adminFormTemplateTranslations", {
      path: "/features/community/composer/form-templates/:id/translations",
      resetNamespace: true,
    });
    this.route("adminUserFieldNew", {
      path: "/features/members/user-fields/user-fields/new",
      resetNamespace: true,
    });
    this.route("adminUserFieldEdit", {
      path: "/features/members/user-fields/user-fields/:id/edit",
      resetNamespace: true,
    });
    this.route("adminPermalinkNew", {
      path: "/features/site/tracking-and-seo/permalinks/new",
      resetNamespace: true,
    });
    this.route("adminPermalink", {
      path: "/features/site/tracking-and-seo/permalinks/:permalink_id",
      resetNamespace: true,
    });
    this.route("adminFlagNew", {
      path: "/features/moderation/moderation/flags/new",
      resetNamespace: true,
    });
    this.route("adminFlag", {
      path: "/features/moderation/moderation/flags/:flag_id",
      resetNamespace: true,
    });
    this.route("adminBadge", {
      path: "/features/members/badges/badges/:badge_id",
      resetNamespace: true,
    });
    this.route("adminBadgeAward", {
      path: "/features/members/badges/badges/:badge_id/award",
      resetNamespace: true,
    });
    this.route("adminApiKeyNew", {
      path: "/features/developers/api-keys/api-keys/new",
      resetNamespace: true,
    });
    this.route("adminApiKey", {
      path: "/features/developers/api-keys/api-keys/:api_key_id",
      resetNamespace: true,
    });
    this.route("adminEmbeddingHostNew", {
      path: "/features/developers/embed-on-your-site/hosts/new",
      resetNamespace: true,
    });
    this.route("adminEmbeddingHost", {
      path: "/features/developers/embed-on-your-site/hosts/:id",
      resetNamespace: true,
    });
    this.route("adminWebHookNew", {
      path: "/features/developers/webhooks/settings/new",
      resetNamespace: true,
    });
    this.route("adminWebHook", {
      path: "/features/developers/webhooks/settings/:web_hook_id",
      resetNamespace: true,
    });
    this.route("adminWebHookEdit", {
      path: "/features/developers/webhooks/settings/:web_hook_id/edit",
      resetNamespace: true,
    });
    this.route("adminEmojiNew", {
      path: "/features/community/emoji-and-reactions/emoji/new",
      resetNamespace: true,
    });
    this.route("adminEmojiImport", {
      path: "/features/community/emoji-and-reactions/emoji/import",
      resetNamespace: true,
    });
    this.route("adminEmailTemplateEdit", {
      path: "/features/site/email-settings/templates/:id",
      resetNamespace: true,
    });
    this.route("adminColorPalette", {
      path: "/features/appearance/branding/color-palettes/:palette_id",
      resetNamespace: true,
    });
    this.route("adminSiteTextEdit", {
      path: "/features/site/localization/site-texts/:id",
      resetNamespace: true,
    });
    this.route("adminBotNew", {
      path: "/features/members/users/all-users/bots/new",
      resetNamespace: true,
    });
    this.route("adminUserPage", {
      path: "/features/members/users/all-users/:user_id/:username",
      resetNamespace: true,
    });
    this.route("adminUserTl3Requirements", {
      path: "/features/members/users/all-users/:user_id/:username/tl3_requirements",
      resetNamespace: true,
    });
    this.route("adminUserBadges", {
      path: "/features/members/users/all-users/:user_id/:username/badges",
      resetNamespace: true,
    });
    this.route("adminMcpAccessNew", {
      path: "/features/developers/mcp-server/access/new",
      resetNamespace: true,
    });
    this.route("adminMcpAccessEdit", {
      path: "/features/developers/mcp-server/access/:group_id/edit",
      resetNamespace: true,
    });
    this.route("adminMcpClientNew", {
      path: "/features/developers/mcp-server/oauth-clients/new",
      resetNamespace: true,
    });
    this.route("adminMcpClient", {
      path: "/features/developers/mcp-server/oauth-clients/:id",
      resetNamespace: true,
    });
    this.route("adminMcpClientEdit", {
      path: "/features/developers/mcp-server/oauth-clients/:id/edit",
      resetNamespace: true,
    });
    this.route("adminReport", {
      path: "/features/analytics/reports/reports/:type",
      resetNamespace: true,
    });
  });

  this.route("newCategory", { path: "/new-category" }, function () {
    this.route("setup");
    this.route("tabs", { path: "/:tab" });
  });

  this.route("editCategory", { path: "/c/*slug/edit" }, function () {
    this.route("tabs", { path: "/:tab" });
  });
}
