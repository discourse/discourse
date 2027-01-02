import { ajax } from "discourse/lib/ajax";
import getURL from "discourse/lib/get-url";
import { withPluginApi } from "discourse/lib/plugin-api";
import { i18n } from "discourse-i18n";

export default {
  name: "discourse-data-explorer-command-center",

  initialize(owner) {
    if (!owner.lookup("service:site-settings").data_explorer_enabled) {
      return;
    }

    withPluginApi((api) => {
      api.registerCommandCenterProvider({
        id: "data-explorer-actions",
        modes: ["default", "commands", "admin"],
        // After the admin's own pages, which lead its search.
        priority: 26,

        getItems(_query, context) {
          const items = [];

          if (context.currentUser?.admin) {
            items.push({
              id: "data-explorer:new-query",
              label: i18n("explorer.command_center.new_query"),
              icon: "plus",
              url: getURL("/admin/plugins/discourse-data-explorer/queries/new"),
              group: "admin",
              modes: ["default", "commands", "admin"],
              keywords: [
                "data explorer",
                "new",
                "query",
                "sql",
                "report",
                "admin",
              ],
            });
          }

          if (context.routeName?.startsWith("group.")) {
            const group = owner.lookup("controller:group")?.model;
            if (group?.name && group?.has_visible_data_explorer_queries) {
              items.push({
                id: `data-explorer:group-reports:${group.name}`,
                label: i18n("explorer.command_center.view_group_reports"),
                icon: "chart-line",
                url: getURL(`/g/${encodeURIComponent(group.name)}/reports`),
                group: "contextual",
                modes: ["default", "commands"],
                keywords: [
                  "reports",
                  "data explorer",
                  "queries",
                  group.name,
                  group.full_name,
                ].filter(Boolean),
              });
            }
          }

          return items;
        },
      });

      api.registerCommandCenterProvider({
        id: "data-explorer-queries",
        async: true,
        modes: ["default", "admin"],
        priority: 29,

        async getItems(query, context, signal) {
          if (!context.currentUser?.admin) {
            return [];
          }

          const cleanTerm = (query || "").trim();
          const minLength = context.scope === "admin" ? 1 : 2;
          if (cleanTerm.length < minLength || /^[#@>]/.test(cleanTerm)) {
            return [];
          }

          const response = await context.awaitAbortable(
            ajax("/api/data-explorer/queries", {
              headers: { Accept: "application/vnd.api+json" },
              data: {
                "filter[search]": cleanTerm,
                "page[size]": 8,
              },
            }),
            signal
          );
          if (signal?.aborted || !response) {
            return [];
          }

          return (response.data || []).map((entry) => {
            const name = entry.attributes?.name || "";
            const description = entry.attributes?.description;
            return {
              id: `data-explorer:query:${entry.id}`,
              label: name,
              subtitle:
                description || i18n("explorer.command_center.query_subtitle"),
              icon: "chart-line",
              url: getURL(
                `/admin/plugins/discourse-data-explorer/queries/${entry.id}`
              ),
              group: "admin",
              modes: ["default", "admin"],
              matchAll: true,
              keywords: [
                "data explorer",
                "query",
                "sql",
                "report",
                name,
                description,
              ].filter(Boolean),
            };
          });
        },
      });
    });
  },
};
