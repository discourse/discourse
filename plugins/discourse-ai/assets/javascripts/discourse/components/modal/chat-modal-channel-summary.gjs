import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import didInsert from "@ember/render-modifiers/modifiers/did-insert";
import willDestroy from "@ember/render-modifiers/modifiers/will-destroy";
import { service } from "@ember/service";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { bind } from "discourse/lib/decorators";
import ComboBox from "discourse/select-kit/components/combo-box";
import DCookText from "discourse/ui-kit/d-cook-text";
import DModal from "discourse/ui-kit/d-modal";
import DModalCancel from "discourse/ui-kit/d-modal-cancel";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import { i18n } from "discourse-i18n";
import {
  isAiCreditLimitError,
  popupAiCreditLimitError,
} from "../../lib/ai-errors.js";
import SmoothStreamer from "../../lib/smooth-streamer.gjs";
import AiSummarySkeleton from "../ai-summary-skeleton.gjs";

const SINCE_LAST_VISIT = "last_visit";
const DEFAULT_FALLBACK_HOURS = 24;
const HOUR_OPTIONS = [1, 3, 6, 12, 24, 72, 168];

export default class ChatModalChannelSummary extends Component {
  @service messageBus;

  @tracked selectedTimeframe = null;
  @tracked loading = false;
  @tracked text = "";
  @tracked summarizedBy = null;
  @tracked isEmpty = false;
  @tracked error = null;
  @tracked lastVisitUnavailable = false;

  availableSummaries = {};
  smoothStreamer = new SmoothStreamer(
    () => this.text,
    (newValue) => (this.text = newValue)
  );

  #requestSeq = 0;
  #activeRequestId = null;
  #activeTimeframe = null;
  #activeAutoFallback = false;
  #subscribedChannel = null;

  get channelId() {
    return this.args.model.channel?.id ?? this.args.model.channelId;
  }

  get lastVisitMessageId() {
    return this.args.model.channel?.lastVisitMessageId ?? null;
  }

  get hasLastVisitOption() {
    return Boolean(this.lastVisitMessageId) && !this.lastVisitUnavailable;
  }

  get timeframeOptions() {
    const options = [];

    if (this.hasLastVisitOption) {
      options.push({
        name: i18n("discourse_ai.summarization.chat.since_last_visit"),
        value: SINCE_LAST_VISIT,
      });
    }

    for (const hours of HOUR_OPTIONS) {
      const name =
        hours >= 72
          ? i18n("discourse_ai.summarization.chat.since_days", {
              count: hours / 24,
            })
          : i18n("discourse_ai.summarization.chat.since", { count: hours });

      options.push({ name, value: hours });
    }

    return options;
  }

  @action
  setup() {
    const initialTimeframe = this.hasLastVisitOption
      ? SINCE_LAST_VISIT
      : DEFAULT_FALLBACK_HOURS;

    this.summarize(initialTimeframe, {
      autoFallback: initialTimeframe === SINCE_LAST_VISIT,
    });
  }

  @action
  teardown() {
    this.#unsubscribe();
    this.#activeRequestId = null;
    this.smoothStreamer.resetStreaming();
  }

  @action
  onChangeTimeframe(timeframe) {
    this.summarize(timeframe);
  }

  async summarize(timeframe, { autoFallback = false } = {}) {
    this.selectedTimeframe = timeframe;
    this.smoothStreamer.resetStreaming();
    this.error = null;
    this.isEmpty = false;
    this.summarizedBy = null;

    if (this.availableSummaries[timeframe]) {
      const cached = this.availableSummaries[timeframe];
      this.text = cached.summary;
      this.summarizedBy = cached.algorithm;
      this.isEmpty = cached.empty;
      this.loading = false;
      this.#activeRequestId = null;
      return;
    }

    const requestId = `${++this.#requestSeq}-${Date.now()}`;
    this.#activeRequestId = requestId;
    this.#activeTimeframe = timeframe;
    this.#activeAutoFallback = autoFallback;
    this.loading = true;
    this.text = "";

    const data = { stream: true, request_id: requestId };
    if (timeframe === SINCE_LAST_VISIT) {
      data.after_message_id = this.lastVisitMessageId;
    } else {
      data.since = timeframe;
    }

    try {
      const response = await ajax(
        `/discourse-ai/summarization/channels/${this.channelId}.json`,
        {
          type: "POST",
          data,
        }
      );

      if (this.#activeRequestId !== requestId) {
        return;
      }

      if (response?.empty) {
        this.#handleEmpty(timeframe, response.summary, autoFallback);
      } else if (response?.summary) {
        this._updateSummary({
          done: true,
          request_id: requestId,
          summary: response.summary,
          algorithm: response.algorithm,
        });
      } else {
        this.#subscribe(response?.message_bus_last_id);
      }
    } catch (error) {
      if (this.#activeRequestId !== requestId) {
        return;
      }

      this.loading = false;
      if (isAiCreditLimitError(error)) {
        popupAiCreditLimitError(error);
      } else {
        popupAjaxError(error);
      }
    }
  }

  #unsubscribe() {
    if (this.#subscribedChannel) {
      this.messageBus.unsubscribe(this.#subscribedChannel, this._updateSummary);
      this.#subscribedChannel = null;
    }
  }

  #subscribe(lastId) {
    this.#unsubscribe();
    const channel = `/discourse-ai/summaries/chat-channel/${this.channelId}`;
    this.#subscribedChannel = channel;
    if (typeof lastId === "number") {
      this.messageBus.subscribe(channel, this._updateSummary, lastId);
    } else {
      this.messageBus.subscribe(channel, this._updateSummary);
    }
  }

  #handleEmpty(timeframe, message, autoFallback) {
    if (autoFallback && timeframe === SINCE_LAST_VISIT) {
      this.lastVisitUnavailable = true;
      this.summarize(DEFAULT_FALLBACK_HOURS);
      return;
    }

    const emptyText = message || "";
    this.availableSummaries[timeframe] = {
      summary: emptyText,
      algorithm: null,
      empty: true,
    };
    this.text = emptyText;
    this.isEmpty = true;
    this.loading = false;
  }

  @bind
  async _updateSummary(update) {
    if (update.request_id && update.request_id !== this.#activeRequestId) {
      return;
    }

    if (isAiCreditLimitError(update)) {
      this.loading = false;
      this.smoothStreamer.resetStreaming();
      popupAiCreditLimitError(update);
      return;
    }

    if (update.error) {
      this.loading = false;
      this.smoothStreamer.resetStreaming();
      this.error =
        update.message || i18n("discourse_ai.summarization.chat.error");
      return;
    }

    if (update.empty && update.done) {
      this.#handleEmpty(
        this.#activeTimeframe,
        update.summary,
        this.#activeAutoFallback
      );
      return;
    }

    const summaryText = update.summary ?? "";
    this.loading = false;

    await this.smoothStreamer.updateResult(
      { done: Boolean(update.done), raw: summaryText },
      "raw"
    );

    if (update.done) {
      this.summarizedBy = update.algorithm || null;
      this.availableSummaries[this.#activeTimeframe] = {
        summary: summaryText,
        algorithm: this.summarizedBy,
        empty: false,
      };
    }
  }

  <template>
    <DModal
      class="chat-modal-channel-summary"
      @bodyClass="chat-modal-channel-summary__body"
      @closeModal={{@closeModal}}
      @title={{i18n "discourse_ai.summarization.chat.modal_title"}}
      {{didInsert this.setup}}
      {{willDestroy this.teardown}}
    >
      <:body>
        <div class="chat-modal-channel-summary__controls">
          <span class="chat-modal-channel-summary__label">
            {{i18n "discourse_ai.summarization.chat.timeframe_label"}}
          </span>
          <ComboBox
            class="summarization-since"
            @content={{this.timeframeOptions}}
            @onChange={{this.onChangeTimeframe}}
            @value={{this.selectedTimeframe}}
            @valueProperty="value"
          />
        </div>

        <div class="ai-summary-container">
          <article
            class={{dConcatClass
              "ai-summary-box"
              "streamable-content"
              (if this.smoothStreamer.isStreaming "streaming")
            }}
          >
            {{#if this.loading}}
              <AiSummarySkeleton />
            {{else if this.error}}
              <div class="alert alert-error">{{this.error}}</div>
            {{else if this.isEmpty}}
              <p class="chat-modal-channel-summary__empty">{{this.text}}</p>
            {{else}}
              <div class="generated-summary cooked">
                <DCookText @rawText={{this.smoothStreamer.renderedText}} />
              </div>
            {{/if}}
          </article>
        </div>
      </:body>
      <:footer>
        {{#if this.summarizedBy}}
          <span class="chat-modal-channel-summary__model">
            {{i18n "summary.model_used" model=this.summarizedBy}}
          </span>
        {{/if}}
        <DModalCancel @close={{@closeModal}} />
      </:footer>
    </DModal>
  </template>
}
