import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DButton from "discourse/ui-kit/d-button";
import { i18n } from "discourse-i18n";
import SuggestedEditsReviewModal from "discourse/plugins/discourse-suggested-edits/discourse/components/modal/suggested-edits-review";
import { openSuggestedEditComposer } from "discourse/plugins/discourse-suggested-edits/discourse/lib/open-suggested-edit-composer";
import { deleteSuggestedEdit } from "discourse/plugins/discourse-suggested-edits/discourse/lib/suggested-edits-api";

export default class SuggestedEditsBanners extends Component {
  @service siteSettings;
  @service modal;
  @service dialog;
  @service toasts;
  @service composer;

  get post() {
    return this.args.outletArgs.post;
  }

  get isFirstPost() {
    return (
      this.siteSettings.suggested_edits_enabled && this.post?.post_number === 1
    );
  }

  get ownPendingSuggestionId() {
    return this.post?.topic?.own_pending_suggested_edit_id;
  }

  get showOwnBanner() {
    return this.isFirstPost && this.ownPendingSuggestionId;
  }

  get reviewCount() {
    return this.post?.topic?.pending_suggested_edit_count;
  }

  get showReviewBanner() {
    return this.isFirstPost && this.reviewCount > 0;
  }

  @action
  async openRevise() {
    try {
      await openSuggestedEditComposer(this.composer, this.post);
    } catch (e) {
      popupAjaxError(e);
    }
  }

  @action
  withdraw() {
    const topic = this.post.topic;
    const id = topic.own_pending_suggested_edit_id;

    this.dialog.yesNoConfirm({
      message: i18n("discourse_suggested_edits.banner.withdraw_confirm"),
      didConfirm: async () => {
        try {
          await deleteSuggestedEdit(id);
          if (topic.own_pending_suggested_edit_id === id) {
            topic.set("own_pending_suggested_edit_id", null);
          }
          this.toasts.success({
            data: {
              message: i18n("discourse_suggested_edits.toast.withdrawn"),
            },
            duration: "short",
          });
        } catch (e) {
          popupAjaxError(e);
        }
      },
    });
  }

  @action
  openReview() {
    this.modal.show(SuggestedEditsReviewModal, {
      model: {
        post: this.post,
      },
    });
  }

  <template>
    {{#if this.showOwnBanner}}
      <div class="suggested-edits-banner --own">
        <div class="suggested-edits-banner__content">
          <span class="suggested-edits-banner__text">
            {{i18n "discourse_suggested_edits.banner.own_pending"}}
          </span>
        </div>
        <div class="suggested-edits-banner__actions">
          {{#if this.post.can_suggest_edit}}
            <DButton
              class="btn-default btn-small suggested-edits-banner__action"
              @action={{this.openRevise}}
              @label="discourse_suggested_edits.banner.edit"
            />
          {{/if}}
          <DButton
            class="btn-transparent --danger btn-small suggested-edits-banner__action"
            @action={{this.withdraw}}
            @label="discourse_suggested_edits.banner.withdraw"
          />
        </div>
      </div>
    {{/if}}

    {{#if this.showReviewBanner}}
      <div class="suggested-edits-banner --review">
        <div class="suggested-edits-banner__content">
          <span class="suggested-edits-banner__text">
            {{i18n
              "discourse_suggested_edits.banner.pending_review"
              count=this.reviewCount
            }}
          </span>
        </div>
        <div class="suggested-edits-banner__actions">
          <DButton
            class="btn-primary btn-small suggested-edits-banner__action"
            @action={{this.openReview}}
            @label="discourse_suggested_edits.banner.review"
          />
        </div>
      </div>
    {{/if}}

    {{yield}}
  </template>
}
