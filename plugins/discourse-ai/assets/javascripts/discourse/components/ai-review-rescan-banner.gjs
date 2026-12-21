import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { modifier } from "ember-modifier";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DButton from "discourse/ui-kit/d-button";
import I18n, { i18n } from "discourse-i18n";

export default class AiReviewRescanBanner extends Component {
  @service dialog;

  @tracked count = 0;
  @tracked deferred = 0;
  @tracked rescanned = 0;
  @tracked rescanTotal = 0;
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
      this.rescanned = summary.rescanned ?? 0;
      this.rescanTotal = summary.rescan_total ?? 0;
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

  get progressLabel() {
    return i18n("discourse_ai.review_bulk.rescan.running_progress", {
      done: I18n.toNumber(this.rescanned, { precision: 0 }),
      total: I18n.toNumber(this.rescanTotal, { precision: 0 }),
    });
  }

  @action
  async confirmRescan() {
    const confirmed = await this.dialog.confirm({
      message: i18n("discourse_ai.review_bulk.rescan.confirm", {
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
      this.rescanned = 0;
      this.rescanTotal = this.count;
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
              {{#if this.rescanTotal}}
                {{this.progressLabel}}
                <progress
                  aria-hidden="true"
                  class="ai-review-rescan__progress"
                  max={{this.rescanTotal}}
                  value={{this.rescanned}}
                ></progress>
              {{else}}
                {{i18n "discourse_ai.review_bulk.rescan.running"}}
              {{/if}}
            {{else if this.count}}
              <strong>{{i18n
                  "discourse_ai.review_bulk.rescan.title"
                  count=this.count
                }}</strong>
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
