import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { fn } from "@ember/helper";
import { action } from "@ember/object";
import didInsert from "@ember/render-modifiers/modifiers/did-insert";
import willDestroy from "@ember/render-modifiers/modifiers/will-destroy";
import { service } from "@ember/service";
import { modifier } from "ember-modifier";
import DMenu from "discourse/float-kit/components/d-menu";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { bind } from "discourse/lib/decorators";
import DButton from "discourse/ui-kit/d-button";
import DCookText from "discourse/ui-kit/d-cook-text";
import DDropdownMenu from "discourse/ui-kit/d-dropdown-menu";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";
import {
  isAiCreditLimitError,
  popupAiCreditLimitError,
} from "../lib/ai-errors.js";
import SmoothStreamer from "../lib/smooth-streamer.gjs";
import AiSummarySkeleton from "./ai-summary-skeleton.gjs";

const SINCE_LAST_VISIT = "last_visit";
const DEFAULT_FALLBACK_HOURS = 24;
const HOUR_OPTIONS = [1, 3, 6, 12, 24, 72, 168];
const MIN_PANEL_HEIGHT_PX = 180;

export default class ChatChannelSummaryPanel extends Component {
  @service chatChannelSummary;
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

  closeOnEscape = modifier((element) => {
    const onKeydown = (event) => {
      if (event.key === "Escape") {
        // chat binds Escape globally to close the drawer
        event.stopPropagation();
        this.close();
      }
    };

    element.addEventListener("keydown", onKeydown);
    return () => element.removeEventListener("keydown", onKeydown);
  });

  trackStreamHeight = modifier((element) => {
    const channelEl = element.closest(".chat-channel");
    const target =
      channelEl?.querySelector(".chat-messages-scroller") || channelEl;

    if (!target) {
      return;
    }

    const update = () => {
      const available = target.clientHeight;
      if (available > 0) {
        const half = Math.floor(available * 0.5);
        const cap = Math.floor(available * 0.65);
        const maxHeight = Math.min(Math.max(half, MIN_PANEL_HEIGHT_PX), cap);
        element.style.setProperty(
          "--chat-summary-max-height",
          `${maxHeight}px`
        );
      }
    };

    const observer = new ResizeObserver(update);
    observer.observe(target);
    update();

    return () => observer.disconnect();
  });

  #requestSeq = 0;
  #activeRequestId = null;
  #activeTimeframe = null;
  #activeAutoFallback = false;
  #subscribedChannel = null;

  willDestroy() {
    super.willDestroy(...arguments);
    this.chatChannelSummary.close(this.channelId);
  }

  get channel() {
    return this.args.outletArgs?.channel;
  }

  get channelId() {
    return this.channel?.id;
  }

  get isOpen() {
    return this.chatChannelSummary.isOpenFor(this.channelId);
  }

  get lastVisitMessageId() {
    return this.channel?.lastVisitMessageId ?? null;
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

  get selectedTimeframeLabel() {
    return (
      this.timeframeOptions.find((opt) => opt.value === this.selectedTimeframe)
        ?.name ?? i18n("discourse_ai.summarization.chat.timeframe_label")
    );
  }

  @action
  setup() {
    this.availableSummaries = {};
    this.lastVisitUnavailable = false;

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
  close() {
    this.chatChannelSummary.close(this.channelId);
  }

  @action
  selectTimeframe(timeframe, closeMenu) {
    closeMenu?.();
    if (timeframe === this.selectedTimeframe && !this.error) {
      return;
    }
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
    {{#if this.isOpen}}
      <section
        aria-label={{i18n "discourse_ai.summarization.chat.modal_title"}}
        class="chat-channel-summary-panel"
        {{didInsert this.setup}}
        {{this.closeOnEscape}}
        {{willDestroy this.teardown}}
        {{this.trackStreamHeight}}
      >
        <div class="chat-channel-summary-panel__card">
          <header class="chat-channel-summary-panel__header">
            <div class="chat-channel-summary-panel__title-group">
              {{dIcon
                "discourse-sparkles"
                class="chat-channel-summary-panel__icon"
              }}
              <span class="chat-channel-summary-panel__title">
                {{i18n "discourse_ai.summarization.chat.panel_title"}}
              </span>

              <DMenu
                @identifier="chat-channel-summary-timeframe"
                @modalForMobile={{true}}
                @placement="bottom-start"
                @triggerClass="btn-small btn-transparent chat-channel-summary-panel__timeframe-trigger"
              >
                <:trigger>
                  <span class="chat-channel-summary-panel__timeframe-label">
                    {{this.selectedTimeframeLabel}}
                  </span>
                  {{dIcon "angle-down"}}
                </:trigger>
                <:content as |menu|>
                  <DDropdownMenu
                    class="chat-channel-summary-panel__timeframe-menu"
                    as |dropdown|
                  >
                    {{#each this.timeframeOptions as |option|}}
                      <dropdown.item>
                        <DButton
                          aria-current={{if
                            (eq option.value this.selectedTimeframe)
                            "true"
                          }}
                          class={{dConcatClass
                            "btn-transparent chat-channel-summary-panel__timeframe-option"
                            (if
                              (eq option.value this.selectedTimeframe)
                              "--selected"
                            )
                          }}
                          data-timeframe={{option.value}}
                          @action={{fn
                            this.selectTimeframe
                            option.value
                            menu.close
                          }}
                        >
                          <span
                            class="chat-channel-summary-panel__timeframe-option-label"
                          >
                            {{option.name}}
                          </span>
                          {{#if (eq option.value this.selectedTimeframe)}}
                            {{dIcon
                              "check"
                              class="chat-channel-summary-panel__timeframe-check"
                            }}
                          {{/if}}
                        </DButton>
                      </dropdown.item>
                    {{/each}}
                  </DDropdownMenu>
                </:content>
              </DMenu>
            </div>

            <DButton
              class="btn-transparent btn-small no-text chat-channel-summary-panel__close"
              @action={{this.close}}
              @ariaLabel="discourse_ai.summarization.chat.close"
              @icon="xmark"
              @title="discourse_ai.summarization.chat.close"
            />
          </header>

          <div class="chat-channel-summary-panel__body">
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
                <p class="chat-channel-summary-panel__empty">{{this.text}}</p>
              {{else}}
                <div class="generated-summary cooked">
                  <DCookText @rawText={{this.smoothStreamer.renderedText}} />
                </div>
                {{#if this.summarizedBy}}
                  <p class="chat-channel-summary-panel__model">
                    {{i18n "summary.model_used" model=this.summarizedBy}}
                  </p>
                {{/if}}
              {{/if}}
            </article>
          </div>
        </div>
      </section>
    {{/if}}
  </template>
}
