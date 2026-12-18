import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import getURL from "discourse/lib/get-url";
import { withPluginApi } from "discourse/lib/plugin-api";
import { i18n } from "discourse-i18n";
import { boardsBoardConfigureUrl, boardsBoardUrl } from "../lib/boards-urls.js";

async function fetchBoardsJson(url, { sessionCache, cacheKey, signal } = {}) {
  if (cacheKey && sessionCache?.has(cacheKey)) {
    return sessionCache.get(cacheKey);
  }

  let request;
  const onAbort = () => request?.abort?.();
  signal?.addEventListener("abort", onAbort, { once: true });

  try {
    request = ajax(url);
    const response = await request;
    if (signal?.aborted || !response) {
      return [];
    }

    const boards = response.boards || [];
    if (cacheKey) {
      sessionCache?.set(cacheKey, boards);
    }
    return boards;
  } catch {
    return [];
  } finally {
    signal?.removeEventListener("abort", onAbort);
  }
}

async function addTopicToColumn({
  board,
  column,
  topic,
  messageBus,
  modal,
  toasts,
  sessionCache,
}) {
  const invalidate = () => sessionCache?.delete(`boardsAvailable:${topic.id}`);

  const createCard = async (constraintFixResult = null) => {
    const data = {
      ...(messageBus?.clientId ? { client_id: messageBus.clientId } : {}),
      card: {
        column_id: column.id,
        topic_id: topic.id,
      },
      ...(constraintFixResult ? { constraint_fix: constraintFixResult } : {}),
    };

    try {
      await ajax(`/boards/api/boards/${board.id}/cards`, {
        type: "POST",
        data,
      });
      invalidate();
      toasts?.success({
        duration: "short",
        data: {
          message: i18n("boards.board.added_topic_to_board", {
            boardName: board.unicode_name || board.name,
            columnName: column.unicode_title || column.title,
          }),
        },
      });
    } catch (error) {
      popupAjaxError(error);
    }
  };

  try {
    const check = await ajax(
      `/boards/api/boards/${board.id}/check-constraint-mismatches`,
      {
        type: "PUT",
        data: {
          topic_id: topic.id,
          target_column_id: column.id,
        },
      }
    );

    if (check?.constraints_need_fixing) {
      const { default: BoardsConstraintFix } =
        await import("../components/modal/boards-constraint-fix.gjs");
      modal.show(BoardsConstraintFix, {
        model: {
          topic,
          board,
          column,
          mismatches: {
            needsTags: (check.tags_needed || []).length > 0,
            needsCategory: (check.categories_needed || []).length > 0,
            boardTagNames: check.tags_needed || [],
            boardCategoryIds: check.categories_needed || [],
          },
          onConfirm: (result) => createCard(result),
        },
      });
      return;
    }

    await createCard();
  } catch (error) {
    popupAjaxError(error);
  }
}

async function removeTopicFromColumn({
  board,
  column,
  topic,
  toasts,
  sessionCache,
}) {
  try {
    await ajax(`/boards/api/boards/${board.id}/cards/${column.topic_card_id}`, {
      type: "DELETE",
    });
    sessionCache?.delete(`boardsAvailable:${topic.id}`);
    toasts?.success({
      duration: "short",
      data: {
        message: i18n("boards.board.removed_topic_from_board", {
          boardName: board.unicode_name || board.name,
          columnName: column.unicode_title || column.title,
        }),
      },
    });
  } catch (error) {
    popupAjaxError(error);
  }
}

export default {
  name: "boards-command-center",

  initialize(owner) {
    withPluginApi((api) => {
      const router = owner.lookup("service:router");
      const messageBus = owner.lookup("service:message-bus");
      const toasts = owner.lookup("service:toasts");

      api.registerCommandCenterProvider({
        id: "boards-actions",
        modes: ["default", "commands"],
        priority: 11,

        getItems(_query, context) {
          if (!context?.siteSettings?.boards_enabled) {
            return [];
          }

          const { currentUser, routeName, topic } = context;
          const groupLabel = i18n("boards.command_center.group");
          const items = [
            {
              id: "boards:all",
              label: i18n("boards.command_center.all_boards"),
              icon: "table-columns",
              url: getURL("/boards"),
              group: "boards",
              groupLabel,
              modes: ["default", "commands"],
              keywords: ["boards", "kanban", "cards"],
              perform: () => router.transitionTo("boards"),
            },
          ];

          if (topic?.id && currentUser?.can_edit_any_boards) {
            items.push({
              id: "boards:add-topic-to-board",
              label: i18n("boards.command_center.add_topic_to_board"),
              icon: "table-columns",
              group: "contextual",
              modes: ["default", "commands"],
              submenuPlaceholder: i18n(
                "boards.command_center.select_board_placeholder"
              ),
              keywords: ["board", "card", "add", "column", "topic"],
              getChildren: async (_subQuery, childContext, signal) => {
                const sessionCache = childContext?.sessionCache;
                const boards = await fetchBoardsJson(
                  `/boards/api/boards/available?topic_id=${topic.id}&allowed_permissions=edit,manage`,
                  {
                    sessionCache,
                    cacheKey: `boardsAvailable:${topic.id}`,
                    signal,
                  }
                );
                if (signal?.aborted) {
                  return [];
                }

                return boards
                  .filter((board) => board?.columns?.length > 0)
                  .map((board) => ({
                    id: `boards:pick-board:${board.id}`,
                    label: board.unicode_name || board.name,
                    subtitle: board.topic_is_member
                      ? i18n("boards.command_center.on_board")
                      : i18n("boards.command_center.board_subtitle"),
                    icon: "table-columns",
                    active: Boolean(board.topic_is_member),
                    keywords: [
                      board.unicode_name,
                      board.name,
                      board.slug,
                    ].filter(Boolean),
                    children: board.columns.map((column) => ({
                      id: `boards:board:${board.id}:column:${column.id}`,
                      label: column.unicode_title || column.title,
                      subtitle: column.topic_is_member
                        ? i18n("boards.command_center.remove_from_column")
                        : i18n("boards.command_center.add_to_column"),
                      icon: column.icon || "table-columns",
                      active: Boolean(column.topic_is_member),
                      keywords: [
                        column.unicode_title,
                        column.title,
                        board.unicode_name,
                      ].filter(Boolean),
                      perform: () =>
                        column.topic_is_member && column.topic_card_id
                          ? removeTopicFromColumn({
                              board,
                              column,
                              topic,
                              toasts,
                              sessionCache,
                            })
                          : addTopicToColumn({
                              board,
                              column,
                              topic,
                              messageBus,
                              modal:
                                context.modal || owner.lookup("service:modal"),
                              toasts,
                              sessionCache,
                            }),
                    })),
                  }));
              },
            });
          }

          if (routeName === "boardsBoard") {
            const board = owner.lookup("controller:boards-board")?.model?.board;
            if (board?.id && board?.can_manage) {
              const configureUrl = getURL(boardsBoardConfigureUrl(board));
              items.push({
                id: `boards:configure:${board.id}`,
                label: i18n("boards.command_center.configure_board"),
                icon: "gear",
                url: configureUrl,
                group: "contextual",
                modes: ["default", "commands"],
                keywords: ["board", "configure", "settings", board.name].filter(
                  Boolean
                ),
                perform: () =>
                  router.transitionTo(
                    "boardsBoardConfigure",
                    board.slug,
                    board.id
                  ),
              });
            }
          }

          return items;
        },
      });

      api.registerCommandCenterProvider({
        id: "boards",
        async: true,
        modes: ["default"],
        priority: 26,

        async getItems(query, context, signal) {
          if (!context?.siteSettings?.boards_enabled) {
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
          if (cleanTerm.length < 1) {
            return [];
          }

          const boards = await fetchBoardsJson("/boards/api/boards.json", {
            sessionCache: context.sessionCache,
            cacheKey: "boards",
            signal,
          });
          if (signal?.aborted) {
            return [];
          }

          const groupLabel = i18n("boards.command_center.group");
          const items = [];

          for (const board of boards) {
            const title = board?.unicode_name || board?.name;
            if (!board?.id || !title || board.archived) {
              continue;
            }

            const item = {
              id: `boards:board:${board.id}`,
              label: title,
              subtitle:
                board.description_excerpt ||
                board.description_raw ||
                i18n("boards.command_center.board_subtitle"),
              icon: "table-columns",
              url: getURL(boardsBoardUrl(board)),
              group: "boards",
              groupLabel,
              modes: ["default"],
              keywords: ["board", title, board.slug].filter(Boolean),
            };

            if (
              !context?.scoreCommandItem ||
              context.scoreCommandItem(item, cleanTerm)
            ) {
              items.push(item);
            }
          }

          return items;
        },
      });
    });
  },
};
