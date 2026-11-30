import { getOwner } from "@ember/owner";
import { trustHTML } from "@ember/template";
import { iconHTML } from "discourse/lib/icon-library";
import { escapeExpression } from "discourse/lib/utilities";
import { renderAvatar } from "discourse/ui-kit/helpers/d-user-avatar";
import { i18n } from "discourse-i18n";
import EditTopicAssignments from "../components/modal/edit-topic-assignments.gjs";

const DEPENDENT_KEYS = [
  "topic.topic_assignments",
  "topic.assigned_to_user",
  "topic.assigned_to_group",
  "topic.can_assign",
  "currentUser.can_assign",
  "topic.assigned_to_user.username",
];

function canAssignTopic(context) {
  return context.topic?.can_assign ?? context.currentUser?.can_assign;
}

export default {
  id: "reassign",
  dependentKeys: DEPENDENT_KEYS,
  classNames: ["reassign"],

  async action(id) {
    if (!canAssignTopic(this)) {
      return;
    }

    const taskActions = getOwner(this).lookup("service:task-actions");
    const modal = getOwner(this).lookup("service:modal");

    switch (id) {
      case "unassign": {
        this.topic.assigned_to_user = null;
        this.topic.assigned_to_group = null;

        await taskActions.unassign(this.topic.id);
        break;
      }
      case "reassign-self": {
        this.topic.assigned_to_user = null;
        this.topic.assigned_to_group = null;

        await taskActions.reassignUserToTopic(this.currentUser, this.topic);
        break;
      }
      case "reassign": {
        await modal.show(EditTopicAssignments, {
          model: {
            topic: this.topic,
          },
        });
        break;
      }
      default: {
        if (id.startsWith("unassign-assignment-")) {
          await taskActions.removeAssignment(
            id.slice("unassign-assignment-".length),
            this.topic
          );
          break;
        }
        if (id.startsWith("unassign-from-post-")) {
          const postId = extractPostId(id);
          await taskActions.unassign(postId, "Post");

          delete this.topic.indirectly_assigned_to[postId];

          // force the components tracking `topic.indirectly_assigned_to` to update
          // eslint-disable-next-line no-self-assign
          this.topic.indirectly_assigned_to = this.topic.indirectly_assigned_to;
        }
      }
    }
  },

  noneItem() {
    return topicLevelUnassignButton(
      this.topic.uniqueAssignees(),
      this.siteSettings.assign_allow_multiple_topic_assignees ||
        this.topic.topic_assignments?.length > 1
    );
  },

  content() {
    const content = [];

    if (
      this.siteSettings.assign_allow_multiple_topic_assignees ||
      this.topic.topic_assignments?.length > 1
    ) {
      content.push(
        ...this.topic.topic_assignments.map((assignment) => {
          const assignee = assignment.assigned_to;
          const label = i18n(
            "discourse_assign.topic_level_menu.unassign_from_topic",
            {
              username: escapeExpression(assignee.username || assignee.name),
            }
          );
          const icon =
            assignment.assigned_to_type === "User"
              ? avatarHtml(assignee, "small")
              : iconHTML("group-plus");
          return {
            id: `unassign-assignment-${assignment.id}`,
            name: trustHTML(label),
            label: trustHTML(`${icon} ${label}`),
          };
        })
      );
    } else if (this.topic.isAssigned()) {
      content.push(
        unassignFromTopicButton(
          this.topic,
          this.siteSettings.prioritize_full_name_in_ux
        )
      );
    }

    if (this.topic.hasAssignedPosts()) {
      content.push(...unassignFromPostButtons(this.topic));
    }

    if (
      !(
        this.siteSettings.assign_allow_multiple_topic_assignees ||
        this.topic.topic_assignments?.length > 1
      ) &&
      this.topic.isAssigned() &&
      !this.topic.isAssignedTo(this.currentUser)
    ) {
      content.push(reassignToSelfButton());
    }

    content.push(editAssignmentsButton());

    return content;
  },

  displayed() {
    return (
      canAssignTopic(this) &&
      (this.siteSettings.assign_allow_multiple_topic_assignees ||
        this.topic.topic_assignments?.length > 1 ||
        this.site.desktopView) &&
      (this.topic.isAssigned() || this.topic.hasAssignedPosts())
    );
  },
};

function avatarHtml(user, size, classes) {
  return renderAvatar(user, {
    imageSize: size,
    extraClasses: classes,
    ignoreTitle: true,
  });
}

function extractPostId(buttonId) {
  // buttonId format is "unassign-from-post-${postId}"
  const start = buttonId.lastIndexOf("-") + 1;
  return buttonId.substring(start);
}

function editAssignmentsButton() {
  const icon = iconHTML("pencil");
  const label = i18n("discourse_assign.topic_level_menu.edit_assignments");
  return {
    id: "reassign",
    name: trustHTML(label),
    label: trustHTML(`${icon} ${label}`),
  };
}

function reassignToSelfButton() {
  const icon = iconHTML("user-plus");
  const label = i18n("discourse_assign.topic_level_menu.reassign_topic_to_me");
  return {
    id: "reassign-self",
    name: trustHTML(label),
    label: trustHTML(`${icon} ${label}`),
  };
}

function unassignFromTopicButton(topic, prioritize_full_name_in_ux) {
  let username =
    topic.assigned_to_user?.username || topic.assigned_to_group?.name;

  if (topic.assigned_to_user && prioritize_full_name_in_ux) {
    username = topic.assigned_to_user?.name || topic.assigned_to_user?.username;
  }

  const icon = topic.assigned_to_user
    ? avatarHtml(topic.assigned_to_user, "small")
    : iconHTML("user-xmark");
  const label = i18n("discourse_assign.topic_level_menu.unassign_from_topic", {
    username: escapeExpression(username),
  });

  return {
    id: "unassign",
    name: trustHTML(label),
    label: trustHTML(`${icon} ${label}`),
  };
}

function unassignFromPostButtons(topic) {
  if (!topic.hasAssignedPosts()) {
    return [];
  }

  const max_buttons = 10;
  return Object.entries(topic.indirectly_assigned_to)
    .slice(0, max_buttons)
    .map(([postId, assignment]) => unassignFromPostButton(postId, assignment));
}

function unassignFromPostButton(postId, assignment) {
  let assignee, icon;
  const assignedToUser = !!assignment.assigned_to.username;
  if (assignedToUser) {
    assignee = assignment.assigned_to.username;
    icon = avatarHtml(assignment.assigned_to, "small");
  } else {
    assignee = assignment.assigned_to.name;
    icon = iconHTML("users");
  }

  const escapedAssignee = escapeExpression(assignee);
  const label = i18n("discourse_assign.topic_level_menu.unassign_from_post", {
    assignee: escapedAssignee,
    post_number: assignment.post_number,
  });
  const dataName = i18n(
    "discourse_assign.topic_level_menu.unassign_from_post_help",
    {
      assignee: escapedAssignee,
      post_number: assignment.post_number,
    }
  );
  return {
    id: `unassign-from-post-${postId}`,
    name: trustHTML(dataName),
    label: trustHTML(`${icon} ${label}`),
  };
}

function topicLevelUnassignButton(assignees, multiple) {
  const labelKey = multiple
    ? "discourse_assign.topic_level_menu.assigned_with_ellipsis"
    : "discourse_assign.topic_level_menu.unassign_with_ellipsis";
  const avatars = topicLevelUnassignButtonAvatars(assignees);
  const label = `<span class="unassign-label">${i18n(labelKey)}</span>`;

  return {
    id: null,
    name: trustHTML(i18n(labelKey)),
    label: trustHTML(`${avatars}${label}`),
  };
}

function topicLevelUnassignButtonAvatars(assignees) {
  const visibleUsers = assignees
    .filter((assignee) => assignee.username)
    .slice(0, 3);
  const avatars = visibleUsers.map((user) => avatarHtml(user, "tiny")).join("");
  const remaining =
    assignees.length > 3 ? assignees.length - visibleUsers.length : 0;
  let overflow = "";

  if (remaining > 0) {
    const label = escapeExpression(
      i18n("discourse_assign.topic_level_menu.more_assignees", {
        count: remaining,
      })
    );
    overflow = `<span class="assignment-avatars__overflow" role="img" aria-label="${label}">+${remaining}</span>`;
  }

  return `<span class="assignment-avatars">${avatars}${overflow}</span>`;
}
