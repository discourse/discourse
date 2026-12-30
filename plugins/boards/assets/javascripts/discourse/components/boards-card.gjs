import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { getOwner } from "@ember/owner";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import { modifier } from "ember-modifier";
import TopicStatus from "discourse/components/topic-status";
import DMenu from "discourse/float-kit/components/d-menu";
import dContextMenu from "discourse/float-kit/modifiers/d-context-menu";
import renderTags from "discourse/lib/render-tags";
import { emojiUnescape } from "discourse/lib/text";
import DiscourseURL from "discourse/lib/url";
import { escapeExpression } from "discourse/lib/utilities";
import DAsyncContent from "discourse/ui-kit/d-async-content";
import DButton from "discourse/ui-kit/d-button";
import DDropdownMenu from "discourse/ui-kit/d-dropdown-menu";
import dCategoryBadge from "discourse/ui-kit/helpers/d-category-badge";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dFormatDate from "discourse/ui-kit/helpers/d-format-date";
import dDragAndDropSource from "discourse/ui-kit/modifiers/d-drag-and-drop-source";
import { i18n } from "discourse-i18n";
import { loadCategory } from "../lib/boards-categories.js";
import { boardsBoardUrl, boardsCardUrl } from "../lib/boards-urls.js";
import AutoLinkedText from "./auto-linked-text.gjs";
import BoardsTopicCardDetailModal from "./modal/boards-topic-card-detail.gjs";

export function shouldInsertSourceDropIndicator(root = document) {
  return !root.querySelector(
    ".discourse-boards-column__drop-indicator:not(.discourse-boards-column__drop-indicator--source)"
  );
}

const CardActionsMenu = <template>
  <DDropdownMenu as |dropdown|>
    {{#unless @data.isTopicCard}}
      <dropdown.item>
        <DButton
          class="btn-transparent"
          @action={{fn @data.onEdit @close}}
          @icon="pencil"
          @label="edit"
        />
      </dropdown.item>
      <dropdown.item>
        <DButton
          class="btn-transparent"
          @action={{fn @data.onPromote @close}}
          @icon="plus"
          @label="boards.board.new_topic"
        />
      </dropdown.item>
    {{/unless}}
    <dropdown.item>
      <DButton
        class="btn-transparent btn-danger"
        @action={{fn @data.onRemove @close}}
        @icon="trash-can"
        @label="boards.board.remove_card"
      />
    </dropdown.item>
  </DDropdownMenu>
</template>;

export default class BoardsCard extends Component {
  @service capabilities;
  @service currentUser;
  @service modal;
  @service siteSettings;

  @tracked dragging = false;

  /**
   * Links and images inside the card start their own native drag, which no
   * column accepts. Tags and badges are rendered HTML that can't bind
   * `draggable`, so it is switched off on whatever is pressed.
   */
  suppressNestedNativeDrag = modifier((element) => {
    const onPointerDown = (event) => {
      if (!element.hasAttribute("data-drag-source")) {
        return;
      }
      const nested = event.target.closest?.("a, img");
      if (nested && element.contains(nested)) {
        nested.draggable = false;
      }
    };

    element.addEventListener("pointerdown", onPointerDown, { capture: true });
    return () =>
      element.removeEventListener("pointerdown", onPointerDown, {
        capture: true,
      });
  });

  willDestroy() {
    super.willDestroy(...arguments);

    if (this.dragging) {
      this.#removeDropIndicators();
    }
  }

  get isTopicCard() {
    return this.args.card.card_type === "topic" && this.args.card.topic;
  }

  get topic() {
    return this.args.card.topic;
  }

  get cardTitle() {
    return this.args.card.fancyTitle;
  }

  get renderedTopicTitle() {
    return trustHTML(emojiUnescape(escapeExpression(this.cardTitle || "")));
  }

  get inlineOneboxData() {
    const data = this.args.card.inline_onebox_data;
    return data?.url && data?.title ? data : null;
  }

  get columnTagNames() {
    return new Set(
      (this.args.columnTags || []).map((tag) => tag.toLowerCase())
    );
  }

  get visibleFloaterTags() {
    const tags = this.args.card.tags || [];
    if (!tags.length) {
      return [];
    }

    const columnTagNames = this.columnTagNames;
    return tags.filter((tag) => {
      const name = typeof tag === "string" ? tag : tag.name;
      return !columnTagNames.has(name?.toLowerCase());
    });
  }

  get tagsHtml() {
    if (this.isTopicCard) {
      if (!this.args.board.show_tags || !this.topic?.tags) {
        return null;
      }

      const columnTagNames = this.columnTagNames;
      const filtered = this.topic.tags.filter(
        (tag) => !columnTagNames.has(tag.toLowerCase())
      );

      return filtered.length ? renderTags(null, { tags: filtered }) : null;
    }

    const tags = this.visibleFloaterTags;
    return tags.length ? renderTags(null, { tags }) : null;
  }

  get categoryId() {
    return this.args.allSameCategory ? null : this.topic?.category_id;
  }

  get isDetailed() {
    return this.args.board.card_style === "detailed";
  }

  get showImage() {
    return this.args.board.show_topic_thumbnail && this.topic?.image_url;
  }

  get allAssignedUsers() {
    if (this.topic?.all_assigned_users?.length) {
      return this.topic.all_assigned_users;
    }
    if (this.topic?.assigned_to_user) {
      return [this.topic.assigned_to_user];
    }
    const floaterAssignment = this.args.card.assigned_to;
    if (
      !this.isTopicCard &&
      this.siteSettings.assign_enabled &&
      floaterAssignment?.type === "User"
    ) {
      return [floaterAssignment];
    }
    return [];
  }

  get assignedGroup() {
    if (!this.siteSettings.assign_enabled) {
      return null;
    }
    const floaterAssignment = this.args.card.assigned_to;
    if (!this.isTopicCard && floaterAssignment?.type === "Group") {
      return floaterAssignment;
    }
    return null;
  }

  get lastPosterUsername() {
    if (this.isTopicCard) {
      return this.topic?.last_poster?.username;
    }
    return this.args.card.created_by?.username;
  }

  get activityDate() {
    return (
      this.args.card.recency_at ||
      (this.isTopicCard ? this.topic?.bumped_at : this.args.card.created_at)
    );
  }

  get hasProperties() {
    return !!this.tagsHtml;
  }

  get showAssign() {
    return this.isDetailed && this.showAssignButton;
  }

  get showFooter() {
    return this.isDetailed && (!!this.activityDate || this.showAssign);
  }

  get topicStatusModel() {
    if (!this.isTopicCard) {
      return null;
    }
    return { closed: this.topic?.closed };
  }

  get canShowActions() {
    return this.args.board.canWrite;
  }

  // Touch-first devices have no right click, so they get a visible button.
  get showActionsButton() {
    return this.canShowActions && this.capabilities.touchFirst;
  }

  get actionsMenuData() {
    return {
      isTopicCard: this.isTopicCard,
      onEdit: this.editFromMenu,
      onPromote: this.promoteFromMenu,
      onRemove: this.removeFromMenu,
    };
  }

  get showAssignButton() {
    if (!this.isTopicCard) {
      return this.canAssign;
    }

    return this.canAssign && !this.topicStatusModel?.closed;
  }

  get canAssign() {
    return (
      !this.args.board.archived &&
      this.siteSettings.assign_enabled &&
      this.currentUser?.can_assign &&
      (this.isTopicCard || this.args.board.canWrite)
    );
  }

  get isAssigned() {
    return (
      this.allAssignedUsers.length > 0 ||
      !!this.topic?.assigned_to_group ||
      !!this.assignedGroup
    );
  }

  get assignmentMenu() {
    return getOwner(this).lookup("service:assignment-actions").assignmentMenu;
  }

  get floaterAssignees() {
    return this.args.card.assigned_to ? [this.args.card.assigned_to] : [];
  }

  get floaterAssignmentRows() {
    return this.floaterAssignees.map((assignee) => ({
      key: "unassign-card",
      assignee,
      isUser: assignee.type === "User",
      groupIcon: "group-plus",
      name: assignee.username || assignee.name,
      label: i18n("boards.board.unassign"),
    }));
  }

  @action
  openDetailModal() {
    const board = this.args.board;
    const boardUrl = boardsBoardUrl(board);
    const cardUrlPath = boardsCardUrl(board, this.args.card.id);

    DiscourseURL.replaceState(cardUrlPath);

    this.args
      .onOpenCardDetail({
        card: this.args.card,
        board: this.args.board,
        onUpdateCard: this.args.onUpdateCard,
      })
      .finally(() => {
        if (!this.isDestroying) {
          DiscourseURL.replaceState(boardUrl);
        }
      });
  }

  @action
  openTopicDetailModal() {
    const board = this.args.board;
    const boardUrl = boardsBoardUrl(board);
    const cardUrlPath = boardsCardUrl(board, this.args.card.id);
    let navigatedAway = false;

    DiscourseURL.replaceState(cardUrlPath);

    this.modal
      .show(BoardsTopicCardDetailModal, {
        model: {
          card: this.args.card,
          onNavigateAway: (url) => {
            navigatedAway = true;
            DiscourseURL.routeTo(url);
          },
        },
      })
      .finally(() => {
        if (!navigatedAway && !this.isDestroying) {
          DiscourseURL.replaceState(boardUrl);
        }
      });
  }

  @action
  handleAssign(event) {
    event?.stopPropagation();
    if (this.isTopicCard) {
      const assignmentActions = getOwner(this).lookup(
        "service:assignment-actions"
      );
      assignmentActions.showAssignModal(this.topic, {
        isAssigned: this.isAssigned,
        targetType: "Topic",
        onSuccess: () => this.args.onRefreshBoard?.(),
      });
    } else {
      this.#openFloaterAssignModal();
    }
  }

  @action
  async unassignFloater() {
    await this.args.onUpdateCard?.(this.args.card.id, {
      assigned_to_name: null,
    });
    this.args.onRefreshBoard?.();
  }

  @action
  onCardClick(event) {
    if (
      event.target.closest(".discourse-boards-card__actions-trigger") ||
      event.target.closest(".discourse-boards-card__assign-btn") ||
      event.target.closest(".discourse-boards-card__assign-trigger") ||
      event.target.closest("[data-content]") ||
      event.target.closest("a")
    ) {
      return;
    }
    if (this.isTopicCard) {
      this.openTopicDetailModal();
    } else {
      this.openDetailModal();
    }
  }

  @action
  onCardKeydown(event) {
    if (event.key === "Enter" || event.key === " ") {
      event.preventDefault();
      this.onCardClick(event);
    }
  }

  @action
  removeCard() {
    this.args.onDeleteCard(this.args.card.id);
  }

  @action
  beforeCardContextMenu(event) {
    // Links keep the browser's menu, for "open in new tab" and the like.
    return this.canShowActions && !event.target.closest?.("a");
  }

  @action
  async editFromMenu(close) {
    await close?.();
    this.openDetailModal();
  }

  @action
  async promoteFromMenu(close) {
    await close?.();
    this.args.onPromoteToTopic?.();
  }

  @action
  async removeFromMenu(close) {
    await close?.();
    this.removeCard();
  }

  @action
  dragStart({ source, input }) {
    const cardElement = source.element;
    const rect = cardElement.getBoundingClientRect();
    const cardHeight = rect.height;

    this.args.onDragStart({
      cardId: this.args.card.id,
      topicId: this.args.card.topic_id,
      fromColumnId: this.args.card.column_id,
      cardHeight,
      // Where the card was grabbed, so columns can track its edges rather
      // than the pointer.
      grabOffset: input ? input.clientY - rect.top : cardHeight / 2,
      hasPlacedIndicator: false,
    });

    if (shouldInsertSourceDropIndicator()) {
      this.#insertSourceDropIndicator(cardElement, cardHeight);
    }
    this.dragging = true;
  }

  @action
  dragEnd() {
    this.args.onDragEnd?.(this.args.card.id);
    if (!this.args.isPendingDrop) {
      this.#removeDropIndicators();
    }
    this.dragging = false;
  }

  #openFloaterAssignModal() {
    const assignedTo = this.args.card.assigned_to;
    const assignment = assignedTo
      ? {
          username: assignedTo.type === "User" ? assignedTo.username : null,
          group_name: assignedTo.type === "Group" ? assignedTo.name : null,
          avatar_template: assignedTo.avatar_template,
          flair_url: assignedTo.flair_url,
          flair_bg_color: assignedTo.flair_bg_color,
          flair_color: assignedTo.flair_color,
        }
      : null;
    const AssignModal = getOwner(this).lookup(
      "service:assignment-actions"
    ).assignmentEditor;
    this.modal.show(AssignModal, {
      model: {
        title: i18n("boards.board.assign_card"),
        allowNotes: false,
        allowStatuses: false,
        useDefaultSearch: true,
        collectionData: {
          assignments: assignment ? [assignment] : [],
          can_add_multiple: false,
          max_assignments: 1,
          active_post_assignments: 0,
        },
        onSave: async (assignments) => {
          const assignee = assignments[0];
          await this.args.onUpdateCard?.(this.args.card.id, {
            assigned_to_name:
              assignee?.username || assignee?.group_name || null,
          });
          this.args.onRefreshBoard?.();
        },
      },
    });
  }

  #insertSourceDropIndicator(cardElement, cardHeight) {
    const cardsContainer = cardElement.closest(
      ".discourse-boards-column__cards"
    );
    if (!cardsContainer) {
      return;
    }

    this.#removeDropIndicators();

    const indicator = document.createElement("div");
    indicator.className =
      "discourse-boards-column__drop-indicator discourse-boards-column__drop-indicator--source";
    indicator.style.height = `${cardHeight}px`;

    cardsContainer.insertBefore(indicator, cardElement);
  }

  #removeDropIndicators() {
    document
      .querySelectorAll(".discourse-boards-column__drop-indicator")
      .forEach((indicator) => indicator.remove());
  }

  <template>
    {{! eslint-disable ember/template-no-nested-interactive }}
    <div
      class={{dConcatClass
        "discourse-boards-card"
        (if this.isDetailed "discourse-boards-card--detailed")
        (if (or this.dragging @isPendingDrop) "discourse-boards-card--dragging")
        (unless this.isTopicCard "discourse-boards-card--floater")
        (if @isDropHighlighted "discourse-boards-card--drop-highlighted")
        (if @isLinkHighlighted "discourse-boards-card--link-highlighted")
      }}
      data-card-id={{@card.id}}
      data-topic-id={{@card.topic_id}}
      role="button"
      tabindex="0"
      {{dDragAndDropSource
        type="boards-card"
        data=(hash cardId=@card.id fromColumnId=@card.column_id)
        disabled=(not @board.canWrite)
        onDragEnd=this.dragEnd
        onDragStart=this.dragStart
      }}
      {{this.suppressNestedNativeDrag}}
      {{dContextMenu
        beforeContextMenu=this.beforeCardContextMenu
        component=CardActionsMenu
        data=this.actionsMenuData
        identifier="boards-card-actions"
      }}
      {{on "click" this.onCardClick}}
      {{on "keydown" this.onCardKeydown}}
    >
      <div class="discourse-boards-card__title-row">
        {{#if this.isTopicCard}}
          <span
            class="discourse-boards-card__title discourse-boards-card__title--topic"
          >
            {{#if this.topicStatusModel}}
              <TopicStatus @topic={{this.topicStatusModel}} />
            {{/if}}
            {{this.renderedTopicTitle}}
          </span>
        {{else}}
          <span class="discourse-boards-card__title">
            {{#if this.inlineOneboxData}}
              <a
                class={{dConcatClass
                  "inline-onebox"
                  this.inlineOneboxData.css_class
                }}
                href={{this.inlineOneboxData.url}}
                rel="noopener noreferrer"
                target="_blank"
              >{{this.inlineOneboxData.title}}</a>
            {{else}}
              <AutoLinkedText @text={{this.cardTitle}} />
            {{/if}}
          </span>
        {{/if}}

        {{#unless this.isDetailed}}
          {{#if this.activityDate}}
            <span class="discourse-boards-card__date">
              {{dFormatDate this.activityDate format="tiny" noTitle="true"}}
            </span>
          {{/if}}
        {{/unless}}
        {{#if this.showActionsButton}}
          <DMenu
            @icon="ellipsis"
            @identifier="boards-card-actions"
            @title={{i18n "boards.board.card_actions"}}
            @triggerClass="btn-flat btn-small discourse-boards-card__actions-trigger"
          >
            <:content as |args|>
              <CardActionsMenu
                @close={{args.close}}
                @data={{this.actionsMenuData}}
              />
            </:content>
          </DMenu>
        {{/if}}
      </div>

      {{#if this.categoryId}}
        <div class="discourse-boards-card__category-row">
          <DAsyncContent
            @asyncData={{loadCategory}}
            @context={{this.categoryId}}
          >
            <:content as |category|>
              {{#if category}}
                <span class="discourse-boards-card__category">
                  {{dCategoryBadge category}}
                </span>
              {{/if}}
            </:content>
          </DAsyncContent>
        </div>
      {{/if}}

      {{#if this.hasProperties}}
        <div class="discourse-boards-card__properties">
          {{#if this.tagsHtml}}
            <div class="discourse-boards-card__tags">
              {{trustHTML this.tagsHtml}}
            </div>
          {{/if}}
        </div>
      {{/if}}

      {{#if this.showImage}}
        <img
          class="discourse-boards-card__thumbnail"
          src={{this.topic.image_url}}
        />
      {{/if}}

      {{#if this.showFooter}}
        <div class="discourse-boards-card__footer">
          {{#if this.activityDate}}
            <span class="discourse-boards-card__last-post-by">
              {{dFormatDate this.activityDate format="medium-with-ago"}}
              {{#if this.lastPosterUsername}}
                <span class="discourse-boards-card__footer-separator">·</span>
                {{this.lastPosterUsername}}
              {{/if}}
            </span>
          {{/if}}
          {{#if this.showAssign}}
            <div class="discourse-boards-card__assign">
              {{#if this.isAssigned}}
                <this.assignmentMenu
                  @assignees={{unless this.isTopicCard this.floaterAssignees}}
                  @onChange={{@onRefreshBoard}}
                  @onEdit={{unless this.isTopicCard this.handleAssign}}
                  @onUnassign={{unless this.isTopicCard this.unassignFloater}}
                  @rows={{unless this.isTopicCard this.floaterAssignmentRows}}
                  @showLabel={{false}}
                  @topic={{this.topic}}
                  @triggerClass="btn-flat btn-small discourse-boards-card__assign-trigger"
                />
              {{else}}
                <DButton
                  class="btn-flat btn-small discourse-boards-card__assign-btn"
                  @action={{this.handleAssign}}
                  @icon="user-plus"
                  @title="boards.board.assign"
                />
              {{/if}}
            </div>
          {{/if}}
        </div>
      {{/if}}
    </div>
  </template>
}
