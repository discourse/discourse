import { ajax } from "discourse/lib/ajax";
import getURL from "discourse/lib/get-url";
import { withPluginApi } from "discourse/lib/plugin-api";
import { i18n } from "discourse-i18n";

export default {
  name: "discourse-data-explorer-command-center",

  initialize(owner) {
    withPluginApi((api) => {
      api.registerCommandCenterProvider({
        id: "data-explorer-actions",
        modes: ["default", "commands", "admin"],
        priority: 12,

        getItems(_query, context) {
          if (!context?.siteSettings?.data_explorer_enabled) {
            return [];
          }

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
          if (
            !context?.siteSettings?.data_explorer_enabled ||
            !context?.currentUser?.admin
          ) {
            return [];
          }

          const trimmed = (query || "").trim();
          if (
            !trimmed ||
            trimmed.startsWith("#") ||
            trimmed.startsWith("@") ||
            trimmed.startsWith(">")
          ) {
            return [];
          }

          const cleanTerm = trimmed.replace(/^[#@>]\s*/, "");
          const minLength = context.scope === "admin" ? 1 : 2;
          if (cleanTerm.length < minLength) {
            return [];
          }

          let request;
          const onAbort = () => request?.abort?.();
          signal?.addEventListener("abort", onAbort, { once: true });

          let response;
          try {
            request = ajax("/api/data-explorer/queries", {
              headers: { Accept: "application/vnd.api+json" },
              data: {
                "filter[search]": cleanTerm,
                "page[size]": 8,
              },
            });
            response = await request;
          } catch {
            return [];
          } finally {
            signal?.removeEventListener("abort", onAbort);
          }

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

      api.registerValueTransformer(
        "command-center-entity-actions",
        ({ value, context }) => {
          if (!context?.context?.siteSettings?.data_explorer_enabled) {
            return value;
          }

          const { type, entity } = context;
          if (
            type === "group" &&
            entity?.name &&
            entity?.has_visible_data_explorer_queries
          ) {
            return [
              ...value,
              {
                id: `data-explorer:group-reports:${entity.name}`,
                label: i18n("explorer.command_center.view_group_reports"),
                icon: "chart-line",
                url: getURL(`/g/${encodeURIComponent(entity.name)}/reports`),
                keywords: [
                  "reports",
                  "data explorer",
                  "queries",
                  entity.name,
                  entity.fullName,
                ].filter(Boolean),
              },
            ];
          }

          return value;
        }
      );
    });
  },
};
