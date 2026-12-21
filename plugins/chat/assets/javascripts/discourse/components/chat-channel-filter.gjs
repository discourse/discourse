import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import didInsert from "@ember/render-modifiers/modifiers/did-insert";
import { cancel } from "@ember/runloop";
import { service } from "@ember/service";
import { isBlank } from "@ember/utils";
import closeOnEscape from "discourse/float-kit/modifiers/close-on-escape";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import discourseDebounce from "discourse/lib/debounce";
import DButton from "discourse/ui-kit/d-button";
import DFilterInput from "discourse/ui-kit/d-filter-input";
import dAutoFocus from "discourse/ui-kit/modifiers/d-auto-focus";
import { i18n } from "discourse-i18n";
import { CHAT_INPUT_DELAY } from "discourse/plugins/chat/discourse/lib/chat-constants";

export default class ChatChannelFilter extends Component {
  @service capabilities;
  @service loadingSlider;

  @tracked channelFilterResults;
  @tracked currentChannelFilter = "";
  @tracked currentChannelFilterResult;
  @tracked currentChannelFilterResultIndex = 0;
  @tracked noResults = false;

  get currentFilterResultPosition() {
    return this.currentChannelFilterResultIndex + 1;
  }

  @action
  clearInput() {
    cancel(this.debouncedSearch);
    this.searchRequest?.abort?.();
    this.clearFilteringState();
  }

  @action
  navigateToPreviousResult() {
    if (!this.channelFilterResults?.length) {
      return;
    }

    const newIndex =
      this.currentChannelFilterResultIndex <
      this.channelFilterResults.length - 1
        ? this.currentChannelFilterResultIndex + 1
        : 0;

    this.currentChannelFilterResultIndex = newIndex;
    this.navigateToResult(this.channelFilterResults[newIndex]);
  }

  @action
  navigateToNextResult() {
    if (!this.channelFilterResults?.length) {
      return;
    }

    const newIndex =
      this.currentChannelFilterResultIndex > 0
        ? this.currentChannelFilterResultIndex - 1
        : this.channelFilterResults.length - 1;

    this.currentChannelFilterResultIndex = newIndex;
    this.navigateToResult(this.channelFilterResults[newIndex]);
  }

  @action
  navigateToResult(result) {
    this.currentChannelFilterResult = result;

    if (this.capabilities.isIOS) {
      document.activeElement.blur(); // prevents a bug on iOS where the body would scroll unexpectedly
    }

    this.args.onLoadTargetMessageId(this.currentChannelFilterResult.id);
  }

  @action
  clearFilteringState() {
    this.noResults = false;
    this.currentChannelFilter = "";
    this.channelFilterResults = null;
    this.currentChannelFilterResult = null;
    this.currentChannelFilterResultIndex = 0;
  }

  @action
  loadSearchResults(event) {
    this.currentChannelFilter = event.target.value;

    if (isBlank(this.currentChannelFilter)) {
      this.clearInput();
      return;
    }

    this.debouncedSearch = discourseDebounce(
      this,
      this.performSearch,
      this.currentChannelFilter,
      // given we have to blur on iOS, we give more time to the user
      // to avoid bluring in the middle of a query
      this.capabilities.isIOS ? CHAT_INPUT_DELAY * 2 : CHAT_INPUT_DELAY
    );
  }

  async performSearch(query) {
    this.searchRequest?.abort?.();

    try {
      this.noResults = false;
      this.loadingSlider.transitionStarted();

      this.searchRequest = ajax("/chat/api/search", {
        data: {
          query,
          channel_id: this.args.channel.id,
          exclude_threads: true,
          sort: "latest",
        },
      });

      const response = await this.searchRequest;

      this.channelFilterResults = response.messages;
      this.currentChannelFilterResultIndex = 0;

      if (!this.channelFilterResults?.length) {
        this.noResults = true;
        return;
      }

      this.navigateToResult(this.channelFilterResults[0]);
    } catch (error) {
      popupAjaxError(error);
    } finally {
      this.loadingSlider.transitionEnded();
    }
  }

  <template>
    {{#if @isFiltering}}
      <div
        class="chat-channel__filter-bar"
        {{didInsert this.clearFilteringState}}
      >
        <div class="chat-channel__filter-card">
          <div class="chat-channel__filter-row">
            <DFilterInput
              class="no-blur"
              placeholder={{i18n "chat.search.title"}}
              @containerClass="chat-channel__filter-input"
              @filterAction={{this.loadSearchResults}}
              @icons={{hash left="magnifying-glass"}}
              @onClearInput={{this.clearInput}}
              @value={{this.currentChannelFilter}}
              {{dAutoFocus}}
              {{closeOnEscape @onToggleFilter}}
            />

            {{#if this.channelFilterResults.length}}
              <span class="chat-channel__filter-position">
                <span
                  class="chat-channel__filter-position-index"
                >{{this.currentFilterResultPosition}}</span>
                <span class="chat-channel__filter-position-separator">/</span>
                <span
                  class="chat-channel__filter-position-total"
                >{{this.channelFilterResults.length}}</span>
              </span>

              {{#if (gt this.channelFilterResults.length 1)}}
                <DButton
                  class="btn-small btn-transparent chat-channel__prev-result"
                  @action={{this.navigateToPreviousResult}}
                  @icon="chevron-up"
                />
                <DButton
                  class="btn-small btn-transparent chat-channel__next-result"
                  @action={{this.navigateToNextResult}}
                  @icon="chevron-down"
                />
              {{/if}}
            {{/if}}

            <DButton
              class="btn-transparent btn-small no-text chat-channel__filter-close"
              @action={{@onToggleFilter}}
              @ariaLabel="chat.search.close"
              @icon="xmark"
              @title="chat.search.close"
            />
          </div>

          {{#if this.noResults}}
            <div class="chat-channel__filter-no-results">
              {{i18n "chat.search.no_results"}}
            </div>
          {{/if}}
        </div>
      </div>
    {{/if}}
  </template>
}
