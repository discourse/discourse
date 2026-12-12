import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import DMenu from "discourse/float-kit/components/d-menu";
import DAvatarFlair from "discourse/ui-kit/d-avatar-flair";
import DButton from "discourse/ui-kit/d-button";
import DDropdownMenu from "discourse/ui-kit/d-dropdown-menu";
import dAvatar from "discourse/ui-kit/helpers/d-avatar";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";
import EditTopicAssignments from "./modal/edit-topic-assignments.gjs";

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

const MAX_TRIGGER_AVATARS = 3;
const MAX_POST_ROWS = 10;

export class TopicLevelAssignDropdown extends Component {
  @service currentUser;
  @service modal;
  @service siteSettings;
  @service taskActions;

  #menu;

  get multiple() {
    return (
      this.siteSettings.assign_allow_multiple_topic_assignees ||
      this.args.topic?.topic_assignments?.length > 1
    );
  }

  get triggerLabel() {
    return i18n(
      this.multiple
        ? "discourse_assign.topic_level_menu.assigned_with_ellipsis"
        : "discourse_assign.topic_level_menu.unassign_with_ellipsis"
    );
  }

  get assignees() {
    if (this.args.assignees) {
      return this.args.assignees;
    }
    if (typeof this.args.topic?.uniqueAssignees === "function") {
      return this.args.topic.uniqueAssignees();
    }
    const assignees = new Map();
    for (const row of this.rows) {
      const assignee = row.assignee;
      assignees.set(
        assignee.username
          ? `user:${assignee.username}`
          : `group:${assignee.name}`,
        assignee
      );
    }
    return [...assignees.values()];
  }

  get triggerAvatars() {
    return this.assignees.slice(0, MAX_TRIGGER_AVATARS);
  }

  get overflowCount() {
    return this.assignees.length > MAX_TRIGGER_AVATARS
      ? this.assignees.length - this.triggerAvatars.length
      : 0;
  }

  get topicRows() {
    const topic = this.args.topic;

    if (this.multiple) {
      return (topic.topic_assignments || []).map((assignment) => {
        const assignee = assignment.assigned_to;
        const name = assignee.username || assignee.name;
        return {
          key: `unassign-assignment-${assignment.id}`,
          kind: "assignment",
          id: assignment.id,
          assignee,
          isUser: assignment.assigned_to_type === "User",
          groupIcon: "group-plus",
          name,
          note: assignment.note,
          label: i18n("discourse_assign.topic_level_menu.unassign_from_topic", {
            username: name,
          }),
        };
      });
    }

    if (!topic.assigned_to_user && !topic.assigned_to_group) {
      return [];
    }

    let name =
      topic.assigned_to_user?.username || topic.assigned_to_group?.name;
    if (
      topic.assigned_to_user &&
      this.siteSettings.prioritize_full_name_in_ux
    ) {
      name = topic.assigned_to_user.name || topic.assigned_to_user.username;
    }

    return [
      {
        key: "unassign",
        kind: "topic",
        assignee: topic.assigned_to_user || topic.assigned_to_group,
        isUser: !!topic.assigned_to_user,
        groupIcon: "group-plus",
        name,
        note: topic.assignment_note,
        label: i18n("discourse_assign.topic_level_menu.unassign_from_topic", {
          username: name,
        }),
      },
    ];
  }

  get postRows() {
    return Object.entries(this.args.topic.indirectly_assigned_to || {})
      .slice(0, MAX_POST_ROWS)
      .map(([postId, assignment]) => {
        const isUser = !!assignment.assigned_to.username;
        const assignee = assignment.assigned_to;
        const name = isUser ? assignment.assigned_to.username : assignee.name;
        return {
          key: `unassign-from-post-${postId}`,
          kind: "post",
          id: postId,
          assignee,
          isUser,
          groupIcon: "users",
          name,
          target: i18n("discourse_assign.topic_level_menu.post_number", {
            post_number: assignment.post_number,
          }),
          note: assignment.assignment_note,
          label: i18n(
            "discourse_assign.topic_level_menu.unassign_from_post_help",
            { assignee: name, post_number: assignment.post_number }
          ),
        };
      });
  }

  get rows() {
    return this.args.rows || [...this.topicRows, ...this.postRows];
  }

  get showReassignToSelf() {
    return (
      !this.multiple &&
      (this.args.topic?.assigned_to_user ||
        this.args.topic?.assigned_to_group) &&
      this.args.topic.assigned_to_user?.username !== this.currentUser?.username
    );
  }

  @action
  onRegisterApi(api) {
    this.#menu = api;
  }

  @action
  async editAssignments() {
    await this.#menu?.close();
    if (this.args.onEdit) {
      return this.args.onEdit();
    }
    await this.modal.show(EditTopicAssignments, {
      model: { topic: this.args.topic, onSuccess: this.args.onChange },
    });
  }

  @action
  async reassignToSelf() {
    await this.#menu?.close();
    const topic = this.args.topic;
    topic.assigned_to_user = null;
    topic.assigned_to_group = null;
    await this.taskActions.reassignUserToTopic(this.currentUser, topic);
    this.args.onChange?.();
  }

  @action
  async unassign(row) {
    await this.#menu?.close();
    if (this.args.onUnassign) {
      return this.args.onUnassign(row);
    }
    const topic = this.args.topic;

    if (row.kind === "assignment") {
      await this.taskActions.removeAssignment(row.id, topic);
    } else if (row.kind === "topic") {
      topic.assigned_to_user = null;
      topic.assigned_to_group = null;
      await this.taskActions.unassign(topic.id);
    } else {
      await this.taskActions.unassign(row.id, "Post");
      delete topic.indirectly_assigned_to[row.id];

      // force the components tracking `topic.indirectly_assigned_to` to update
      // eslint-disable-next-line no-self-assign
      topic.indirectly_assigned_to = topic.indirectly_assigned_to;
    }
    this.args.onChange?.();
  }

  <template>
    <DMenu
      @identifier="topic-assign-menu"
      @modalForMobile={{true}}
      @onRegisterApi={{this.onRegisterApi}}
      @title={{this.triggerLabel}}
      @triggerClass={{or @triggerClass "btn-default topic-footer-button"}}
    >
      <:trigger>
        <span class="assignment-avatars">
          {{#each this.triggerAvatars as |assignee|}}
            {{#if assignee.username}}
              {{dAvatar assignee imageSize="tiny"}}
            {{else if assignee.flair_url}}
              <DAvatarFlair
                aria-label={{assignee.name}}
                class="assignment-avatars__group"
                role="img"
                title={{assignee.name}}
                @flairBgColor={{assignee.flair_bg_color}}
                @flairColor={{assignee.flair_color}}
                @flairName={{assignee.name}}
                @flairUrl={{assignee.flair_url}}
              />
            {{else}}
              <span
                aria-label={{assignee.name}}
                class="assignment-avatars__group"
                role="img"
                title={{assignee.name}}
              >
                {{dIcon "group-plus"}}
              </span>
            {{/if}}
          {{/each}}
          {{#if this.overflowCount}}
            <span
              aria-label={{i18n
                "discourse_assign.topic_level_menu.more_assignees"
                count=this.overflowCount
              }}
              class="assignment-avatars__overflow"
              role="img"
            >+{{this.overflowCount}}</span>
          {{/if}}
        </span>
        {{#unless (eq @showLabel false)}}
          <span class="unassign-label">{{this.triggerLabel}}</span>
        {{/unless}}
      </:trigger>
      <:content>
        <DDropdownMenu class="topic-assign-menu" as |dropdown|>
          <dropdown.item
            class="topic-assign-menu__row"
            data-menu-option-id="reassign"
          >
            <DButton
              class="topic-assign-menu__row-btn --with-description"
              @action={{this.editAssignments}}
            >
              {{dIcon "pencil"}}
              <span class="topic-assign-menu__name">{{i18n
                  "discourse_assign.topic_level_menu.edit_assignments"
                }}</span>
            </DButton>
          </dropdown.item>
          {{#each this.rows key="key" as |row|}}
            <dropdown.item
              class="topic-assign-menu__row"
              data-menu-option-id={{row.key}}
            >
              <DButton
                class="topic-assign-menu__row-btn --with-description"
                @action={{this.unassign}}
                @actionParam={{row}}
                @translatedAriaLabel={{row.label}}
                @translatedTitle={{row.label}}
              >
                {{#if row.isUser}}
                  {{dAvatar row.assignee imageSize="small"}}
                {{else if row.assignee.flair_url}}
                  <DAvatarFlair
                    aria-label={{row.assignee.name}}
                    class="topic-assign-menu__group-avatar"
                    role="img"
                    title={{row.assignee.name}}
                    @flairBgColor={{row.assignee.flair_bg_color}}
                    @flairColor={{row.assignee.flair_color}}
                    @flairName={{row.assignee.name}}
                    @flairUrl={{row.assignee.flair_url}}
                  />
                {{else}}
                  {{dIcon row.groupIcon}}
                {{/if}}
                <span class="topic-assign-menu__details">
                  <span class="topic-assign-menu__assignee">
                    <span class="topic-assign-menu__name">{{row.name}}</span>
                    {{#if row.target}}
                      <span
                        class="topic-assign-menu__target"
                      >{{row.target}}</span>
                    {{/if}}
                  </span>
                  {{#if row.note}}
                    <span class="topic-assign-menu__note">{{row.note}}</span>
                  {{/if}}
                </span>
                {{dIcon
                  (if row.isUser "user-xmark" "group-times")
                  class="topic-assign-menu__unassign"
                }}
              </DButton>
            </dropdown.item>
          {{/each}}
          {{#if this.showReassignToSelf}}
            <dropdown.item
              class="topic-assign-menu__row"
              data-menu-option-id="reassign-self"
            >
              <DButton
                class="topic-assign-menu__row-btn --with-description"
                @action={{this.reassignToSelf}}
              >
                {{dIcon "user-plus"}}
                <span class="topic-assign-menu__name">{{i18n
                    "discourse_assign.topic_level_menu.reassign_topic_to_me"
                  }}</span>
              </DButton>
            </dropdown.item>
          {{/if}}
        </DDropdownMenu>
      </:content>
    </DMenu>
  </template>
}

export default {
  id: "reassign",
  dependentKeys: DEPENDENT_KEYS,
  component: TopicLevelAssignDropdown,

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
