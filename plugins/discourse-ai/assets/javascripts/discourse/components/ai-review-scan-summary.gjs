import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { concat } from "@ember/helper";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { isPresent } from "@ember/utils";
import { modifier } from "ember-modifier";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { isTesting } from "discourse/lib/environment";
import { resettableTracked } from "discourse/lib/tracked-tools";
import ComboBox from "discourse/select-kit/components/combo-box";
import DButton from "discourse/ui-kit/d-button";
import DHorizontalOverflowNav from "discourse/ui-kit/d-horizontal-overflow-nav";
import DPill from "discourse/ui-kit/d-pill";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";
import { instructionsUrl, OUTCOME_ICONS } from "./ai-review-assessment.gjs";

const OUTCOMES = ["not_spam", "spam", "other", "uncertain", "waiting"];

export default class AiReviewScanSummary extends Component {
  @service currentUser;
  @service router;
  @service siteSettings;

  @tracked updatingScan = false;
  @resettableTracked summary = this.args.initialSummary;

  syncAndPoll = modifier(() => {
    const { initialSummary, scoreType, pollIntervalMs } = this.args;
    void this.args.refreshKey;
    const data = isPresent(scoreType) ? { score_type: scoreType } : {};
    const seeded = initialSummary && initialSummary !== this.#lastInitial;
    this.#lastInitial = initialSummary;
    let timer;
    let generation = 0;

    const sync = async (summary) => {
      const request = ++generation;
      clearTimeout(timer);
      if (!summary) {
        const fresh = await ajax("/review/bulk/summary.json", { data }).catch(
          () => null
        );
        if (generation !== request) {
          return;
        }
        if (fresh) {
          this.summary = fresh;
        }
        summary = this.summary;
      }
      // Items can wait unscanned indefinitely, so only an active backfill justifies polling.
      if (
        summary?.scanning &&
        !summary.blocker &&
        (!isTesting() || pollIntervalMs != null)
      ) {
        timer = setTimeout(
          () => sync(document.hidden ? summary : null),
          pollIntervalMs ?? 4000
        );
      }
    };
    this.#refresh = () => sync();
    sync(seeded ? initialSummary : null);
    return () => {
      generation++;
      this.#refresh = null;
      clearTimeout(timer);
    };
  });

  #lastInitial;
  #refresh;

  get outcomes() {
    const counts = this.summary?.counts || {};
    const outcomes = OUTCOMES.filter(
      (k) => k !== "other" || counts.other > 0 || this.args.outcome === k
    ).map((key) => ({
      key,
      value: key,
      active: this.args.outcome === key,
      icon: OUTCOME_ICONS[key],
      label: i18n(`discourse_ai.review_scan.count_${key}`, {
        count: counts[key] ?? 0,
      }),
    }));

    return [
      {
        key: "all",
        value: null,
        active: !outcomes.some((item) => item.active),
        label: i18n("discourse_ai.review_scan.all"),
      },
      ...outcomes,
    ];
  }

  get selectedScoreType() {
    return isPresent(this.args.scoreType)
      ? (this.summary?.score_types?.find(
          (t) => String(t.id) === String(this.args.scoreType)
        )?.id ?? this.args.scoreType)
      : null;
  }

  get showScanControl() {
    return (
      !this.summary?.blocker && this.summary?.total > this.summary?.scanned
    );
  }

  get scanStatus() {
    const { scanned, total } = this.summary;
    if (!total) {
      return i18n("discourse_ai.review_scan.empty");
    }
    if (scanned === total) {
      return i18n("discourse_ai.review_scan.complete", { count: scanned });
    }
    return i18n("discourse_ai.review_scan.progress", { scanned, count: total });
  }

  get scanLabel() {
    return this.summary.scanning
      ? "discourse_ai.review_scan.pause_scan"
      : "discourse_ai.review_scan.scan_remaining";
  }

  @action
  filter(patch) {
    if (this.args.onFilter) {
      return this.args.onFilter(patch);
    }
    const { outcome = this.args.outcome, score_type = this.args.scoreType } =
      patch;
    const next = { ...this.args.additionalFilters, ai_outcome: outcome };
    if (!outcome) {
      delete next.ai_outcome;
    }
    this.router.transitionTo("review.index", {
      queryParams: {
        status: "pending",
        score_type: isPresent(score_type) ? String(score_type) : null,
        additional_filters: Object.keys(next).length
          ? JSON.stringify(next)
          : null,
      },
    });
  }

  @action
  selectScoreType(val) {
    this.filter({ score_type: isPresent(val) ? String(val) : null });
  }

  @action
  async toggleScan() {
    if (this.updatingScan || !this.summary) {
      return;
    }
    this.updatingScan = true;
    try {
      await ajax("/review/bulk/scan.json", {
        type: "POST",
        data: { operation: this.summary.scanning ? "pause" : "start" },
      });
      await this.#refresh?.();
    } catch (error) {
      popupAjaxError(error);
    } finally {
      if (!this.isDestroying) {
        this.updatingScan = false;
      }
    }
  }

  <template>
    <div class="ai-scan-summary-host" {{this.syncAndPoll}}>
      {{#if this.summary}}
        <section
          aria-label={{i18n "discourse_ai.review_scan.aria_label"}}
          class="ai-scan-summary"
          ...attributes
        >
          <div class="ai-scan-summary__header">
            <div class="ai-scan-summary__total">
              <h2 class="ai-scan-summary__title">{{i18n
                  "discourse_ai.review_scan.title"
                }}</h2>
              <div class="ai-scan-summary__details">
                <span class="ai-scan-summary__status">{{this.scanStatus}}</span>
                {{#if this.currentUser.admin}}
                  <DButton
                    class="btn-transparent btn-small ai-scan-summary__instructions"
                    @ariaLabel="discourse_ai.review_scan.instructions"
                    @href={{instructionsUrl}}
                    @icon="gear"
                    @title="discourse_ai.review_scan.instructions"
                  />
                {{/if}}
              </div>
              {{#if this.showScanControl}}
                <progress
                  aria-hidden="true"
                  class="ai-scan-summary__progress"
                  max={{or this.summary.total 1}}
                  value={{this.summary.scanned}}
                ></progress>
              {{/if}}
            </div>
            {{#if (and this.currentUser.admin this.showScanControl)}}
              <DButton
                class="btn-default btn-small ai-scan-summary__scan-btn"
                @action={{this.toggleScan}}
                @ariaLabel={{this.scanLabel}}
                @icon={{if this.summary.scanning "pause" "play"}}
                @isLoading={{this.updatingScan}}
                @label={{this.scanLabel}}
                @title={{this.scanLabel}}
              />
            {{/if}}
            {{#if @showReasonFilter}}
              <div class="ai-scan-summary__controls">
                {{#if this.summary.score_types.length}}
                  {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
                  {{#if this.siteSettings.enable_new_select_controls}}
                    <DSelect
                      class="ai-scan-summary__reason"
                      @disabled={{@reasonFilterDisabled}}
                      @noneOption={{true}}
                      @onChange={{this.selectScoreType}}
                      @options={{this.summary.score_types}}
                      @texts={{hash
                        ariaLabel=(i18n "review.filters.score_type.title")
                        noneLabel=(i18n "review.filters.score_type.all")
                      }}
                      @value={{this.selectedScoreType}}
                    />
                  {{else}}
                    <ComboBox
                      class="ai-scan-summary__reason"
                      @content={{this.summary.score_types}}
                      @disabled={{@reasonFilterDisabled}}
                      @onChange={{this.selectScoreType}}
                      @options={{hash
                        none="review.filters.score_type.all"
                        filterable=true
                      }}
                      @value={{this.selectedScoreType}}
                    />
                  {{/if}}
                {{/if}}
                {{yield}}
              </div>
            {{/if}}
          </div>

          {{#if this.summary.blocker}}
            <DPill
              class="ai-scan-summary__blocker"
              role="status"
              @icon="triangle-exclamation"
              @label={{i18n
                (concat
                  "discourse_ai.review_scan.blockers." this.summary.blocker
                )
              }}
              @type="danger"
            />
          {{/if}}

          <div class="ai-scan-summary__filters">
            <DHorizontalOverflowNav
              @ariaLabel={{i18n "discourse_ai.review_scan.aria_label"}}
            >
              {{#each this.outcomes key="key" as |item|}}
                <li>
                  <DButton
                    class={{dConcatClass
                      "ai-scan-summary__filter"
                      (if item.active "active")
                    }}
                    data-outcome={{item.key}}
                    @action={{this.filter}}
                    @actionParam={{hash
                      outcome=(if item.active null item.value)
                    }}
                    @ariaPressed={{item.active}}
                    @display="link"
                    @icon={{item.icon}}
                    @translatedLabel={{item.label}}
                  />
                </li>
              {{/each}}
            </DHorizontalOverflowNav>
          </div>
        </section>
      {{/if}}
    </div>
  </template>
}
