import Component from "@glimmer/component";
import { action } from "@ember/object";
import { getOwner } from "@ember/owner";
import didUpdate from "@ember/render-modifiers/modifiers/did-update";
import { service } from "@ember/service";
import PluginOutlet from "discourse/components/plugin-outlet";
import PostActionDescription from "discourse/components/post-action-description";
import PostList from "discourse/components/post-list";
import lazyHash from "discourse/helpers/lazy-hash";
import { popupAjaxError } from "discourse/lib/ajax-error";
import ClickTrack from "discourse/lib/click-track";
import PostBulkSelectHelper from "discourse/lib/post-bulk-select-helper";
import DiscourseURL from "discourse/lib/url";
import Draft from "discourse/models/draft";
import Post from "discourse/models/post";
import dAvatar from "discourse/ui-kit/helpers/d-avatar";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

export default class UserStreamComponent extends Component {
  @service dialog;
  @service composer;
  @service router;
  @service siteSettings;
  @service toasts;

  bulkSelectHelper = new PostBulkSelectHelper(this);

  constructor() {
    super(...arguments);
    this.updateBulkSelectPosts();
  }

  get isDraftsRoute() {
    return this.router.currentRouteName === "userActivity.drafts";
  }

  get isAnyDraftsRoute() {
    return (
      this.isDraftsRoute ||
      this.router.currentRouteName === "userActivity.discardedDrafts"
    );
  }

  get bulkSelectEnabled() {
    return this.isDraftsRoute && this.args.stream?.content?.length > 0;
  }

  get showBulkSelectHelper() {
    return this.isDraftsRoute ? this.bulkSelectHelper : null;
  }

  get bulkActions() {
    if (this.isDraftsRoute) {
      return [
        {
          label: "drafts.bulk_delete",
          icon: "trash-can",
          action: this.bulkDeleteDrafts,
          class: "btn-danger",
        },
      ];
    }
    return [];
  }

  get filterClassName() {
    const filter = this.args.stream?.filter;

    if (filter) {
      return `filter-${filter.toString().replace(",", "-")}`;
    }
  }

  get usernamePath() {
    // We want the draft_username for the drafts route,
    // in-case you are editing a post that was created by another user
    // the draft username will show the post item to show the editing user
    if (this.isAnyDraftsRoute) {
      return "draft_username";
    }

    return "username";
  }

  get restorableHint() {
    const count = this.siteSettings.discarded_drafts_retention_days;
    return this.args.stream.retentionEnabled && count
      ? i18n("drafts.discarded.restore_hint", { count })
      : null;
  }

  @action
  updateBulkSelectPosts() {
    if (this.isDraftsRoute && this.args.stream?.content) {
      this.bulkSelectHelper.updatePosts(this.args.stream.content);
    }
  }

  @action
  async removeBookmark(userAction) {
    try {
      await Post.updateBookmark(userAction.get("post_id"), false);
      this.args.stream.remove(userAction);
    } catch (error) {
      popupAjaxError(error);
    }
  }

  @action
  async resumeDraft(item) {
    let draftData;
    if (item.discarded) {
      if (
        this.composer.model?.anyDirty &&
        !(await this.composer.cancelComposer())
      ) {
        return;
      }

      const previousComposer = this.composer.model;
      try {
        draftData = await Draft.restoreDiscarded(item.id);
      } catch (error) {
        popupAjaxError(error);
        return;
      }
      this.args.stream.remove(item);

      if (
        this.composer.model !== previousComposer ||
        this.composer.model?.anyDirty
      ) {
        this.toasts.success({
          duration: "short",
          data: { message: i18n("drafts.discarded.restored") },
        });
        return;
      }
    }

    if (this.composer.get("model.viewOpen")) {
      this.composer.close();
    }
    if (item.get("postUrl")) {
      DiscourseURL.routeTo(item.get("postUrl"));
    } else {
      try {
        draftData ??= await Draft.get(item.draft_key);
        const draft = draftData.draft || item.data;
        if (!draft) {
          return;
        }
        this.composer.open({
          draft,
          draftKey: item.draft_key,
          draftSequence: draftData.draft_sequence,
        });
      } catch (error) {
        popupAjaxError(error);
      }
    }
  }

  @action
  removeDraft(draft) {
    this.dialog.deleteConfirm({
      title: i18n(
        draft.discarded
          ? "drafts.delete_permanently_confirmation"
          : "drafts.remove_confirmation"
      ),
      message: draft.discarded ? null : this.restorableHint,
      didConfirm: async () => {
        try {
          if (draft.discarded) {
            await Draft.destroyDiscarded(draft.id);
          } else {
            await Draft.clear(draft.draft_key, draft.sequence);
          }
          this.args.stream.remove(draft);
        } catch (error) {
          popupAjaxError(error);
        }
      },
    });
  }

  @action
  async bulkDeleteDrafts(selectedDrafts) {
    const count = selectedDrafts.length;
    const hint = this.restorableHint;
    this.dialog.deleteConfirm({
      title: hint
        ? i18n("drafts.bulk_delete_message", { count })
        : i18n("drafts.bulk_delete_confirmation"),
      message: hint ?? i18n("drafts.bulk_delete_message", { count }),
      didConfirm: async () => {
        try {
          await Draft.bulkClear(selectedDrafts);

          // Batch DOM updates after successful bulk delete
          selectedDrafts.forEach((draft) => {
            this.args.stream.remove(draft);
          });

          // Clear the bulk selection after successful deletion
          this.showBulkSelectHelper?.clearAll();
        } catch (error) {
          popupAjaxError(error);
        }
      },
    });
  }

  @action
  async loadMore() {
    await this.args.stream.findItems();

    if (this.args.stream.canLoadMore === false) {
      return [];
    }

    return this.args.stream.content;
  }

  @action
  handleClick(event) {
    if (event.target.matches("details.disabled")) {
      event.preventDefault();
      return;
    }

    if (event.target.closest(".excerpt a")) {
      return ClickTrack.trackClick(event, getOwner(this));
    }
  }

  <template>
    <PostList
      class={{dConcatClass "user-stream" this.filterClassName}}
      @additionalItemClasses="user-stream-item"
      @bulkActions={{this.bulkActions}}
      @bulkSelectEnabled={{this.bulkSelectEnabled}}
      @bulkSelectHelper={{this.showBulkSelectHelper}}
      @fetchMorePosts={{this.loadMore}}
      @idPath="post_id"
      @isLoading={{@stream.loading}}
      @posts={{@stream.content}}
      @removeDraft={{this.removeDraft}}
      @resumeDraft={{this.resumeDraft}}
      @showUserInfo={{false}}
      @titlePath="titleHtml"
      @urlPath="postUrl"
      @usernamePath={{this.usernamePath}}
      {{on "click" this.handleClick}}
      {{didUpdate this.updateBulkSelectPosts @stream.content}}
    >
      <:abovePostItemHeader as |post|>
        <PluginOutlet
          @name="user-stream-item-above"
          @outletArgs={{lazyHash item=post}}
        />
      </:abovePostItemHeader>
      <:belowPostItemMetaData as |post|>
        <span>
          <PluginOutlet
            @name="user-stream-item-header"
            @outletArgs={{lazyHash item=post}}
          />
        </span>
      </:belowPostItemMetaData>
      <:abovePostItemExcerpt as |post|>
        <PostActionDescription
          @actionCode={{post.action_code}}
          @path={{post.action_code_path}}
          @username={{post.action_code_who}}
        />

        {{#each post.children as |child|}}
          <div class="user-stream-item-actions">
            {{dIcon child.icon class="icon"}}
            {{#each child.items as |grandChild|}}
              <a
                class="avatar-link"
                data-user-card={{grandChild.username}}
                href={{grandChild.userUrl}}
              >
                <div class="avatar-wrapper">
                  {{dAvatar
                    grandChild
                    imageSize="tiny"
                    extraClasses="actor"
                    ignoreTitle="true"
                    avatarTemplatePath="acting_avatar_template"
                  }}
                </div>
              </a>
              {{#if grandChild.edit_reason}}
                &mdash;
                <span class="edit-reason">{{grandChild.edit_reason}}</span>
              {{/if}}
            {{/each}}
          </div>
        {{/each}}
      </:abovePostItemExcerpt>

      <:belowPostItem as |post|>
        {{yield post to="bottom"}}
      </:belowPostItem>
    </PostList>
  </template>
}
