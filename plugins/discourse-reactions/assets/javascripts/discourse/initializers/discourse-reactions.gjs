import { cached } from "@glimmer/tracking";
import { service } from "@ember/service";
import { ajax } from "discourse/lib/ajax";
import { replaceIcon } from "discourse/lib/icon-library";
import { withPluginApi } from "discourse/lib/plugin-api";
import { emojiUrlFor } from "discourse/lib/text";
import { userPath } from "discourse/lib/url";
import { formatUsername } from "discourse/lib/utilities";
import { i18n } from "discourse-i18n";
import { resetCurrentReaction } from "../components/discourse-reactions-actions.gjs";
import ReactionsActionButton from "../components/discourse-reactions-actions-button.gjs";
import ReactionsActionSummary from "../components/discourse-reactions-actions-summary.gjs";

replaceIcon("notification.reaction", "bell");

const REACTION_FIELDS = [
  "reactions",
  "reaction_users_count",
  "current_user_reaction",
  "current_user_used_main_reaction",
];

function findLoadedPost(controller, data) {
  const post = controller.shouldRenderNestedView
    ? controller.nestedController?.postRegistry.get(data.post_number)
    : controller.model?.postStream?.findLoadedPost(data.id);

  return post?.id === data.id ? post : null;
}

async function refetchReactions(post) {
  try {
    const result = await ajax(`/posts/${post.id}.json`);
    REACTION_FIELDS.forEach((field) => (post[field] = result[field]));
  } catch {
    // The post may no longer be visible.
  }
}

function applyReactionsChanged(controller, data, currentUser) {
  const post = findLoadedPost(controller, data);
  if (!post) {
    return;
  }

  // The broadcast counts include everyone, and the actor's own state is per user.
  if (
    currentUser &&
    (currentUser.id === data.acting_user_id ||
      currentUser.ignored_users?.length)
  ) {
    return refetchReactions(post);
  }

  post.reactions = data.reactions;
  post.reaction_users_count = data.reaction_users_count;
}

function initializeDiscourseReactions(api) {
  customizePostMenu(api);

  for (const [section, link] of [
    [
      "activity",
      { name: "activity-reactions", route: "userActivity.reactions" },
    ],
    [
      "notifications",
      {
        name: "notifications-reactions",
        route: "userNotifications.reactionsReceived",
      },
    ],
  ]) {
    api.registerCommandCenterUserLink(section, {
      ...link,
      label: "discourse_reactions.reactions_title",
      icon: "far-face-smile",
      displayed: ({ siteSettings }) => siteSettings.discourse_reactions_enabled,
    });
  }

  api.addKeyboardShortcut(
    "l",
    () => {
      document
        .querySelector(
          ".topic-post.selected .discourse-reactions-reaction-button"
        )
        ?.click();
    },
    {
      context: ".topic-post.selected .discourse-reactions-reaction-button",
    }
  );

  api.addTrackedPostProperties(
    "current_user_used_main_reaction",
    "reaction_users_count",
    "current_user_reaction",
    "reactions"
  );

  api.registerCustomPostMessageCallback(
    "reactions_changed",
    (controller, data) =>
      applyReactionsChanged(controller, data, api.getCurrentUser())
  );

  api.modifyClass(
    "component:emoji-value-list",
    (SuperClass) =>
      class extends SuperClass {
        @service siteSettings;

        @cached
        get collection() {
          const result = super.collection;

          if (
            this.args.settingName === "discourse_reactions_enabled_reactions"
          ) {
            const hasDefaultValue = this.args.values.includes(
              this.siteSettings.discourse_reactions_reaction_for_like
            );

            if (!hasDefaultValue) {
              result.unshift({
                emojiUrl: emojiUrlFor(
                  this.siteSettings.discourse_reactions_reaction_for_like
                ),
                isEditable: false,
                isEditing: false,
                value: this.siteSettings.discourse_reactions_reaction_for_like,
              });
            } else {
              const mainEmoji = result.find(
                (item) =>
                  item.value ===
                  this.siteSettings.discourse_reactions_reaction_for_like
              );

              if (mainEmoji) {
                mainEmoji.isEditable = false;
              }
            }
          }

          return result;
        }
      },
    // It's an admin component so it's not always present
    { ignoreMissing: true }
  );

  api.replaceIcon("notification.reaction", "discourse-emojis");

  if (api.registerNotificationTypeRenderer) {
    api.registerNotificationTypeRenderer("reaction", (NotificationTypeBase) => {
      return class extends NotificationTypeBase {
        get linkTitle() {
          return i18n("notifications.titles.reaction");
        }

        get linkHref() {
          const superHref = super.linkHref;
          if (superHref) {
            return superHref;
          }
          let activityName = "reactions-received";

          // All collapsed notifications were "likes"
          if (this.notification.data.reaction_icon) {
            activityName = "likes-received";
          }
          return userPath(
            `${this.currentUser.username}/notifications/${activityName}?acting_username=${this.notification.data.display_username}&include_likes=true`
          );
        }

        get icon() {
          return (
            this.notification.data.reaction_icon ||
            `notification.${this.notificationName}`
          );
        }

        get label() {
          const count = this.notification.data.count;
          const nameOrUsername = this.siteSettings.prioritize_full_name_in_ux
            ? this.notification.data.display_name || this.username
            : this.username;

          if (!count || count === 1 || !this.notification.data.username2) {
            return nameOrUsername;
          }
          if (count > 2) {
            return i18n("notifications.reaction_multiple_users", {
              username: nameOrUsername,
              count: count - 1,
            });
          } else {
            const nameOrUsername2 = this.siteSettings.prioritize_full_name_in_ux
              ? this.notification.data.name2 ||
                formatUsername(this.notification.data.username2)
              : formatUsername(this.notification.data.username2);
            return i18n("notifications.reaction_2_users", {
              username: nameOrUsername,
              username2: nameOrUsername2,
            });
          }
        }

        get labelClasses() {
          if (this.notification.data.username2) {
            if (this.notification.data.count > 2) {
              return ["multi-user"];
            } else {
              return ["double-user"];
            }
          }
        }

        get description() {
          if (
            this.notification.data.count > 1 &&
            !this.notification.data.username2
          ) {
            return i18n("notifications.reaction_1_user_multiple_posts", {
              count: this.notification.data.count,
            });
          }
          return super.description;
        }
      };
    });
  }
}

function customizePostMenu(api) {
  api.registerValueTransformer(
    "post-menu-buttons",
    ({ value: dag, context: { buttonKeys } }) => {
      dag.replace(buttonKeys.LIKE, ReactionsActionButton);
      dag.add("discourse-reactions-actions", ReactionsActionSummary, {
        before: buttonKeys.REPLIES,
      });
    }
  );
}

export default {
  name: "discourse-reactions",

  initialize(container) {
    const siteSettings = container.lookup("service:site-settings");

    if (siteSettings.discourse_reactions_enabled) {
      withPluginApi(initializeDiscourseReactions);
    }
  },

  teardown() {
    resetCurrentReaction();
  },
};
