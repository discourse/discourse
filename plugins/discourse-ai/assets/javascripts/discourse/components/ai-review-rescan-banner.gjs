import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { modifier } from "ember-modifier";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DButton from "discourse/ui-kit/d-button";
import { i18n } from "discourse-i18n";

export default class AiReviewRescanBanner extends Component {
  @service dialog;

  @tracked capped = false;
  @tracked count = 0;
  @tracked deferred = 0;
  @tracked running = false;
  @tracked submitting = false;

  // Count across the queue without blocking the initial page or repeating the
  // availability check on every filter change.
  checkStatus = modifier(() => {
    void this.args.refreshKey;
    if (this.submitting) {
      return;
    }

    let cancelled = false;
    let timer;
    const check = async () => {
      const summary = await ajax("/review/bulk/summary.json", {
        data: { include_unavailable: true },
      }).catch(() => null);
      if (cancelled) {
        return;
      }
      if (!summary) {
        if (this.running || this.deferred) {
          timer = setTimeout(check, 15000);
        }
        return;
      }

      const wasRunning = this.running;
      this.running = summary.rescanning_unavailable;
      this.capped = Boolean(summary.unavailable_capped);
      this.count = summary.unavailable ?? 0;
      this.deferred = summary.unavailable_deferred ?? 0;
      if (this.running) {
        timer = setTimeout(check, 5000);
      } else {
        if (summary.unavailable_retry_after) {
          timer = setTimeout(check, summary.unavailable_retry_after * 1000);
        }
        if (wasRunning) {
          this.args.onComplete();
        }
      }
    };
    check();
    return () => {
      cancelled = true;
      clearTimeout(timer);
    };
  });

  get titleKey() {
    return this.capped
      ? "discourse_ai.review_bulk.rescan.title_capped"
      : "discourse_ai.review_bulk.rescan.title";
  }

  @action
  async confirmRescan() {
    const key = this.capped ? "confirm_capped" : "confirm";
    const confirmed = await this.dialog.confirm({
      message: i18n(`discourse_ai.review_bulk.rescan.${key}`, {
        count: this.count,
      }),
      confirmButtonLabel: "discourse_ai.review_bulk.rescan.action",
    });
    if (!confirmed || this.isDestroying) {
      return;
    }

    this.submitting = true;
    try {
      await ajax("/review/bulk/scan.json", {
        type: "POST",
        data: { operation: "rescan_unavailable" },
      });
      this.running = true;
    } catch (error) {
      popupAjaxError(error);
    } finally {
      this.submitting = false;
    }
  }

  <template>
    <div {{this.checkStatus}}>
      {{#if (or this.running this.count this.deferred)}}
        <div class="alert alert-info ai-review-rescan" role="status">
          <div class="ai-review-rescan__message">
            {{#if this.running}}
              {{i18n "discourse_ai.review_bulk.rescan.running"}}
            {{else if this.count}}
              <strong>{{i18n this.titleKey count=this.count}}</strong>
              {{#unless this.deferred}}
                <div>{{i18n
                    "discourse_ai.review_bulk.rescan.description"
                  }}</div>
              {{/unless}}
            {{/if}}
            {{#if this.deferred}}
              <div>{{i18n
                  "discourse_ai.review_bulk.rescan.deferred"
                  count=this.deferred
                }}</div>
            {{/if}}
          </div>
          {{#if (and this.count (not this.running))}}
            <DButton
              class="btn-primary ai-review-rescan__start"
              @action={{this.confirmRescan}}
              @disabled={{or @disabled this.submitting}}
              @icon="arrows-rotate"
              @label="discourse_ai.review_bulk.rescan.action"
            />
          {{/if}}
        </div>
      {{/if}}
    </div>
  </template>
}
