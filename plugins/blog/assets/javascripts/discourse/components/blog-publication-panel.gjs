import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import DMenu from "discourse/float-kit/components/d-menu";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import EmbedMode from "discourse/lib/embed-mode";
import { longDate } from "discourse/lib/formatter";
import DiscourseURL from "discourse/lib/url";
import DButton from "discourse/ui-kit/d-button";
import DComboButton from "discourse/ui-kit/d-combo-button";
import DDropdownMenu from "discourse/ui-kit/d-dropdown-menu";
import DFlashMessage from "discourse/ui-kit/d-flash-message";
import dAgeWithTooltip from "discourse/ui-kit/helpers/d-age-with-tooltip";
import { i18n } from "discourse-i18n";
import BlogArticleSettings from "./modal/blog-article-settings.gjs";
import BlogReviews from "./modal/blog-reviews.gjs";
import BlogSchedule from "./modal/blog-schedule.gjs";

const FeedbackEntry = <template>
  <li class="blog-publication-panel__feedback-entry">
    <div class="blog-publication-panel__feedback-meta">
      <strong>{{or @entry.name (i18n "blog.review.anonymous")}}</strong>
      {{#if @entry.email}}
        <span
          class="blog-publication-panel__feedback-email"
        >{{@entry.email}}</span>
      {{/if}}
      <span aria-hidden="true" class="blog-publication-panel__sep">·</span>
      {{dAgeWithTooltip @entry.created_at}}
      <span aria-hidden="true" class="blog-publication-panel__sep">·</span>
      <span class="blog-publication-panel__feedback-review">{{if
          @entry.review.label
          @entry.review.label
          (i18n "blog.review.untitled")
        }}</span>
    </div>
    <p class="blog-publication-panel__feedback-message">{{@entry.message}}</p>
  </li>
</template>;

export default class BlogPublicationPanel extends Component {
  @service appEvents;
  @service currentUser;
  @service dialog;
  @service modal;
  @service toasts;

  @tracked busy = false;
  @tracked diff;
  @tracked diffOpen = false;
  @tracked feedback;
  @tracked feedbackLatestVersion;
  @tracked feedbackMore = false;
  @tracked feedbackOpen = false;
  @tracked olderFeedbackOpen = false;
  #feedbackPage = 0;
  #replaced;
  @tracked _publication;

  constructor() {
    super(...arguments);
    this.appEvents.on("composer:edited-post", this, this.refresh);
    this.appEvents.on("blog:topic-edited", this, this.refreshTopic);
  }

  willDestroy() {
    super.willDestroy(...arguments);
    this.appEvents.off("composer:edited-post", this, this.refresh);
    this.appEvents.off("blog:topic-edited", this, this.refreshTopic);
  }

  get publication() {
    // A topic reload replaces the serialized entry, which supersedes any locally applied mutation.
    const override = this._publication;
    const base = this.args.outletArgs.model.blog_publication;
    return base && base === this.#replaced ? override : base;
  }

  get visible() {
    return !!this.publication && !EmbedMode.enabled;
  }

  get isDiscussion() {
    return this.publication.role === "discussion";
  }

  // The topic's owner is already credited as the author.
  get coAuthorExclusions() {
    const owner = this.args.outletArgs.model.details?.created_by?.username;
    return owner ? [owner] : [];
  }

  get status() {
    return this.publication.status;
  }

  get statusClass() {
    return `--${this.status.replaceAll("_", "-")}`;
  }

  get badge() {
    if (this.publication.awaiting_approval) {
      return i18n("blog.panel.needs_approval");
    }
    return i18n(`blog.panel.badge.${this.status}`);
  }

  get headline() {
    if (this.status === "scheduled") {
      // The badge already says it is scheduled, and the date alone fits beside it.
      const date = moment(this.publication.scheduled_at);
      const format = date.isSame(moment(), "year")
        ? "blog.panel.scheduled_date"
        : "blog.panel.scheduled_date_with_year";
      return date.format(i18n(format));
    }
    return i18n(`blog.panel.headline.${this.status}`);
  }

  get scheduledBy() {
    const username = this.publication.scheduled_by;
    if (!username) {
      return;
    }
    return username === this.currentUser.username
      ? i18n("blog.panel.scheduled_by_you")
      : i18n("blog.panel.scheduled_by", { user: username });
  }

  // Always relative ("6 days ago"); the exact time is in the tooltip.
  get lastUpdatedAgo() {
    return moment(this.publication.draft_updated_at).fromNow();
  }

  get lastUpdatedDate() {
    return longDate(new Date(this.publication.draft_updated_at));
  }

  get publishedDate() {
    return longDate(
      new Date(
        this.publication.last_published_at || this.publication.published_at
      )
    );
  }

  get changedFields() {
    // A pending submission is shown as "Needs approval", not as a changed field.
    const fields = this.publication.changes
      .filter((field) => field !== "revision")
      .map((field) => i18n(`blog.panel.change.${field}`))
      .join(", ");
    return fields.charAt(0).toLocaleUpperCase() + fields.slice(1);
  }

  get hasPendingChanges() {
    return this.publication.published && this.publication.changes.length > 0;
  }

  get canShowDiff() {
    return (
      this.hasPendingChanges &&
      this.publication.changes.some((field) =>
        ["title", "body"].includes(field)
      )
    );
  }

  get currentFeedback() {
    return (this.feedback ?? []).filter((entry) => !this.#isOlder(entry));
  }

  get olderFeedback() {
    return (this.feedback ?? []).filter((entry) => this.#isOlder(entry));
  }

  get hasReviews() {
    return (
      this.publication.review_feedback_count > 0 ||
      this.publication.active_review_links > 0
    );
  }

  get isScheduled() {
    return this.status === "scheduled";
  }

  get previewUrl() {
    return this.isScheduled
      ? this.publication.scheduled_revision.preview_url
      : this.publication.preview_url;
  }

  get canSharePreview() {
    return !!this.publication.source_topic_id;
  }

  get previewLinksLabel() {
    return this.hasReviews
      ? "blog.panel.manage_preview_links"
      : "blog.panel.share_for_review";
  }

  get canRelease() {
    if (this.isScheduled) {
      return this.publication.can_publish;
    }
    return !this.publication.published || this.hasPendingChanges;
  }

  get primaryLabel() {
    if (!this.publication.can_publish) {
      return "blog.panel.submit";
    }
    return this.hasPendingChanges && !this.isScheduled
      ? "blog.panel.publish_changes"
      : "blog.panel.publish_now";
  }

  // A menu left open would sit on top of the dialog its item opens.
  @action
  async fromMenu(menu, run) {
    await menu.close();
    return run();
  }

  @action
  release() {
    if (this.isScheduled) {
      return this.publishRevision(this.publication.scheduled_revision);
    }
    return this.publication.can_publish ? this.publish() : this.submit();
  }

  @action
  openSettings() {
    this.modal.show(BlogArticleSettings, {
      model: {
        publication: this.publication,
        coAuthorExclusions: this.coAuthorExclusions,
        onSave: this.saveSettings,
      },
    });
  }

  @action
  async toggleDiff() {
    if (!this.diffOpen && !this.diff) {
      this.busy = true;
      try {
        this.diff = await ajax(this.#url("/changes"));
      } catch (error) {
        popupAjaxError(error);
        return;
      } finally {
        this.busy = false;
      }
    }
    this.diffOpen = !this.diffOpen;
  }

  @action
  async toggleFeedback() {
    if (!this.feedbackOpen && !this.feedback) {
      if (!(await this.#loadFeedback(0))) {
        return;
      }
    }
    this.feedbackOpen = !this.feedbackOpen;
  }

  @action
  toggleOlderFeedback() {
    this.olderFeedbackOpen = !this.olderFeedbackOpen;
  }

  @action
  loadMoreFeedback() {
    return this.#loadFeedback(this.#feedbackPage + 1);
  }

  @action
  refreshTopic(topicId) {
    if (topicId === this.args.outletArgs.model.id) {
      return this.refresh();
    }
  }

  @action
  async refresh() {
    if (!this.publication) {
      return;
    }
    try {
      this.#apply(await ajax(this.#url("")));
    } catch (error) {
      popupAjaxError(error);
    }
  }

  @action
  publish() {
    const correction = this.hasPendingChanges;
    this.dialog.confirm({
      message: i18n(
        correction
          ? "blog.panel.publish_correction_confirm"
          : "blog.panel.publish_confirm",
        { title: this.publication.title }
      ),
      didConfirm: async () => {
        const openLinks = this.publication.active_review_links;
        if (await this.#mutate("/publish")) {
          this.#announcePublished(openLinks);
        }
      },
    });
  }

  @action
  async publishRevision(revision) {
    if (this.publication.approved_revision?.id !== revision.id) {
      if (!(await this.#mutate("/approve", { revision_id: revision.id }))) {
        return;
      }
    }
    const openLinks = this.publication.active_review_links;
    if (await this.#mutate("/publish", { revision_id: revision.id })) {
      this.#announcePublished(openLinks);
    }
  }

  @action
  submit() {
    return this.#mutate("/submit");
  }

  @action
  openSchedule() {
    this.modal.show(BlogSchedule, {
      model: {
        onSchedule: this.schedule,
        scheduledAt: this.publication.scheduled_at,
      },
    });
  }

  @action
  async schedule(scheduledAt) {
    // Scheduling freezes the draft as it is now, so it goes through submission and approval first.
    const submitted = await this.#mutate("/submit");
    if (!submitted) {
      return false;
    }
    const revisionId = submitted.submitted_revision.id;
    if (!(await this.#mutate("/approve", { revision_id: revisionId }))) {
      return false;
    }
    return this.#mutate("/schedule", {
      revision_id: revisionId,
      scheduled_at: new Date(scheduledAt).toISOString(),
    });
  }

  @action
  cancelSchedule() {
    return this.#mutate("/schedule", {}, "DELETE");
  }

  @action
  unpublish() {
    this.dialog.confirm({
      message: i18n("blog.unpublish_confirm"),
      didConfirm: () => this.#mutate("", {}, "DELETE"),
    });
  }

  @action
  saveSettings(data) {
    // The URL only previews the upload; the server stores its id.
    const settings = { ...data };
    delete settings.cover_url;
    return this.#mutate(
      "",
      {
        publication: {
          ...settings,
          // Form encoding drops empty arrays, so clearing the list needs a string.
          co_authors: (data.co_authors || []).join(","),
          author: data.author?.[0] || "",
        },
      },
      "PUT"
    );
  }

  @action
  async shareForReview() {
    const result = await this.modal.show(BlogReviews, {
      model: { topicId: this.publication.source_topic_id, draft: true },
    });
    // Links may have been issued or revoked while the modal was open.
    await this.refresh();
    if (result?.showFeedback) {
      await this.toggleFeedback();
    }
  }

  @action
  async editPrivately() {
    let url = this.publication.source_url;
    if (!url) {
      const result = await this.#mutate("/prepare");
      if (!result) {
        return;
      }
      url = result.source_url;
    }
    DiscourseURL.routeTo(url);
  }

  #url(suffix) {
    return `/blog-editor/publications/${this.publication.id}${suffix}.json`;
  }

  async #loadFeedback(page) {
    this.busy = true;
    try {
      const result = await ajax(
        `/blog-editor/publications/${this.publication.source_topic_id}/feedback.json`,
        { data: { page } }
      );
      this.feedback = page
        ? [...this.feedback, ...result.feedback]
        : result.feedback;
      this.feedbackLatestVersion = result.latest_version;
      this.feedbackMore = result.more;
      this.#feedbackPage = page;
      return true;
    } catch (error) {
      popupAjaxError(error);
      return false;
    } finally {
      this.busy = false;
    }
  }

  // Publishing ends a review round, and so does a newer version of the draft.
  #isOlder(entry) {
    const publishedAt = this.publication.last_published_at;
    if (publishedAt && new Date(entry.created_at) <= new Date(publishedAt)) {
      return true;
    }
    return (
      this.feedbackLatestVersion != null &&
      entry.review.post_version < this.feedbackLatestVersion
    );
  }

  async #mutate(suffix, data = {}, type = "POST") {
    this.busy = true;
    try {
      const entry =
        (await ajax(this.#url(suffix), { type, data })) ||
        (await ajax(this.#url("")));
      this.#apply(entry);
      return entry;
    } catch (error) {
      popupAjaxError(error);
      return false;
    } finally {
      this.busy = false;
    }
  }

  #apply(entry) {
    // The editor endpoints do not know which topic is being viewed, so the role is kept.
    const { role } = this.publication;
    this.#replaced = this.args.outletArgs.model.blog_publication;
    this._publication = { ...entry, role };
    this.diff = null;
    this.diffOpen = false;
    this.feedback = null;
    this.feedbackOpen = false;
    this.olderFeedbackOpen = false;
  }

  // Publishing closes the draft's preview links, so say so rather than leaving them looking revoked.
  #announcePublished(closedLinks) {
    this.toasts.success({
      data: {
        message: closedLinks
          ? i18n("blog.panel.published_closed_links", { count: closedLinks })
          : i18n("blog.panel.published"),
      },
    });
  }

  <template>
    {{#if this.visible}}
      {{#if this.isDiscussion}}
        <div class="blog-discussion-banner">
          <span
            class="blog-discussion-banner__badge
              {{if this.publication.live '--live' '--unpublished'}}"
          >{{i18n
              (if
                this.publication.live
                "blog.panel.discussion.live"
                "blog.panel.discussion.not_live"
              )
            }}</span>
          <p class="blog-discussion-banner__text">
            {{#if this.publication.live}}
              {{i18n "blog.panel.discussion.intro"}}
            {{else}}
              {{i18n "blog.panel.discussion.intro_not_live"}}
            {{/if}}
            {{#unless this.publication.source_url}}
              {{i18n "blog.panel.discussion.no_working_copy"}}
            {{/unless}}
          </p>
          <DButton
            class="btn-default blog-discussion-banner__edit"
            @action={{this.editPrivately}}
            @disabled={{this.busy}}
            @label="blog.panel.discussion.edit_privately"
          />
        </div>
      {{else}}
        <section
          aria-label={{i18n "blog.panel.aria_label"}}
          class="blog-publication-panel {{this.statusClass}}"
        >
          <div class="blog-publication-panel__summary">
            <div class="blog-publication-panel__status">
              <span
                class="blog-publication-panel__badge {{this.statusClass}}"
              >{{this.badge}}</span>
              <span
                class="blog-publication-panel__headline"
              >{{this.headline}}</span>
            </div>
            {{#if (eq this.status "draft")}}
              {{#if this.publication.draft_updated_at}}
                <p
                  class="blog-publication-panel__meta blog-publication-panel__last-updated"
                  title={{this.lastUpdatedDate}}
                >{{i18n "blog.panel.last_updated" age=this.lastUpdatedAgo}}</p>
              {{/if}}
            {{else}}
              <p class="blog-publication-panel__meta">
                {{#if this.isScheduled}}
                  {{#if this.scheduledBy}}
                    {{this.scheduledBy}}
                    <span
                      aria-hidden="true"
                      class="blog-publication-panel__sep"
                    >·</span>
                  {{/if}}
                  {{i18n "blog.panel.scheduled_notice"}}
                {{else if (eq this.status "unpublished")}}
                  {{i18n "blog.panel.last_published" date=this.publishedDate}}
                  <span
                    aria-hidden="true"
                    class="blog-publication-panel__sep"
                  >·</span>
                  {{i18n "blog.panel.unpublished_notice"}}
                {{else}}
                  {{i18n "blog.panel.published_as" date=this.publishedDate}}
                  {{#if this.publication.edits_since_publish}}
                    <span
                      aria-hidden="true"
                      class="blog-publication-panel__sep"
                    >·</span>
                    {{i18n
                      "blog.panel.edits_since"
                      count=this.publication.edits_since_publish
                    }}
                  {{/if}}
                  <span
                    aria-hidden="true"
                    class="blog-publication-panel__sep"
                  >·</span>
                  <a
                    class="blog-publication-panel__view-live"
                    href={{this.publication.url}}
                    rel="noopener noreferrer"
                    target="_blank"
                  >{{i18n "blog.panel.view_live"}}</a>
                {{/if}}
              </p>
            {{/if}}
          </div>

          <div class="blog-publication-panel__actions">
            <DButton
              class="btn-default blog-publication-panel__settings"
              @action={{this.openSettings}}
              @disabled={{this.busy}}
              @icon="gear"
              @label="blog.panel.settings"
            />
            <DComboButton
              class="blog-publication-panel__preview-group"
              @btnTypeClass="btn-default"
              @hasMenu={{this.canSharePreview}}
              as |combo|
            >
              <combo.Button
                class="blog-publication-panel__preview"
                rel="noopener noreferrer"
                target="_blank"
                @href={{this.previewUrl}}
                @icon="eye"
                @label="blog.panel.preview"
              />
              <combo.Menu
                class="blog-publication-panel__preview-menu-trigger"
                @identifier="blog-preview-menu"
                @modalForMobile={{true}}
                @title={{i18n "blog.panel.preview_options"}}
                as |menu|
              >
                <DDropdownMenu as |dropdown|>
                  <dropdown.item>
                    <DButton
                      class="btn-transparent blog-publication-panel__share-for-review"
                      @action={{fn this.fromMenu menu this.shareForReview}}
                      @icon="link"
                      @label={{this.previewLinksLabel}}
                    />
                  </dropdown.item>
                </DDropdownMenu>
              </combo.Menu>
            </DComboButton>
            {{#if this.canRelease}}
              <DComboButton
                class="blog-publication-panel__primary"
                @btnTypeClass="btn-primary"
                @hasMenu={{this.publication.can_publish}}
                as |combo|
              >
                <combo.Button
                  class="blog-publication-panel__publish"
                  @action={{this.release}}
                  @disabled={{this.busy}}
                  @label={{this.primaryLabel}}
                />
                <combo.Menu
                  class="blog-publication-panel__menu-trigger"
                  @identifier="blog-publish-menu"
                  @modalForMobile={{true}}
                  @title={{i18n "blog.panel.more_options"}}
                  as |menu|
                >
                  <DDropdownMenu as |dropdown|>
                    {{#if this.isScheduled}}
                      <dropdown.item>
                        <DButton
                          class="btn-transparent blog-publication-panel__reschedule"
                          @action={{fn this.fromMenu menu this.openSchedule}}
                          @icon="far-clock"
                          @label="blog.panel.reschedule"
                        />
                      </dropdown.item>
                      <dropdown.item>
                        <DButton
                          class="btn-transparent blog-publication-panel__cancel-schedule"
                          @action={{fn this.fromMenu menu this.cancelSchedule}}
                          @icon="xmark"
                          @label="blog.panel.cancel_schedule"
                        />
                      </dropdown.item>
                    {{else}}
                      <dropdown.item>
                        <DButton
                          class="btn-transparent blog-publication-panel__menu-schedule"
                          @action={{fn this.fromMenu menu this.openSchedule}}
                          @icon="calendar-days"
                          @label="blog.panel.schedule"
                        />
                      </dropdown.item>
                      <dropdown.item>
                        <DButton
                          class="btn-transparent blog-publication-panel__menu-submit"
                          @action={{fn this.fromMenu menu this.submit}}
                          @icon="user-check"
                          @label="blog.panel.ask_for_approval"
                        />
                      </dropdown.item>
                      {{#if this.publication.published}}
                        <dropdown.divider />
                        <dropdown.item>
                          <DButton
                            class="btn-transparent blog-publication-panel__unpublish"
                            @action={{fn this.fromMenu menu this.unpublish}}
                            @icon="eye-slash"
                            @label="blog.unpublish"
                          />
                        </dropdown.item>
                      {{/if}}
                    {{/if}}
                  </DDropdownMenu>
                </combo.Menu>
              </DComboButton>
            {{else if this.publication.can_publish}}
              {{! Nothing differs from the live article, so no publishing actions are offered. }}
              <DMenu
                class="btn-default blog-publication-panel__options"
                @disabled={{this.busy}}
                @icon="ellipsis-vertical"
                @identifier="blog-publish-menu"
                @modalForMobile={{true}}
                @placement="bottom-end"
                @title={{i18n "blog.panel.more_options"}}
              >
                <:content as |menu|>
                  <DDropdownMenu as |dropdown|>
                    <dropdown.item>
                      <DButton
                        class="btn-transparent blog-publication-panel__unpublish"
                        @action={{fn this.fromMenu menu this.unpublish}}
                        @icon="eye-slash"
                        @label="blog.unpublish"
                      />
                    </dropdown.item>
                  </DDropdownMenu>
                </:content>
              </DMenu>
            {{/if}}
          </div>

          {{#if this.hasPendingChanges}}
            <div class="blog-publication-panel__changes">
              <div class="blog-publication-panel__changes-header">
                <span class="blog-publication-panel__changes-title">{{i18n
                    "blog.panel.changes_title"
                  }}</span>
                {{#if this.canShowDiff}}
                  <DButton
                    aria-expanded={{if this.diffOpen "true" "false"}}
                    class="btn-flat blog-publication-panel__toggle-diff"
                    @action={{this.toggleDiff}}
                    @disabled={{this.busy}}
                    @label={{if
                      this.diffOpen
                      "blog.panel.hide_diff"
                      "blog.panel.show_diff"
                    }}
                  />
                {{/if}}
              </div>
              {{#if this.changedFields}}
                <p class="blog-publication-panel__changed">{{i18n
                    "blog.panel.changed"
                    fields=this.changedFields
                  }}</p>
              {{/if}}
              {{#if this.diffOpen}}
                {{#if this.diff.diff_error}}
                  <p class="blog-publication-panel__diff-error">{{i18n
                      "blog.panel.diff_error"
                    }}</p>
                {{else}}
                  {{#if this.diff.title_diff_html}}
                    <div class="blog-publication-panel__diff --title">
                      {{trustHTML this.diff.title_diff_html}}
                    </div>
                  {{/if}}
                  <div class="blog-publication-panel__diff">
                    {{trustHTML this.diff.diff_html}}
                  </div>
                {{/if}}
              {{/if}}
            </div>
          {{/if}}

          {{#if this.hasReviews}}
            <div class="blog-publication-panel__reviews">
              <span class="blog-publication-panel__reviews-title">
                {{#if this.publication.review_feedback_count}}
                  <DButton
                    aria-expanded={{if this.feedbackOpen "true" "false"}}
                    class="btn-flat blog-publication-panel__toggle-feedback"
                    @action={{this.toggleFeedback}}
                    @disabled={{this.busy}}
                    @icon={{if
                      this.feedbackOpen
                      "chevron-down"
                      "chevron-right"
                    }}
                    @label={{if
                      this.feedbackOpen
                      "blog.panel.feedback.hide"
                      "blog.panel.feedback.show"
                    }}
                  />
                {{else}}
                  {{i18n "blog.panel.feedback.none"}}
                {{/if}}
              </span>
              {{#if this.feedbackOpen}}
                {{#if this.currentFeedback.length}}
                  <p class="blog-publication-panel__feedback-notice">{{i18n
                      "blog.review.unverified"
                    }}</p>
                {{/if}}
                {{#if this.currentFeedback.length}}
                  <ul class="blog-publication-panel__feedback">
                    {{#each this.currentFeedback key="id" as |entry|}}
                      <FeedbackEntry @entry={{entry}} />
                    {{/each}}
                  </ul>
                {{else}}
                  <p class="blog-publication-panel__no-new-feedback">{{i18n
                      "blog.panel.feedback.no_new"
                    }}</p>
                {{/if}}
                {{#if this.olderFeedback.length}}
                  <DButton
                    aria-expanded={{if this.olderFeedbackOpen "true" "false"}}
                    class="btn-flat blog-publication-panel__toggle-older-feedback"
                    @action={{this.toggleOlderFeedback}}
                    @icon={{if
                      this.olderFeedbackOpen
                      "chevron-down"
                      "chevron-right"
                    }}
                    @translatedLabel={{if
                      this.olderFeedbackOpen
                      (i18n "blog.panel.feedback.hide_older")
                      (i18n
                        "blog.panel.feedback.show_older"
                        count=this.olderFeedback.length
                      )
                    }}
                  />
                  {{#if this.olderFeedbackOpen}}
                    <ul
                      class="blog-publication-panel__feedback blog-publication-panel__older-feedback"
                    >
                      {{#each this.olderFeedback key="id" as |entry|}}
                        <FeedbackEntry @entry={{entry}} />
                      {{/each}}
                    </ul>
                  {{/if}}
                {{/if}}
                {{#if this.feedbackMore}}
                  <DButton
                    class="btn-flat blog-publication-panel__more-feedback"
                    @action={{this.loadMoreFeedback}}
                    @disabled={{this.busy}}
                    @label="blog.load_more"
                  />
                {{/if}}
              {{/if}}
            </div>
          {{/if}}

          {{#if this.publication.schedule_error}}
            <div class="blog-publication-panel__error">
              <DFlashMessage
                @flash={{this.publication.schedule_error}}
                @type="error"
              />
            </div>
          {{/if}}

        </section>
      {{/if}}
    {{/if}}
  </template>
}
