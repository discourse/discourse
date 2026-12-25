import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import DSegmentedControl from "discourse/components/d-segmented-control";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { afterRender } from "discourse/lib/decorators";
import KeyValueStore from "discourse/lib/key-value-store";
import DButton from "discourse/ui-kit/d-button";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DModal from "discourse/ui-kit/d-modal";
import dAvatar from "discourse/ui-kit/helpers/d-avatar";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dFormatDate from "discourse/ui-kit/helpers/d-format-date";
import I18n, { i18n } from "discourse-i18n";
import SuggestedEditChangeItem from "discourse/plugins/discourse-suggested-edits/discourse/components/suggested-edit-change-item";
import SuggestedEditContext from "discourse/plugins/discourse-suggested-edits/discourse/components/suggested-edit-context";
import SuggestedEditFullPost from "discourse/plugins/discourse-suggested-edits/discourse/components/suggested-edit-full-post";
import SuggestedEditOverview from "discourse/plugins/discourse-suggested-edits/discourse/components/suggested-edit-overview";
import SuggestedEditRenderedPreview, {
  unavailableNotice,
} from "discourse/plugins/discourse-suggested-edits/discourse/components/suggested-edit-rendered-preview";
import SuggestedEditStepper from "discourse/plugins/discourse-suggested-edits/discourse/components/suggested-edit-stepper";
import SuggestedEditsProgress from "discourse/plugins/discourse-suggested-edits/discourse/components/suggested-edits-progress";
import SuggestedEditsReviewFooter from "discourse/plugins/discourse-suggested-edits/discourse/components/suggested-edits-review-footer";
import SuggestedEditsStaleWarning from "discourse/plugins/discourse-suggested-edits/discourse/components/suggested-edits-stale-warning";
import confirmSafely from "discourse/plugins/discourse-suggested-edits/discourse/lib/confirm-safely";
import FullPostReview from "discourse/plugins/discourse-suggested-edits/discourse/lib/full-post-review";
import ReviewDecisions from "discourse/plugins/discourse-suggested-edits/discourse/lib/review-decisions";
import sanitizeRenderedPreview from "discourse/plugins/discourse-suggested-edits/discourse/lib/sanitize-rendered-preview";
import {
  applySuggestedEdit,
  dismissSuggestedEdit,
  fetchSuggestedEdit,
  fetchSuggestedEdits,
} from "discourse/plugins/discourse-suggested-edits/discourse/lib/suggested-edits-api";

const VIEW_MODE_KEY = "suggested-edits-view-mode";
const VIEW_MODE_ICONS = {
  "full-post": "far-file-lines",
  inline: "far-square",
  "side-by-side": "table-columns",
  source: "code",
};
const RESOLVED_NOTICES = {
  applied: "discourse_suggested_edits.review.resolved.applied",
  dismissed: "discourse_suggested_edits.review.resolved.dismissed",
  withdrawn: "discourse_suggested_edits.review.resolved.withdrawn",
};
const store = new KeyValueStore("discourse_suggested_edits_");

// Created once, as replacing an option also replaces its control and loses focus.
class ViewModeOption {
  #isDisabled;

  constructor(value, isDisabled) {
    this.value = value;
    this.icon = VIEW_MODE_ICONS[value];
    this.label = i18n(
      `discourse_suggested_edits.review.view_${value.replaceAll("-", "_")}`
    );
    this.class = `${value}-mode`;
    this.#isDisabled = isDisabled;
  }

  get disabled() {
    return this.#isDisabled(this.value);
  }
}

export default class SuggestedEditsReviewModal extends Component {
  static RENDERED_PREVIEW_TIMEOUT = 20000;

  @service a11y;
  @service capabilities;
  @service dialog;
  @service toasts;

  @tracked suggestions = [];
  @tracked currentIndex = 0;
  @tracked editingChangeId = null;
  @tracked loading = true;
  @tracked renderedPreviews = new Map();
  @tracked expandedGaps = new Map();
  @tracked submitting = false;
  @tracked loadingMore = false;
  // Suggestions after the loaded ones, as they are listed in pages.
  @tracked remainingCount = 0;
  @tracked viewMode = this.#storedViewMode() ?? "full-post";

  decisions = new ReviewDecisions();
  fullPostReview = new FullPostReview({
    a11y: this.a11y,
    decisions: this.decisions,
    dialog: this.dialog,
    source: this,
  });
  #previewRequests = new Map();
  #viewModeOptions = Object.keys(VIEW_MODE_ICONS).map(
    (value) => new ViewModeOption(value, (mode) => this.#isModeDisabled(mode))
  );

  constructor() {
    super(...arguments);
    this.#loadSuggestions();
  }

  get suggestion() {
    return this.suggestions[this.currentIndex];
  }

  get changes() {
    return this.suggestion?.changes || [];
  }

  get changesWithStatus() {
    return this.changes.map((c) => ({
      ...c,
      status: this.decisions.statuses.get(c.id) || "pending",
      editedAfterText: this.decisions.editedTexts.get(c.id),
      renderedPreview: this.renderedPreview?.changes?.get(c.id),
    }));
  }

  get previewItems() {
    return this.renderedPreview?.fullPost?.items ?? [];
  }

  get contextGaps() {
    const gaps = this.renderedPreview?.gaps;
    if (!this.renderedPreview?.available || !Array.isArray(gaps)) {
      return null;
    }

    const ids = new Set();
    const boundaries = new Set();
    for (const gap of gaps) {
      const index =
        gap.before_change_id === null
          ? this.changes.length
          : this.changes.findIndex(
              (change) => change.id === gap.before_change_id
            );
      const afterId = index > 0 ? this.changes[index - 1].id : null;
      if (
        index < 0 ||
        typeof gap.id !== "string" ||
        !gap.id ||
        typeof gap.raw !== "string" ||
        gap.after_change_id !== afterId ||
        ids.has(gap.id) ||
        boundaries.has(gap.before_change_id)
      ) {
        return null;
      }
      ids.add(gap.id);
      boundaries.add(gap.before_change_id);
    }

    return gaps;
  }

  get hasContextGaps() {
    return this.contextGaps !== null;
  }

  get reviewItems() {
    const gaps = new Map(
      (this.contextGaps ?? []).map((gap) => [gap.before_change_id, gap])
    );
    const expanded = this.expandedGaps.get(this.suggestion.id);
    const items = [];
    const addGap = (gap) => {
      if (gap) {
        items.push({
          key: `gap-${gap.id}`,
          gap,
          expanded: expanded?.has(gap.id),
        });
      }
    };

    this.changesWithStatus.forEach((change, index) => {
      addGap(gaps.get(change.id));
      items.push({ key: `change-${change.id}`, change, index });
    });
    addGap(gaps.get(null));
    return items;
  }

  get isStale() {
    return this.suggestion?.status === "stale";
  }

  get isResolved() {
    return Object.hasOwn(RESOLVED_NOTICES, this.suggestion?.status);
  }

  get isUnsupported() {
    return this.renderedPreview?.unavailableReason === "unsupported_post";
  }

  get isBusy() {
    return this.submitting || this.loadingMore;
  }

  get isReadOnly() {
    return (
      this.suggestion?.status === "pending" &&
      !this.suggestion.post_writable &&
      !this.isUnsupported
    );
  }

  get needsOtherReviewer() {
    return (
      this.suggestion?.status === "pending" &&
      this.suggestion.post_writable &&
      !this.suggestion.can_apply
    );
  }

  get isDecidable() {
    return (
      this.suggestion?.status === "pending" &&
      !this.isReadOnly &&
      !this.needsOtherReviewer &&
      !this.isUnsupported
    );
  }

  get decisionsDisabled() {
    return !this.isDecidable || this.isBusy;
  }

  get canReword() {
    return this.suggestion?.can_reword;
  }

  get resolvedNotice() {
    return i18n(RESOLVED_NOTICES[this.suggestion.status]);
  }

  get renderedPreview() {
    return this.renderedPreviews.get(this.suggestion?.id);
  }

  get showPreviewStatus() {
    const preview = this.renderedPreview;
    return preview?.loading || preview?.failed || preview?.unavailableReason;
  }

  get suggestionCount() {
    return this.suggestions.length + this.remainingCount;
  }

  get hasMultiple() {
    return this.suggestionCount > 1;
  }

  get navLabel() {
    return `${this.currentIndex + 1} / ${this.suggestionCount}`;
  }

  get prevDisabled() {
    return this.currentIndex === 0;
  }

  get nextDisabled() {
    return this.currentIndex >= this.suggestionCount - 1;
  }

  get prevNavDisabled() {
    return this.prevDisabled || this.isEditing || this.isBusy;
  }

  get nextNavDisabled() {
    return this.nextDisabled || this.isEditing || this.isBusy;
  }

  /** The decisions as the reviewer sees them, or null until that is known. */
  get counts() {
    if (this.showFullPost) {
      return this.fullPostReview.counts;
    }
    return this.isLoadingFullPost
      ? null
      : this.decisions.count(this.changes.map((change) => [change]));
  }

  get acceptedIds() {
    return this.changes
      .filter(({ id }) => this.decisions.statuses.get(id) === "accepted")
      .map(({ id }) => id);
  }

  get hasDecisions() {
    return this.decisions.statuses.size > 0 || this.isEditing;
  }

  get isEditing() {
    return this.editingChangeId !== null || this.fullPostReview.isEditing;
  }

  get applyDisabled() {
    return this.acceptAllDisabled || !this.acceptedIds.length;
  }

  get discardDisabled() {
    return this.isResolved || this.isEditing || this.isBusy;
  }

  get acceptAllDisabled() {
    return this.decisionsDisabled || this.isEditing || !this.counts;
  }

  // Two columns are too narrow on small screens, where the rendered view stays inline.
  get canShowSideBySide() {
    return this.capabilities.viewport.sm;
  }

  get isLoadingFullPost() {
    const preview = this.renderedPreview;
    return this.viewMode === "full-post" && preview?.loading && !preview.failed;
  }

  get hasFullPost() {
    const ids = this.previewItems.flatMap(({ changeIds }) => changeIds);
    return (
      ids.length > 0 &&
      ids.length === this.changes.length &&
      this.changes.every(({ id }) => ids.includes(id))
    );
  }

  get showFullPost() {
    // An editor open in another mode has to be closed there first.
    return (
      this.viewMode === "full-post" &&
      this.hasFullPost &&
      this.editingChangeId === null
    );
  }

  get effectiveViewMode() {
    if (this.viewMode === "full-post") {
      return this.showFullPost || this.isLoadingFullPost
        ? "full-post"
        : "inline";
    }
    if (!this.canShowSideBySide && this.viewMode === "side-by-side") {
      return "inline";
    }
    return this.viewMode;
  }

  get changeViewMode() {
    return !this.canShowSideBySide ||
      ["full-post", "inline"].includes(this.effectiveViewMode)
      ? "inline"
      : "side-by-side";
  }

  get viewModeOptions() {
    return this.#viewModeOptions.filter(
      ({ value }) => this.canShowSideBySide || value !== "side-by-side"
    );
  }

  @action
  toggleGap(gap) {
    const id = this.suggestion.id;
    const expanded = new Set(this.expandedGaps.get(id));
    if (expanded.has(gap.id)) {
      expanded.delete(gap.id);
    } else {
      expanded.add(gap.id);
    }
    const gaps = new Map(this.expandedGaps);
    gaps.set(id, expanded);
    this.expandedGaps = gaps;
  }

  @action
  setViewMode(viewMode) {
    this.fullPostReview.reset();
    this.viewMode = viewMode;
    store.set({ key: VIEW_MODE_KEY, value: viewMode });
  }

  @action
  updateStatus(change, status) {
    const newStatus =
      this.decisions.statuses.get(change.id) === status ? null : status;
    this.decisions.record(
      { type: newStatus ?? "undecided", changeId: change.id },
      [{ change, status: newStatus }]
    );
  }

  @action
  acceptAll() {
    if (this.showFullPost) {
      this.fullPostReview.acceptRemaining();
      return;
    }

    const undecided = this.changes.filter(
      ({ id }) => !this.decisions.statuses.has(id)
    );
    this.decisions.record(
      {
        type: "all_accepted",
        count: undecided.length,
        changeId: undecided[0].id,
      },
      undecided.map((change) => ({ change, status: "accepted" }))
    );
  }

  @action
  editChange(change) {
    this.editingChangeId = change.id;
  }

  @action
  saveEdit(change, newText) {
    this.decisions.record({ type: "accepted", changeId: change.id }, [
      { change, status: "accepted", text: newText },
    ]);
    this.editingChangeId = null;
  }

  @action
  cancelEdit() {
    this.editingChangeId = null;
  }

  @action
  retryRenderedPreview() {
    return this.#loadRenderedPreview();
  }

  @action
  confirmLosingDecisions() {
    if (!this.hasDecisions) {
      return true;
    }

    return confirmSafely(this.dialog, {
      message: i18n("discourse_suggested_edits.review.leave_confirm"),
      cancelLabel: i18n("discourse_suggested_edits.review.keep_reviewing"),
      confirmLabel: i18n("discourse_suggested_edits.review.leave"),
    });
  }

  @action
  async applyAccepted() {
    if (this.isBusy) {
      return;
    }

    const { applicable, remaining } = this.counts;
    if (remaining > 0) {
      const confirmed = await confirmSafely(this.dialog, {
        message: I18n.messageFormat(
          "discourse_suggested_edits.review.apply_undecided_MF",
          { applied: applicable, undecided: remaining }
        ),
        cancelLabel: i18n("discourse_suggested_edits.review.keep_reviewing"),
        confirmLabel: i18n("discourse_suggested_edits.review.apply_changes", {
          count: applicable,
        }),
      });
      // The suggestion can be refreshed or resolved while the dialog is open.
      if (this.isDestroying || this.applyDisabled) {
        return;
      }
      if (!confirmed) {
        if (this.showFullPost) {
          this.fullPostReview.returnToUndecided();
        }
        return;
      }
    }

    const { acceptedIds } = this;
    const overrides = {};
    for (const [changeId, text] of this.decisions.editedTexts) {
      if (acceptedIds.includes(changeId)) {
        overrides[changeId] = text;
      }
    }

    const id = this.suggestion.id;
    this.submitting = true;
    try {
      await applySuggestedEdit(id, acceptedIds, overrides);
      if (this.isDestroying) {
        return;
      }

      this.toasts.success({
        data: {
          message: i18n("discourse_suggested_edits.review.applied_success"),
        },
        duration: "short",
      });
      this.args.closeModal();
    } catch (e) {
      popupAjaxError(e);
    } finally {
      this.submitting = false;
    }
  }

  @action
  async dismiss() {
    if (this.isBusy) {
      return;
    }

    const id = this.suggestion.id;
    const confirmed = await confirmSafely(this.dialog, {
      message: i18n("discourse_suggested_edits.review.discard_confirm"),
      cancelLabel: i18n("cancel"),
      confirmLabel: i18n("discourse_suggested_edits.review.discard"),
      confirmClass: "btn-danger",
    });
    if (!confirmed || this.isDestroying || this.discardDisabled) {
      return;
    }

    this.submitting = true;
    try {
      await dismissSuggestedEdit(id);
      if (this.isDestroying) {
        return;
      }

      this.toasts.success({
        data: {
          message: i18n("discourse_suggested_edits.review.discarded_success"),
        },
        duration: "short",
      });

      if (this.currentIndex === this.suggestions.length - 1) {
        await this.#loadNextPage();
        if (this.isDestroying) {
          return;
        }
      }

      this.suggestions = this.suggestions.filter((s) => s.id !== id);
      if (this.suggestions.length === 0) {
        this.args.closeModal();
      } else {
        this.currentIndex = Math.min(
          this.currentIndex,
          this.suggestions.length - 1
        );
        this.#resetChangeStatuses();
        this.#loadRenderedPreview();
        this._restoreLostFocus();
      }
    } catch (e) {
      popupAjaxError(e);
    } finally {
      this.submitting = false;
    }
  }

  @action
  async nextSuggestion() {
    if (
      this.isBusy ||
      !(await this.confirmLosingDecisions()) ||
      this.isDestroying
    ) {
      return;
    }

    if (this.currentIndex === this.suggestions.length - 1) {
      await this.#loadNextPage();
    }

    if (!this.isDestroying && this.currentIndex < this.suggestions.length - 1) {
      this.currentIndex++;
      this.#resetChangeStatuses();
      this.#loadRenderedPreview();
    }
  }

  @action
  async prevSuggestion() {
    if (
      this.currentIndex > 0 &&
      (await this.confirmLosingDecisions()) &&
      !this.isDestroying
    ) {
      this.currentIndex--;
      this.#resetChangeStatuses();
      this.#loadRenderedPreview();
    }
  }

  async #loadSuggestions() {
    try {
      await this.#loadPage();
      if (!this.isDestroying && this.suggestions.length > 0) {
        this.#loadRenderedPreview();
      }
    } catch (e) {
      if (!this.isDestroying) {
        popupAjaxError(e);
      }
    } finally {
      this.loading = false;
    }
  }

  async #loadNextPage() {
    if (this.remainingCount === 0) {
      return;
    }

    this.loadingMore = true;
    try {
      await this.#loadPage(this.suggestions.at(-1).id);
    } catch (e) {
      if (!this.isDestroying) {
        popupAjaxError(e);
      }
    } finally {
      this.loadingMore = false;
    }
  }

  async #loadPage(afterId) {
    const result = await fetchSuggestedEdits(this.args.model.post.id, {
      afterId,
    });
    if (this.isDestroying) {
      return;
    }
    this.suggestions = [...this.suggestions, ...result.suggested_edits];
    this.remainingCount = result.remaining_count;
  }

  async #loadRenderedPreview() {
    const id = this.suggestion?.id;
    const cached = this.renderedPreviews.get(id);
    if (!id || (cached && (cached.loading || !cached.failed))) {
      return;
    }

    const request = {};
    this.#previewRequests.set(id, request);
    // A failed preview keeps its notice and retry control while it reloads.
    this.#setRenderedPreview(id, { ...cached, loading: true });

    let suggestion;
    let preview;
    try {
      const result = await fetchSuggestedEdit(id, {
        includeRenderedPreview: true,
        timeout: this.constructor.RENDERED_PREVIEW_TIMEOUT,
      });
      suggestion = result.suggested_edit;
      preview = await sanitizeRenderedPreview(suggestion?.rendered_preview);
    } catch (error) {
      preview = {
        available: false,
        failed: true,
        unavailableReason:
          error?.jqXHR?.status === 429 ? "rate_limited" : "error",
      };
    }

    if (this.isDestroying || this.#previewRequests.get(id) !== request) {
      return;
    }

    const focusWasInReview = Boolean(
      document.activeElement?.closest(".suggested-edits-review-modal")
    );
    const focusWasOnRetry = Boolean(
      document.activeElement?.closest(".suggested-edit-preview__retry")
    );
    const refreshed = suggestion && this.#refreshSuggestion(suggestion);
    this.#setRenderedPreview(id, preview);

    if (this.suggestion?.id !== id) {
      return;
    }

    // Decisions made against a replaced or unappliable record can't be applied.
    if (refreshed || this.isUnsupported) {
      this.#resetChangeStatuses();
    }

    if (preview.available && focusWasOnRetry) {
      this._restoreLostFocus();
    }

    let notice;
    if (refreshed) {
      notice = this.#refreshNotice();
    } else if (preview.failed || this.isUnsupported) {
      notice = unavailableNotice(preview.unavailableReason);
    }

    if (notice) {
      this.a11y.announce(notice, "polite");
      if (focusWasInReview) {
        this._restoreLostFocus();
      }
    }
  }

  #resetChangeStatuses() {
    this.decisions.reset();
    this.fullPostReview.reset();
    this.editingChangeId = null;
  }

  #isModeDisabled(mode) {
    if (mode === "full-post") {
      return (
        this.isEditing || (!this.hasFullPost && !this.renderedPreview?.loading)
      );
    }
    // Its editor closes along with the full post.
    return this.fullPostReview.isEditing;
  }

  #storedViewMode() {
    const stored = store.get(VIEW_MODE_KEY);
    return Object.hasOwn(VIEW_MODE_ICONS, stored) ? stored : null;
  }

  // Some status changes keep `updated_at`, so a new status also counts.
  #refreshSuggestion(updated) {
    const index = this.suggestions.findIndex((s) => s.id === updated.id);
    const current = this.suggestions[index];
    if (!current) {
      return false;
    }

    const updatedAt = Date.parse(updated.updated_at);
    const currentAt = Date.parse(current.updated_at);
    const changed =
      updatedAt > currentAt ||
      (updatedAt === currentAt && updated.status !== current.status);
    if (!changed) {
      return false;
    }

    const suggestions = [...this.suggestions];
    // The changes of a resolved suggestion are no longer sent.
    suggestions[index] = { ...current, ...updated };
    this.suggestions = suggestions;
    return true;
  }

  #refreshNotice() {
    if (this.isResolved) {
      return this.resolvedNotice;
    }

    return i18n(
      this.isStale
        ? "discourse_suggested_edits.review.stale_warning"
        : "discourse_suggested_edits.review.revised"
    );
  }

  #setRenderedPreview(id, preview) {
    const previews = new Map(this.renderedPreviews);
    previews.set(id, preview);
    this.renderedPreviews = previews;
  }

  // Removing the focused control moves focus to the body, and disabling it
  // does too once the browser next renders.
  @afterRender
  _restoreLostFocus() {
    const active = document.activeElement;
    if (active === document.body || active?.disabled) {
      const modal = document.querySelector(".suggested-edits-review-modal");
      (
        modal?.querySelector(
          ".suggested-edits-review-modal__resolved-notice, .suggested-edits-stale-warning, .suggested-edit-preview__fallback, .suggested-edit-preview__body, .suggested-edit-full-post__content"
        ) ?? modal?.querySelector(".d-modal__body")
      )?.focus();
    }
  }

  <template>
    <DModal
      class={{dConcatClass
        "suggested-edits-review-modal"
        (if (eq this.changeViewMode "side-by-side") "--side-by-side")
      }}
      @beforeClose={{this.confirmLosingDecisions}}
      @closeModal={{@closeModal}}
      @title={{i18n "discourse_suggested_edits.modal.review_title"}}
    >
      <:belowHeader>
        {{#if this.showFullPost}}
          <SuggestedEditsProgress @counts={{this.counts}} />
        {{/if}}
      </:belowHeader>
      <:body>
        {{#if this.loading}}
          <DConditionalLoadingSpinner @condition={{true}} />
        {{else if this.suggestion}}
          <div class="suggested-edits-review-modal__meta">
            <span class="suggested-edits-review-modal__author">
              {{dAvatar this.suggestion.user imageSize="small"}}
              <span class="suggested-edits-review-modal__author-name username">
                {{this.suggestion.user.username}}
              </span>
            </span>
            <span class="suggested-edits-review-modal__date">
              {{dFormatDate this.suggestion.created_at}}
            </span>
            {{#if this.hasMultiple}}
              <span class="suggested-edits-review-modal__nav">
                <DButton
                  class="btn-flat btn-small"
                  @action={{this.prevSuggestion}}
                  @disabled={{this.prevNavDisabled}}
                  @icon="chevron-left"
                  @title="discourse_suggested_edits.review.previous"
                />
                <span class="suggested-edits-review-modal__nav-label">
                  {{this.navLabel}}
                </span>
                <DButton
                  class="btn-flat btn-small"
                  @action={{this.nextSuggestion}}
                  @disabled={{this.nextNavDisabled}}
                  @icon="chevron-right"
                  @title="discourse_suggested_edits.review.next"
                />
              </span>
            {{/if}}
            <DSegmentedControl
              aria-label={{i18n "discourse_suggested_edits.review.view_mode"}}
              class="suggested-edits-review-modal__view-modes"
              @items={{this.viewModeOptions}}
              @name="suggested-edits-view-mode"
              @onSelect={{this.setViewMode}}
              @value={{this.effectiveViewMode}}
            />
          </div>

          {{#if this.suggestion.reason}}
            <p class="suggested-edits-review-modal__reason">
              <strong>{{i18n
                  "discourse_suggested_edits.review.reason"
                }}:</strong>
              {{this.suggestion.reason}}
            </p>
          {{/if}}

          {{#if this.isStale}}
            <SuggestedEditsStaleWarning
              @disabled={{this.discardDisabled}}
              @onDismiss={{this.dismiss}}
            />
          {{else if this.isResolved}}
            <div
              class="suggested-edits-review-modal__resolved-notice alert alert-info"
              tabindex="-1"
            >
              {{this.resolvedNotice}}
            </div>
          {{else if this.isReadOnly}}
            <div
              class="suggested-edits-review-modal__read-only-notice alert alert-info"
            >
              {{i18n "discourse_suggested_edits.review.read_only"}}
            </div>
          {{else if this.needsOtherReviewer}}
            <div
              class="suggested-edits-review-modal__own-notice alert alert-info"
            >
              {{i18n "discourse_suggested_edits.review.needs_other_reviewer"}}
            </div>
          {{/if}}

          {{#if this.showPreviewStatus}}
            <SuggestedEditRenderedPreview
              @loading={{this.renderedPreview.loading}}
              @onRetry={{this.retryRenderedPreview}}
              @preview={{this.renderedPreview}}
            />
          {{/if}}

          {{#if this.showFullPost}}
            <SuggestedEditFullPost
              @html={{this.renderedPreview.fullPost.html}}
              @review={{this.fullPostReview}}
            />
          {{else if (not this.isLoadingFullPost)}}
            <div class="suggested-edits-review-modal__changes">
              {{#each this.reviewItems key="key" as |item|}}
                {{#if item.gap}}
                  <SuggestedEditContext
                    @expanded={{item.expanded}}
                    @gap={{item.gap}}
                    @onToggle={{fn this.toggleGap item.gap}}
                    @viewMode={{this.effectiveViewMode}}
                  />
                {{else}}
                  <SuggestedEditChangeItem
                    @canReword={{this.canReword}}
                    @change={{item.change}}
                    @disabled={{this.decisionsDisabled}}
                    @editedAfterText={{item.change.editedAfterText}}
                    @index={{item.index}}
                    @isAnyEditing={{this.isEditing}}
                    @isEditing={{eq this.editingChangeId item.change.id}}
                    @onAccept={{fn this.updateStatus item.change "accepted"}}
                    @onCancelEdit={{this.cancelEdit}}
                    @onEdit={{fn this.editChange item.change}}
                    @onReject={{fn this.updateStatus item.change "rejected"}}
                    @onSaveEdit={{fn this.saveEdit item.change}}
                    @renderedPreview={{item.change.renderedPreview}}
                    @sourceViewMode={{this.changeViewMode}}
                    @status={{item.change.status}}
                    @suppressContext={{this.hasContextGaps}}
                    @viewMode={{this.effectiveViewMode}}
                  />
                {{/if}}
              {{/each}}
            </div>
          {{/if}}
        {{else}}
          <p>{{i18n "discourse_suggested_edits.review.no_suggestions"}}</p>
        {{/if}}
      </:body>
      <:aboveFooter>
        {{#if this.showFullPost}}
          <SuggestedEditOverview @review={{this.fullPostReview}} />
          <SuggestedEditStepper
            @canDecide={{this.isDecidable}}
            @canReword={{this.canReword}}
            @disabled={{this.decisionsDisabled}}
            @review={{this.fullPostReview}}
          />
        {{/if}}
      </:aboveFooter>
      <:footer>
        {{#if this.suggestion}}
          <SuggestedEditsReviewFooter
            @acceptAllDisabled={{this.acceptAllDisabled}}
            @applyDisabled={{this.applyDisabled}}
            @canDecide={{this.isDecidable}}
            @counts={{this.counts}}
            @discardDisabled={{this.discardDisabled}}
            @isEditing={{this.isEditing}}
            @onAcceptAll={{this.acceptAll}}
            @onApply={{this.applyAccepted}}
            @onDiscard={{this.dismiss}}
            @onNextUndecided={{if
              this.showFullPost
              this.fullPostReview.selectNextUndecided
            }}
          />
        {{/if}}
      </:footer>
    </DModal>
  </template>
}
