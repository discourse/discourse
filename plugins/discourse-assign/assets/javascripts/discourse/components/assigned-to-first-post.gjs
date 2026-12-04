import Component from "@glimmer/component";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import { bind } from "discourse/lib/decorators";
import { humanizeList } from "discourse/lib/text";
import { escapeExpression } from "discourse/lib/utilities";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";
import {
  assignedToGroupPath,
  assignedToPostPath,
  assignedToUserPath,
} from "../lib/url.js";

export default class AssignedToFirstPost extends Component {
  @service siteSettings;

  get assignedToUser() {
    return this.args.post?.topic?.assigned_to_user;
  }

  get assignedToGroup() {
    return this.args.post?.topic?.assigned_to_group;
  }

  get topicAssignments() {
    const assignments = this.args.post?.topic?.topic_assignments;
    return assignments?.length > 1 ? assignments : null;
  }

  get topicAssigneesHtml() {
    return humanizeList(
      this.topicAssignments.map((assignment) => {
        const path =
          assignment.assigned_to_type === "User"
            ? assignedToUserPath(assignment.assigned_to)
            : assignedToGroupPath(assignment.assigned_to);
        return `<a href='${path}'>${this.escapedPrioritizedAssigneeName(
          assignment.assigned_to
        )}</a>`;
      })
    );
  }

  get icon() {
    return this.assignedToUser ? "user-plus" : "group-plus";
  }

  get indirectlyAssignedTo() {
    return this.args.post?.topic?.indirectly_assigned_to;
  }

  get indirectAssignments() {
    if (!this.indirectlyAssignedTo) {
      return null;
    }

    return Object.keys(this.indirectlyAssignedTo).map((postId) => {
      return {
        postId,
        assignee: this.indirectlyAssignedTo[postId].assigned_to,
        postNumber: this.indirectlyAssignedTo[postId].post_number,
        url: assignedToPostPath(postId),
      };
    });
  }

  get hasIndirectAssignments() {
    return this.indirectlyAssignedTo
      ? Object.keys(this.indirectlyAssignedTo).length > 0
      : false;
  }

  get isAssigned() {
    return !!(
      this.assignedToUser ||
      this.assignedToGroup ||
      this.hasIndirectAssignments
    );
  }

  get hasOnlyIndirectAssignments() {
    return !this.assignedToUser && !this.assignedToGroup;
  }

  @bind
  prioritizedAssigneeName(assignee) {
    // if this code is ever replaced to use `prioritize_username_in_ux`, remove this function and use the helper
    // userPrioritizedName instead
    return this.siteSettings.prioritize_full_name_in_ux || !assignee.username
      ? assignee.name || assignee.username
      : assignee.username;
  }

  @bind
  escapedPrioritizedAssigneeName(assignee) {
    return escapeExpression(this.prioritizedAssigneeName(assignee));
  }

  <template>
    {{#if this.isAssigned}}
      <p class="assigned-to">
        {{dIcon this.icon}}
        {{#if this.topicAssignments}}
          <span class="assignee">
            {{trustHTML
              (i18n
                "discourse_assign.assigned_topic_to_multiple"
                usernames=this.topicAssigneesHtml
              )
            }}
          </span>
        {{else if this.assignedToUser}}
          <span class="assignee">
            <span class="assigned-to--user">
              {{trustHTML
                (i18n
                  "discourse_assign.assigned_topic_to"
                  username=(this.escapedPrioritizedAssigneeName
                    this.assignedToUser
                  )
                  path=(assignedToUserPath this.assignedToUser)
                )
              }}
            </span>
          </span>
        {{/if}}

        {{#if (and (not this.topicAssignments) this.assignedToGroup)}}
          <span class="assignee">
            <span class="assigned-to--group">
              {{trustHTML
                (i18n
                  "discourse_assign.assigned_topic_to"
                  username=(this.escapedPrioritizedAssigneeName
                    this.assignedToGroup
                  )
                  path=(assignedToGroupPath this.assignedToGroup)
                )
              }}
            </span>
          </span>
        {{/if}}

        {{#if this.hasOnlyIndirectAssignments}}
          <span class="assign-text">
            {{i18n "discourse_assign.assigned"}}
          </span>
        {{/if}}
        {{#if this.hasIndirectAssignments}}
          {{#each
            this.indirectAssignments key="postId"
            as |indirectAssignment|
          }}
            <span class="assignee">
              <a class="assigned-indirectly" href={{indirectAssignment.url}}>
                {{i18n
                  "discourse_assign.assign_post_to_multiple"
                  post_number=indirectAssignment.postNumber
                  username=(this.prioritizedAssigneeName
                    indirectAssignment.assignee
                  )
                }}
              </a>
            </span>
          {{/each}}
        {{/if}}
      </p>
    {{/if}}
  </template>
}
