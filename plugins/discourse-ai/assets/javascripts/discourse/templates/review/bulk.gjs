import ReviewableNav from "discourse/components/reviewable/nav";
import DButton from "discourse/ui-kit/d-button";
import { i18n } from "discourse-i18n";
import AiReviewBulk from "../../components/ai-review-bulk.gjs";
import AiReviewScanSummary from "../../components/ai-review-scan-summary.gjs";

export default <template>
  <ReviewableNav />
  <AiReviewBulk
    @canRescan={{and @model.summary.scanned (not @model.summary.blocker)}}
    @eligibleOnly={{@controller.eligible_only}}
    @onApplied={{@controller.refreshAfterApply}}
    @onFilter={{@controller.applyFilter}}
    @suggestions={{@model.suggestions}}
    as |bulk|
  >
    <AiReviewScanSummary
      class="ai-review-bulk__summary"
      @initialSummary={{@model.summary}}
      @onFilter={{@controller.applyFilter}}
      @outcome={{@controller.outcome}}
      @reasonFilterDisabled={{bulk.applying}}
      @refreshKey={{@controller.summaryRefreshKey}}
      @scoreType={{@controller.score_type}}
      @showReasonFilter={{true}}
    >
      <DButton
        class="btn-default ai-scan-summary__refresh"
        @action={{bulk.refresh}}
        @ariaLabel="discourse_ai.review_bulk.refresh"
        @disabled={{bulk.applying}}
        @icon="arrows-rotate"
      />
    </AiReviewScanSummary>
  </AiReviewBulk>
  {{#if @model.total_capped}}
    <p class="ai-review-bulk-capped">{{i18n
        "discourse_ai.review_bulk.eligible_capped"
        limit=@model.check_limit
      }}</p>
  {{/if}}
  {{#if (gt @model.pages 1)}}
    <nav
      aria-label={{i18n "discourse_ai.review_scan.pagination.label"}}
      class="ai-review-bulk-pagination"
    >
      <DButton
        class="btn-default btn-small ai-review-bulk-pagination__prev"
        @action={{fn @controller.changePage -1}}
        @disabled={{lte @model.page 1}}
        @icon="chevron-left"
        @label="discourse_ai.review_scan.pagination.previous"
      />
      <span>{{i18n
          "discourse_ai.review_scan.pagination.page_of"
          page=@model.page
          totalPages=@model.pages
        }}</span>
      <DButton
        class="btn-default btn-small ai-review-bulk-pagination__next"
        @action={{fn @controller.changePage 1}}
        @disabled={{gte @model.page @model.pages}}
        @label="discourse_ai.review_scan.pagination.next"
        @suffixIcon="chevron-right"
      />
    </nav>
  {{/if}}
</template>
