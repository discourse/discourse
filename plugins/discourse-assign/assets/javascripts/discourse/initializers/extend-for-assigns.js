import { getOwner } from "@ember/owner";
import { trustHTML } from "@ember/template";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { avatarUrl } from "discourse/lib/avatar-utils";
import getURL from "discourse/lib/get-url";
import { iconHTML } from "discourse/lib/icon-library";
import { withPluginApi } from "discourse/lib/plugin-api";
import { registerTopicFooterDropdown } from "discourse/lib/register-topic-footer-dropdown";
import { escapeExpression } from "discourse/lib/utilities";
import { renderAvatar } from "discourse/ui-kit/helpers/d-user-avatar";
import { i18n } from "discourse-i18n";
import AssignButton from "../components/assign-button.gjs";
import BulkActionsAssignUser from "../components/bulk-actions/bulk-assign-user.gjs";
import EditTopicAssignments from "../components/modal/edit-topic-assignments.gjs";
import PostAssignmentsDisplay from "../components/post-assignments-display.gjs";
import TopicLevelAssignMenu from "../components/topic-level-assign-menu.js";
import {
  assignedToGroupPath,
  assignedToPostPath,
  assignedToUserPath,
} from "../lib/url.js";
import { extendTopicModel } from "../models/topic.js";

async function fetchAssignData(url, data, signal) {
  let request;
  const onAbort = () => request?.abort?.();
  signal?.addEventListener("abort", onAbort, { once: true });

  try {
    request = ajax(url, { data });
    const response = await request;
    return signal?.aborted ? null : response;
  } catch {
    return null;
  } finally {
    signal?.removeEventListener("abort", onAbort);
  }
}

async function assignUserToTopic(taskActions, topic, user) {
  if (topic.assigned_to_user?.username === user.username) {
    return;
  }

  try {
    await taskActions.putAssignment({
      username: user.username,
      targetId: topic.id,
      targetType: "Topic",
      note: topic.assignment_note,
      status: topic.assignment_status,
    });
    topic.assigned_to_user = user;
    topic.assigned_to_group = null;
  } catch (error) {
    popupAjaxError(error);
  }
}

const DEPENDENT_KEYS = [
  "topic.assigned_to_user",
  "topic.assigned_to_group",
  "topic.can_assign",
  "currentUser.can_assign",
  "topic.assigned_to_user.username",
  "topic.assigned_to_user.name",
];

function defaultTitle(topic) {
  const username =
    topic.assigned_to_user?.username || topic.assigned_to_group?.name;

  if (username) {
    return i18n("discourse_assign.unassign.help", { username });
  } else {
    return i18n("discourse_assign.assign.help");
  }
}

function canAssignTopic(context) {
  return context.topic?.can_assign ?? context.currentUser?.can_assign;
}

function registerTopicFooterButtons(api) {
  registerTopicFooterDropdown(TopicLevelAssignMenu);

  api.registerTopicFooterButton({
    id: "assign",
    icon() {
      return this.topic.isAssigned()
        ? this.site.mobileView
          ? "user-xmark"
          : null
        : "user-plus";
    },
    priority: 250,
    translatedTitle() {
      return defaultTitle(this.topic);
    },
    translatedAriaLabel() {
      return defaultTitle(this.topic);
    },
    translatedLabel() {
      return i18n("discourse_assign.assign.title");
    },
    async action() {
      if (!canAssignTopic(this)) {
        return;
      }

      const taskActions = getOwner(this).lookup("service:task-actions");
      const modal = getOwner(this).lookup("service:modal");

      if (this.topic.isAssigned()) {
        this.topic.assigned_to_user = null;
        this.topic.assigned_to_group = null;

        await taskActions.unassign(this.topic.id, "Topic");
      } else {
        await modal.show(EditTopicAssignments, {
          model: {
            topic: this.topic,
          },
        });
      }
    },
    dropdown() {
      return this.site.mobileView;
    },
    classNames: ["assign"],
    dependentKeys: DEPENDENT_KEYS,
    displayed() {
      return (
        canAssignTopic(this) &&
        !this.topic.isAssigned() &&
        !this.topic.hasAssignedPosts()
      );
    },
  });

  api.registerTopicFooterButton({
    id: "unassign-mobile-header",
    translatedTitle() {
      return defaultTitle(this.topic);
    },
    translatedAriaLabel() {
      return defaultTitle(this.topic);
    },
    translatedLabel() {
      const user = this.topic.assigned_to_user;
      const group = this.topic.assigned_to_group;
      const label = i18n("discourse_assign.assigned_to");

      if (user) {
        return trustHTML(
          `<span class="unassign-label"><span class="text">${label}&nbsp;</span><span class="username">${escapeExpression(
            user.username
          )}</span></span>&nbsp;${renderAvatar(user, {
            imageSize: "small",
            ignoreTitle: true,
          })}`
        );
      } else if (group) {
        return trustHTML(
          `<span class="unassign-label">${label}</span> @${escapeExpression(group.name)}`
        );
      }
    },
    dropdown() {
      return canAssignTopic(this) && this.topic.isAssigned();
    },
    classNames: ["assign"],
    dependentKeys: DEPENDENT_KEYS,
    displayed() {
      // only display the button in the mobile view
      return canAssignTopic(this) && this.site.mobileView;
    },
  });

  api.registerTopicFooterButton({
    id: "unassign-mobile",
    icon() {
      return "user-xmark";
    },
    translatedTitle() {
      return defaultTitle(this.topic);
    },
    translatedAriaLabel() {
      return defaultTitle(this.topic);
    },
    translatedLabel() {
      const label = i18n("discourse_assign.unassign.title");

      return trustHTML(
        `<span class="unassign-label"><span class="text">${label}</span></span>`
      );
    },
    action() {
      if (!canAssignTopic(this)) {
        return;
      }

      const taskActions = getOwner(this).lookup("service:task-actions");

      this.topic.assigned_to_user = null;
      this.topic.assigned_to_group = null;
      taskActions.unassign(this.topic.id);
    },
    dropdown() {
      return canAssignTopic(this) && this.topic.isAssigned();
    },
    classNames: ["assign"],
    dependentKeys: DEPENDENT_KEYS,
    displayed() {
      // only display the button in the mobile view
      return (
        canAssignTopic(this) && this.site.mobileView && this.topic.isAssigned()
      );
    },
  });

  api.registerTopicFooterButton({
    id: "reassign-self-mobile",
    icon() {
      return "user-plus";
    },
    translatedTitle() {
      return i18n("discourse_assign.reassign.to_self_help");
    },
    translatedAriaLabel() {
      return i18n("discourse_assign.reassign.to_self_help");
    },
    translatedLabel() {
      const label = i18n("discourse_assign.reassign.to_self");

      return trustHTML(
        `<span class="unassign-label"><span class="text">${label}</span></span>`
      );
    },
    async action() {
      if (!canAssignTopic(this)) {
        return;
      }

      const taskActions = getOwner(this).lookup("service:task-actions");

      this.topic.assigned_to_user = null;
      this.topic.assigned_to_group = null;

      await taskActions.reassignUserToTopic(this.currentUser, this.topic);
    },
    dropdown() {
      return canAssignTopic(this) && this.topic.isAssigned();
    },
    classNames: ["assign"],
    dependentKeys: DEPENDENT_KEYS,
    displayed() {
      return (
        // only display the button in the mobile view
        this.site.mobileView &&
        canAssignTopic(this) &&
        this.topic.isAssigned() &&
        this.topic.assigned_to_user?.username !== this.currentUser.username
      );
    },
  });

  api.registerTopicFooterButton({
    id: "reassign-mobile",
    icon() {
      return "group-plus";
    },
    translatedTitle() {
      return i18n("discourse_assign.reassign.help");
    },
    translatedAriaLabel() {
      return i18n("discourse_assign.reassign.help");
    },
    translatedLabel() {
      const label = i18n("discourse_assign.reassign.title_w_ellipsis");

      return trustHTML(
        `<span class="unassign-label"><span class="text">${label}</span></span>`
      );
    },
    async action() {
      if (!canAssignTopic(this)) {
        return;
      }

      const taskActions = getOwner(this).lookup("service:task-actions");

      await taskActions.showAssignModal(this.topic, {
        targetType: "Topic",
        isAssigned: this.topic.isAssigned(),
      });
    },
    dropdown() {
      return canAssignTopic(this) && this.topic.isAssigned();
    },
    classNames: ["assign"],
    dependentKeys: DEPENDENT_KEYS,
    displayed() {
      // only display the button in the mobile view
      return canAssignTopic(this) && this.site.mobileView;
    },
  });
}

function initialize(api) {
  const siteSettings = api.container.lookup("service:site-settings");
  const currentUser = api.getCurrentUser();
  const canAssignGlobally = currentUser?.can_assign_globally;

  if (siteSettings.assigns_public || canAssignGlobally) {
    api.addNavigationBarItem({
      name: "unassigned",
      customFilter: (category) => {
        return category?.custom_fields?.enable_unassigned_filter === "true";
      },
      customHref: (category) => {
        if (category) {
          return getURL(category.url) + "/l/latest?status=open&assigned=nobody";
        }
      },
      forceActive: (category, args) => {
        const queryParams = args.currentRouteQueryParams;

        return (
          queryParams &&
          Object.keys(queryParams).length === 2 &&
          queryParams["assigned"] === "nobody" &&
          queryParams["status"] === "open"
        );
      },
      before: "top",
    });
  }

  if (currentUser?.can_assign) {
    customizePostMenu(api);
  }

  api.addAdvancedSearchOptions(
    canAssignGlobally
      ? {
          inOptionsForUsers: [
            {
              name: i18n("search.advanced.in.assigned"),
              value: "assigned",
            },
            {
              name: i18n("search.advanced.in.unassigned"),
              value: "unassigned",
            },
          ],
        }
      : {}
  );

  api.addModelGetter("bookmark", "assignedToUserPath", function () {
    return assignedToUserPath(this.assigned_to_user);
  });
  api.addModelGetter("bookmark", "assignedToGroupPath", function () {
    return assignedToGroupPath(this.assigned_to_group);
  });

  api.modifyClass(
    "component:topic-notifications-button",
    (Superclass) =>
      class extends Superclass {
        get reasonText() {
          if (
            this.currentUser.never_auto_track_topics &&
            this.args.topic.get("assigned_to_user.username") ===
              this.currentUser.username
          ) {
            return i18n("notification_reason.user");
          }

          return super.reasonText;
        }
      }
  );

  api.addDiscoveryQueryParam("assigned", { replace: true, refreshModel: true });

  api.addTagsHtmlCallback((topic, params = {}) => {
    const [assignedToUser, assignedToGroup, topicNote] = Object.values(
      topic.getProperties(
        "assigned_to_user",
        "assigned_to_group",
        "assignment_note"
      )
    );

    const topicAssignee = {
      assignee: assignedToUser || assignedToGroup,
      note: topicNote,
    };

    let assignedToIndirectly;
    if (topic.indirectly_assigned_to) {
      assignedToIndirectly = Object.entries(topic.indirectly_assigned_to).map(
        ([key, value]) => {
          value.assigned_to.assignedToPostId = key;
          return value;
        }
      );
    } else {
      assignedToIndirectly = [];
    }
    const assignedTo = []
      .concat(
        topicAssignee,
        assignedToIndirectly.map((assigned) => ({
          assignee: assigned.assigned_to,
          note: assigned.assignment_note,
        }))
      )
      .filter(({ assignee }) => assignee);

    const createTagHtml = ({ assignee, note }) => {
      let assignedPath;
      if (assignee.assignedToPostId) {
        assignedPath = assignedToPostPath(assignee.assignedToPostId);
      } else if (assignee.username) {
        assignedPath = assignedToUserPath(assignee);
      } else {
        assignedPath = assignedToGroupPath(assignee);
      }

      const icon = iconHTML(assignee.username ? "user-plus" : "group-plus");
      const showNameInUx = siteSettings.prioritize_full_name_in_ux;
      const name =
        showNameInUx || !assignee.username
          ? assignee.name || assignee.username
          : assignee.username;

      const tagName = params.tagName || "a";
      const href =
        tagName === "a" ? `href="${assignedPath}" data-auto-route="true"` : "";

      return `<${tagName} class="assigned-to discourse-tag simple" ${href}>${icon}<span title="${escapeExpression(
        note
      )}">${escapeExpression(name)}</span></${tagName}>`;
    };

    return assignedTo.map((assignment) => createTagHtml(assignment));
  });

  api.addModelSaveProperty("group", "assignable_level");

  api.modifyClass(
    "controller:topic",
    (Superclass) =>
      class extends Superclass {
        subscribe() {
          super.subscribe(...arguments);

          this.messageBus.subscribe("/staff/topic-assignment", (data) => {
            const topic = this.model;
            const topicId = topic.id;

            if (data.topic_id === topicId) {
              let post;
              if (data.post_id) {
                post = topic.postStream.posts.find(
                  (p) => p.id === data.post_id
                );
              }
              const target = post || topic;

              target.assignment_note = data.assignment_note;
              target.assignment_status = data.assignment_status;
              if (data.assigned_type === "User") {
                target.assigned_to_user_id =
                  data.type === "assigned" ? data.assigned_to.id : null;
                target.assigned_to_user = data.assigned_to;
              }
              if (data.assigned_type === "Group") {
                target.assigned_to_group_id =
                  data.type === "assigned" ? data.assigned_to.id : null;
                target.assigned_to_group = data.assigned_to;
              }

              if (data.post_id) {
                topic.indirectly_assigned_to ||= {};
                if (data.type === "assigned") {
                  topic.indirectly_assigned_to[data.post_id] ||= {};
                  topic.indirectly_assigned_to[data.post_id].assigned_to =
                    data.assigned_to;
                } else if (data.type === "unassigned") {
                  delete topic.indirectly_assigned_to[data.post_id];
                }
              }
            }
            // force the components tracking `topic.indirectly_assigned_to` to update
            // eslint-disable-next-line no-self-assign
            topic.indirectly_assigned_to = topic.indirectly_assigned_to;

            this.appEvents.trigger("header:update-topic", topic);
          });
        }

        unsubscribe() {
          super.unsubscribe(...arguments);

          if (!this.model?.id) {
            return;
          }

          this.messageBus.unsubscribe("/staff/topic-assignment");
        }
      }
  );

  customizePost(api, siteSettings);

  api.replaceIcon("notification.assigned", "user-plus");

  api.replaceIcon(
    "notification.discourse_assign.assign_group_notification",
    "group-plus"
  );

  api.addSaveableCustomFields("notifications");

  api.addKeyboardShortcut("g a", "", { path: "/my/activity/assigned" });
}

function customizePost(api, siteSettings) {
  api.addTrackedPostProperties(
    "assigned_to_group",
    "assigned_to_group_id",
    "assigned_to_user",
    "assigned_to_user_id",
    "assignment_note",
    "assignment_status",
    "can_assign"
  );

  api.registerValueTransformer("post-can-edit", ({ value, context }) =>
    isAssignSmallAction(context.post.action_code) ? true : value
  );

  api.registerValueTransformer("post-is-small-action", ({ value, context }) =>
    isAssignSmallAction(context.post.action_code) ? true : value
  );

  api.renderAfterWrapperOutlet(
    "post-content-cooked-html",
    PostAssignmentsDisplay
  );

  api.addPostSmallActionClassesCallback((post) => {
    const actionCode = post.action_code;

    if (actionCode.includes("assigned") && !siteSettings.assigns_public) {
      return ["private-assign"];
    }
  });

  api.addPostSmallActionIcon("assigned", "user-plus");
  api.addPostSmallActionIcon("assigned_to_post", "user-plus");
  api.addPostSmallActionIcon("assigned_group", "group-plus");
  api.addPostSmallActionIcon("assigned_group_to_post", "group-plus");
  api.addPostSmallActionIcon("unassigned", "user-xmark");
  api.addPostSmallActionIcon("unassigned_group", "group-times");
  api.addPostSmallActionIcon("unassigned_from_post", "user-xmark");
  api.addPostSmallActionIcon("unassigned_group_from_post", "group-times");
  api.addPostSmallActionIcon("reassigned", "user-plus");
  api.addPostSmallActionIcon("reassigned_group", "group-plus");
}

function isAssignSmallAction(actionCode) {
  return [
    "assigned",
    "unassigned",
    "reassigned",
    "assigned_group",
    "unassigned_group",
    "reassigned_group",
    "assigned_to_post",
    "assigned_group_to_post",
    "unassigned_from_post",
    "unassigned_group_from_post",
    "details_change",
    "note_change",
    "status_change",
  ].includes(actionCode);
}

function customizePostMenu(api) {
  api.registerValueTransformer(
    "post-menu-buttons",
    ({
      value: dag,
      context: {
        post,
        state,
        firstButtonKey,
        lastHiddenButtonKey,
        secondLastHiddenButtonKey,
      },
    }) => {
      dag.add(
        "assign",
        AssignButton,
        post.assigned_to_user?.id === state.currentUser.id
          ? {
              before: firstButtonKey,
            }
          : {
              before: lastHiddenButtonKey,
              after: secondLastHiddenButtonKey,
            }
      );
    }
  );
}

const REGEXP_USERNAME_PREFIX = /^(assigned:)/gi;

export default {
  name: "extend-for-assign",

  initialize(container) {
    const siteSettings = container.lookup("service:site-settings");
    if (!siteSettings.assign_enabled) {
      return;
    }

    withPluginApi((api) => {
      api.registerCommandCenterUserLink("activity", {
        name: "activity-assigned",
        route: "userActivity.assigned",
        label: "discourse_assign.assigned",
        icon: "user-plus",
        displayed: ({ currentUser }) => currentUser?.can_assign_globally,
      });

      const currentUser = container.lookup("service:current-user");
      if (currentUser?.can_assign_globally) {
        api.modifyClass(
          "component:search-advanced-options",
          (Superclass) =>
            class extends Superclass {
              didReceiveAttrs() {
                super.didReceiveAttrs(...arguments);
                this.setSearchedTermValue(
                  "searchedTerms.assigned",
                  REGEXP_USERNAME_PREFIX
                );
              }

              updateSearchTermForAssignedUsername() {
                const match = this.filterBlocks(REGEXP_USERNAME_PREFIX);
                const userFilter = this.searchedTerms?.assigned;
                let searchTerm = this.searchTerm || "";
                let keyword = "assigned";

                if (userFilter?.length !== 0) {
                  if (match.length !== 0) {
                    searchTerm = searchTerm.replace(
                      match[0],
                      `${keyword}:${userFilter}`
                    );
                  } else {
                    searchTerm += ` ${keyword}:${userFilter}`;
                  }

                  this._updateSearchTerm(searchTerm);
                } else if (match.length !== 0) {
                  searchTerm = searchTerm.replace(match[0], "");
                  this._updateSearchTerm(searchTerm);
                }
              }
            }
        );
      }

      extendTopicModel(api);
      initialize(api);
      registerTopicFooterButtons(api);

      api.addSearchSuggestion("in:assigned");
      api.addSearchSuggestion("in:unassigned");

      api.addGroupPostSmallActionCode("assigned_group");
      api.addGroupPostSmallActionCode("reassigned_group");
      api.addGroupPostSmallActionCode("unassigned_group");
      api.addGroupPostSmallActionCode("assigned_group_to_post");
      api.addGroupPostSmallActionCode("unassigned_group_from_post");

      api.addUserSearchOption("assignableGroups");

      api.addSaveableUserOption("notification_level_when_assigned", {
        page: "tracking",
      });

      api.addSaveableUserOption("email_level_when_assigned", {
        page: "emails",
      });

      api.addBulkActionButton({
        id: "assign-topics",
        label: "topics.bulk.assign",
        icon: "user-plus",
        class: "assign-topics",
        description: "topics.bulk.assign_description",
        confirmButtonTranslationKey: "topics.bulk.confirm_assign_topics",
        action({ setComponent, performAndRefresh }) {
          setComponent(BulkActionsAssignUser, { onPerform: performAndRefresh });
        },
        actionType: "setComponent",
      });

      api.addBulkActionButton({
        id: "unassign-topics",
        label: "topics.bulk.unassign",
        icon: "user-xmark",
        class: "unassign-topics",
        description: "topics.bulk.unassign_description",
        confirmButtonTranslationKey: "topics.bulk.confirm_unassign_topics",
        action({ performAndRefresh }) {
          performAndRefresh({ type: "unassign" });
        },
        actionType: "performAndRefresh",
      });

      const taskActions = container.lookup("service:task-actions");

      api.registerCommandCenterProvider({
        id: "discourse-assign-topic",
        modes: ["default", "commands"],
        priority: 11,

        getItems(_query, context) {
          const topic = context?.topic;
          if (!topic?.id || !canAssignTopic(context)) {
            return [];
          }

          const activeUser =
            context?.currentUser || container.lookup("service:current-user");
          const items = [
            {
              id: "discourse-assign:assign-to",
              label: i18n("discourse_assign.command_center.assign_to"),
              icon: "user-plus",
              group: "contextual",
              modes: ["default", "commands"],
              submenuPlaceholder: i18n(
                "discourse_assign.command_center.assign_to_placeholder"
              ),
              keywords: ["assign", "delegate", "user", "group", "topic"],
              getChildren: async (query, _childContext, signal) => {
                const term = (query || "").trim();
                const response = await fetchAssignData(
                  term ? "/assign/search" : "/assign/suggestions",
                  {
                    target_id: topic.id,
                    target_type: "Topic",
                    ...(term ? { term } : {}),
                  },
                  signal
                );
                if (signal?.aborted || !response) {
                  return [];
                }

                const candidates = [];
                const users = term
                  ? response.users || []
                  : response.suggestions || [];

                for (const candidate of users) {
                  if (!candidate?.username) {
                    continue;
                  }

                  const imageUrl = candidate.avatar_template
                    ? avatarUrl(candidate.avatar_template, "tiny")
                    : null;

                  candidates.push({
                    id: `discourse-assign:assign-user:${candidate.username}`,
                    label: `@${candidate.username}`,
                    subtitle: candidate.name || undefined,
                    icon: "user-plus",
                    ...(imageUrl
                      ? { prefixType: "image", prefixValue: imageUrl }
                      : {}),
                    active:
                      topic.assigned_to_user?.username === candidate.username,
                    matchAll: true,
                    preserveOrder: true,
                    keywords: [candidate.username, candidate.name].filter(
                      Boolean
                    ),
                    perform: () =>
                      assignUserToTopic(taskActions, topic, candidate),
                  });
                }

                for (const group of response.groups || []) {
                  if (!group?.name) {
                    continue;
                  }

                  candidates.push({
                    id: `discourse-assign:assign-group:${group.name}`,
                    label: group.name,
                    subtitle:
                      group.full_name ||
                      i18n("discourse_assign.command_center.group_subtitle"),
                    icon: "users",
                    active: topic.assigned_to_group?.name === group.name,
                    matchAll: true,
                    preserveOrder: true,
                    keywords: [group.name, group.full_name, "group"].filter(
                      Boolean
                    ),
                    perform: async () => {
                      if (topic.assigned_to_group?.name === group.name) {
                        return;
                      }

                      try {
                        await taskActions.putAssignment({
                          group_name: group.name,
                          targetId: topic.id,
                          targetType: "Topic",
                          note: topic.assignment_note,
                          status: topic.assignment_status,
                        });
                        topic.assigned_to_user = null;
                        topic.assigned_to_group = group;
                      } catch (error) {
                        popupAjaxError(error);
                      }
                    },
                  });
                }

                return candidates;
              },
            },
          ];

          if (
            activeUser &&
            topic.assigned_to_user?.username !== activeUser.username
          ) {
            items.push({
              id: "discourse-assign:assign-to-me",
              label: i18n("discourse_assign.command_center.assign_to_me"),
              icon: "user-plus",
              group: "contextual",
              modes: ["default", "commands"],
              keywords: ["assign", "me", "self", "claim", "topic"],
              perform: () => assignUserToTopic(taskActions, topic, activeUser),
            });
          }

          if (topic.assigned_to_user || topic.assigned_to_group) {
            items.push({
              id: "discourse-assign:unassign",
              label: i18n("discourse_assign.command_center.unassign"),
              icon: "user-xmark",
              group: "contextual",
              modes: ["default", "commands"],
              keywords: ["unassign", "remove", "clear", "assignee", "topic"],
              perform: async () => {
                try {
                  await taskActions.unassign(topic.id, "Topic");
                  topic.assigned_to_user = null;
                  topic.assigned_to_group = null;
                } catch (error) {
                  popupAjaxError(error);
                }
              },
            });
          }

          return items;
        },
      });

      api.registerValueTransformer(
        "command-center-entity-actions",
        ({ value, context }) => {
          const activeUser =
            context.context?.currentUser ||
            container.lookup("service:current-user");
          if (!activeUser?.can_assign_globally) {
            return value;
          }

          const { type, entity } = context;
          if (type === "user" && entity?.username) {
            return [
              ...value,
              {
                id: `discourse-assign:user-assigned:${entity.username}`,
                label: i18n("discourse_assign.command_center.view_assigned"),
                icon: "user-plus",
                url: assignedToUserPath(entity),
                keywords: ["assigned", "tasks", entity.username].filter(
                  Boolean
                ),
              },
            ];
          }

          return value;
        }
      );

      api.registerCommandCenterProvider({
        id: "discourse-assign-group",
        modes: ["default", "commands"],
        priority: 12,

        getItems(_query, context) {
          const activeUser =
            context?.currentUser || container.lookup("service:current-user");
          if (
            !activeUser?.can_assign_globally ||
            !context?.routeName?.startsWith("group.")
          ) {
            return [];
          }

          const group = container.lookup("controller:group")?.model;
          if (
            !group?.name ||
            !group.can_show_assigned_tab ||
            !group.can_see_members
          ) {
            return [];
          }

          return [
            {
              id: `discourse-assign:group-assigned:${group.name}`,
              label: i18n("discourse_assign.command_center.view_assigned"),
              icon: "user-plus",
              url: assignedToGroupPath(group),
              group: "contextual",
              modes: ["default", "commands"],
              keywords: [
                "assigned",
                "tasks",
                "group",
                group.name,
                group.full_name,
              ].filter(Boolean),
            },
          ];
        },
      });
    });
  },
};
