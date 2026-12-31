import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { concat } from "@ember/helper";
import { action } from "@ember/object";
import didInsert from "@ember/render-modifiers/modifiers/did-insert";
import willDestroy from "@ember/render-modifiers/modifiers/will-destroy";
import { schedule } from "@ember/runloop";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import DockedComposer from "discourse/components/docked-composer";
import PluginOutlet from "discourse/components/plugin-outlet";
import bodyClass from "discourse/helpers/body-class";
import lazyHash from "discourse/helpers/lazy-hash";
import { ajax } from "discourse/lib/ajax";
import { buildQuote } from "discourse/lib/quote";
import DButton from "discourse/ui-kit/d-button";
import DConditionalInElement from "discourse/ui-kit/d-conditional-in-element";
import dAvatar from "discourse/ui-kit/helpers/d-avatar";
import { i18n } from "discourse-i18n";
import { agentForUser } from "../lib/ai-bot-helper.js";
import AiBotKeyboardScroll from "../lib/ai-bot-keyboard-scroll.js";

const SCROLL_TO_BOTTOM_THRESHOLD = 100;
const DRAFT_KEY_PREFIX = "ai-bot-docked-draft-";

/**
 * Thin AI-bot-specific wrapper around the generic `DockedComposer`.
 *
 * Rendered in the `topic-area-bottom` outlet, so it receives the topic
 * model via `@outletArgs.model`. Gates rendering on the topic being an
 * AI bot PM, wires up the bot-specific submit and streaming services,
 * and overrides the base composer's submit button via the `<:submit>`
 * block to swap between a paper-plane send icon and a pause "stop
 * generating" icon while the bot is replying.
 */
export default class AiBotDockedComposer extends Component {
  @service aiBotDockedSubmit;
  @service aiBotStreamingState;
  @service appEvents;
  @service capabilities;
  @service siteSettings;
  @service store;

  @tracked keyboardSpacerHeight = null;
  @tracked showToolbar = false;
  @tracked hasContentBelow = false;
  @tracked editingPost = null;
  @tracked pendingBotReply = false;

  #keyboardScroll;
  #composerApi = null;
  #resizeObserver = null;
  #composerEl = null;
  #placeholderEl = null;
  #mutationObserver = null;
  #streamEndObserver = null;
  #pendingBotReplyTimeout = null;

  #checkScroll = () => {
    // Must run before any early return so the value is always current.
    if (this.#composerEl) {
      document.documentElement.style.setProperty(
        "--ai-docked-composer-height",
        `${this.#composerEl.offsetHeight}px`
      );
    }

    const stream = this.#keyboardScroll?.stream;
    const viewportHeight = stream?.clientHeight ?? window.innerHeight;
    const totalScrollable =
      (stream ?? document.documentElement).scrollHeight - viewportHeight;

    if (totalScrollable <= 0) {
      if (this.hasContentBelow) {
        this.hasContentBelow = false;
      }
      return;
    }

    const distFromBottom =
      totalScrollable - (stream?.scrollTop ?? window.scrollY);
    const hasContentBelow = distFromBottom > SCROLL_TO_BOTTOM_THRESHOLD;
    if (hasContentBelow !== this.hasContentBelow) {
      this.hasContentBelow = hasContentBelow;
    }
  };

  #alignWithPost = () => {
    const composerEl = this.#composerEl;
    if (!composerEl) {
      return;
    }
    const postContents = document.querySelector(".topic-post .contents");
    const inner = composerEl.querySelector(".docked-composer__inner");
    if (postContents && inner) {
      const offset = Math.max(
        0,
        Math.round(
          postContents.getBoundingClientRect().left -
            inner.getBoundingClientRect().left
        )
      );
      composerEl.style.setProperty(
        "--docked-composer-content-offset",
        `${offset}px`
      );
      this.#placeholderEl?.style.setProperty(
        "--docked-composer-content-offset",
        `${offset}px`
      );
    } else {
      composerEl.style.removeProperty("--docked-composer-content-offset");
      this.#placeholderEl?.style.removeProperty(
        "--docked-composer-content-offset"
      );
    }
  };

  #onWindowScroll = () => {
    this.#checkScroll();
    if (this.keyboardSpacerHeight !== null && this.capabilities.isIOS) {
      this.#positionAboveKeyboard();
    }
  };

  #positionAboveKeyboard = () => {
    const composerEl = this.#composerEl;
    const viewport = window.visualViewport;
    let top = viewport.offsetTop;
    // WebKit defers visualViewport scroll events during a touch scroll. Measure
    // the fixed containing block's origin in the visible viewport in that case.
    if (
      this.capabilities.isIOS &&
      viewport.scale === 1 &&
      composerEl.classList.contains("docked-composer--keyboard-open")
    ) {
      top = composerEl.offsetTop - composerEl.getBoundingClientRect().top;
    }
    composerEl.style.bottom = `calc(100% - ${top}px - var(--ai-composer-viewport-height))`;
    composerEl.style.setProperty("--ai-composer-viewport-top", `${top}px`);
  };

  #onViewportChange = () => {
    const composerEl = this.#composerEl;
    if (!composerEl) {
      return;
    }

    composerEl.style.setProperty(
      "--docked-composer-max-resize-offset",
      `${this.maxResizeOffset}px`
    );
    this.#alignWithPost();

    const viewport = window.visualViewport;
    if (!viewport) {
      return;
    }

    let visibleHeight = viewport.height;
    if (
      visibleHeight < 0 &&
      screen.height > screen.width &&
      window.matchMedia(
        "(display-mode: standalone) and (orientation: landscape)"
      ).matches
    ) {
      // When launched in landscape, iOS can subtract the portrait-to-landscape
      // screen height difference a second time, in visual viewport coordinates.
      visibleHeight += (screen.height - screen.width) / viewport.scale;
    }

    const keyboardOffset =
      document.documentElement.clientHeight - visibleHeight;
    const keyboardOpen = visibleHeight > 0 && keyboardOffset > 100;
    if (keyboardOpen) {
      // Keep the topic in place when the sticky composer leaves document flow.
      this.keyboardSpacerHeight ??= composerEl.offsetHeight;
      // Resolve the inset against the fixed containing block. On iOS the
      // keyboard can resize window.innerHeight while that block stays taller.
      composerEl.style.left = `${viewport.offsetLeft}px`;
      composerEl.style.width = `${viewport.width}px`;

      composerEl.style.setProperty(
        "--ai-composer-viewport-height",
        `${visibleHeight}px`
      );
      this.#positionAboveKeyboard();
      if (this.capabilities.isIOS && viewport.scale === 1) {
        schedule("afterRender", this, this.#syncKeyboardScroll);
      } else if (this.#keyboardScroll?.stream) {
        this.#keyboardScroll.close(true);
      }
    } else {
      if (this.#keyboardScroll?.stream) {
        this.#keyboardScroll.close(true);
      }
      this.keyboardSpacerHeight = null;
      composerEl.style.removeProperty("bottom");
      composerEl.style.removeProperty("left");
      composerEl.style.removeProperty("width");
      composerEl.style.removeProperty("--ai-composer-viewport-top");
      composerEl.style.removeProperty("--ai-composer-viewport-height");
    }
  };

  get topic() {
    return this.args.outletArgs?.model ?? null;
  }

  get isBotPm() {
    return (
      this.siteSettings.ai_bot_enable_docked_composer &&
      this.topic?.is_bot_pm === true
    );
  }

  get isExternalBotPm() {
    return this.topic?.is_external_bot_pm === true;
  }

  get topicId() {
    return this.topic?.id;
  }

  get draftKey() {
    // Falsy topicId means the outlet is rendering without a model
    // (shouldn't happen on topic routes, but guard anyway so we don't
    // stamp `ai-bot-docked-draft-undefined` into the key-value store).
    if (!this.topicId) {
      return null;
    }
    return `${DRAFT_KEY_PREFIX}${this.topicId}`;
  }

  get isStreaming() {
    return this.aiBotStreamingState.isStreamingForTopic(this.topicId);
  }

  get minLength() {
    return this.siteSettings.min_personal_message_post_length ?? 1;
  }

  get composerClass() {
    const classes = ["ai-bot-docked-composer"];
    if (this.keyboardSpacerHeight !== null) {
      classes.push("docked-composer--keyboard-open");
    }
    if (!this.showToolbar) {
      classes.push("docked-composer--toolbar-hidden");
    }
    if (!this.hasContentBelow) {
      classes.push("docked-composer--at-bottom");
    }
    return classes.join(" ");
  }

  get showScrollIndicator() {
    return this.isBotPm && this.hasContentBelow;
  }

  get maxResizeOffset() {
    return Math.floor(window.innerHeight / 2);
  }

  get botUser() {
    return this.topic?.details?.allowed_users?.find(agentForUser) ?? null;
  }

  get placeholderScrollRoot() {
    return this.#keyboardScroll?.stream;
  }

  get showPlaceholder() {
    return this.isBotPm && this.pendingBotReply && !!this.botUser;
  }

  @action
  toggleToolbar() {
    this.showToolbar = !this.showToolbar;
  }

  @action
  handleBotReplyStarted({ topicId, postId }) {
    if (topicId !== this.topicId || !postId) {
      return;
    }
    clearTimeout(this.#pendingBotReplyTimeout);
    this.#pendingBotReplyTimeout = null;
    if (this.#swapPlaceholderForPost(postId)) {
      return;
    }
    // MutationObserver fires as a microtask (before paint); rAF would fire
    // one frame later, briefly showing both the placeholder and real post.
    this.#mutationObserver?.disconnect();
    this.#mutationObserver = new MutationObserver(() => {
      if (this.#swapPlaceholderForPost(postId)) {
        this.#mutationObserver?.disconnect();
        this.#mutationObserver = null;
      }
    });
    this.#mutationObserver.observe(
      document.querySelector(".topic-area") ?? document.body,
      { childList: true, subtree: true }
    );
  }

  @action
  handleBotReplyFinished({ topicId, postId }) {
    if (topicId !== this.topicId || !postId) {
      return;
    }
    this.#streamEndObserver?.disconnect();
    this.#streamEndObserver = null;

    const postEl = document.querySelector(`[data-post-id="${postId}"]`);
    if (!postEl) {
      return;
    }

    const release = () => {
      requestAnimationFrame(() => {
        postEl.classList.remove("ai-bot-streaming-placeholder");
      });
    };

    // PostUpdater removes .streaming ~40ms after data.done when morphdom
    // finishes. Releasing min-height before that causes a mid-transition
    // height jump as the natural content height changes under the animation.
    if (!postEl.classList.contains("streaming")) {
      release();
      return;
    }

    this.#streamEndObserver = new MutationObserver(() => {
      if (!postEl.classList.contains("streaming")) {
        this.#streamEndObserver?.disconnect();
        this.#streamEndObserver = null;
        release();
      }
    });
    this.#streamEndObserver.observe(postEl, {
      attributes: true,
      attributeFilter: ["class"],
    });
  }

  @action
  registerPlaceholder(element) {
    this.#placeholderEl = element;
    this.#alignWithPost();

    const stream = this.#keyboardScroll?.stream;
    if (stream?.contains(element)) {
      // When the keyboard reopens, the stream can reach its old bottom before
      // Ember appends the waiting row. Keep readers at the end following it.
      const remainingPosts =
        stream.scrollHeight -
        element.offsetHeight -
        stream.clientHeight -
        stream.scrollTop;
      if (remainingPosts <= SCROLL_TO_BOTTOM_THRESHOLD) {
        this.#scrollPostsToBottom();
      }
    }
  }

  @action
  async onStopStreaming() {
    if (!this.topicId) {
      return;
    }
    await this.aiBotStreamingState.stopStreaming(this.topicId);
  }

  @action
  registerComposerApi(api) {
    this.#composerApi = api;
  }

  @action
  handleEditPost(event) {
    if (!this.isBotPm) {
      return;
    }
    event.handled = true;
    this.#startEditing(event.post);
  }

  @action
  handleQuotePost(event) {
    if (!this.isBotPm) {
      return;
    }
    event.handled = true;
    const quotedText = buildQuote(event.post, event.buffer, event.opts);
    if (quotedText?.trim()) {
      this.appEvents.trigger("composer:insert-block", quotedText);
    }
  }

  @action
  cancelEditing() {
    this.editingPost = null;
    this.#composerApi?.setReply("");
  }

  @action
  async onSubmit({ raw, uploads, inProgressUploadsCount }) {
    if (this.editingPost) {
      return this.#submitEdit(raw);
    }
    const result = await this.aiBotDockedSubmit.submitReply({
      topicId: this.topicId,
      agentId: this.topic.ai_agent_id,
      llmModelId: this.topic.ai_llm_model_id,
      raw,
      uploads,
      inProgressUploadsCount,
    });
    if (result) {
      if (!this.isExternalBotPm) {
        this.pendingBotReply = true;
        clearTimeout(this.#pendingBotReplyTimeout);
        this.#pendingBotReplyTimeout = setTimeout(() => {
          this.pendingBotReply = false;
        }, 10000);
      }
      schedule("afterRender", () => {
        this.#scrollPostsToBottom();
      });
      if (result.post?.post_number) {
        this.appEvents.trigger("discourse-ai:post-submitted", {
          topicId: this.topicId,
          userPostNumber: result.post.post_number,
        });
      }
    }
    return result;
  }

  @action
  setupScrollListener(element) {
    this.#composerEl = element;
    this.#keyboardScroll = new AiBotKeyboardScroll(element, this.#checkScroll);
    window.addEventListener("scroll", this.#onWindowScroll, { passive: true });
    this.#resizeObserver = new ResizeObserver(() => {
      this.#keyboardScroll.fit();
      this.#checkScroll();
    });
    this.#resizeObserver.observe(document.body);
    this.#resizeObserver.observe(element);
    this.#checkScroll();
    schedule("afterRender", this, this.#onViewportChange);
    window.visualViewport?.addEventListener("resize", this.#onViewportChange);
    window.visualViewport?.addEventListener("scroll", this.#onViewportChange);
    window.addEventListener("resize", this.#onViewportChange);
    this.appEvents.on("topic:edit-post", this, this.handleEditPost);
    this.appEvents.on("topic:quote-post", this, this.handleQuotePost);
    this.appEvents.on(
      "discourse-ai:bot-reply-started",
      this,
      this.handleBotReplyStarted
    );
    this.appEvents.on(
      "discourse-ai:bot-reply-finished",
      this,
      this.handleBotReplyFinished
    );
  }

  @action
  teardownScrollListener() {
    this.#keyboardScroll?.close(false);
    this.keyboardSpacerHeight = null;
    this.#composerEl = null;
    window.removeEventListener("scroll", this.#onWindowScroll);
    this.#resizeObserver?.disconnect();
    this.#resizeObserver = null;
    window.visualViewport?.removeEventListener(
      "resize",
      this.#onViewportChange
    );
    window.visualViewport?.removeEventListener(
      "scroll",
      this.#onViewportChange
    );
    window.removeEventListener("resize", this.#onViewportChange);
    document.documentElement.style.removeProperty(
      "--ai-docked-composer-height"
    );
    this.appEvents.off("topic:edit-post", this, this.handleEditPost);
    this.appEvents.off("topic:quote-post", this, this.handleQuotePost);
    this.appEvents.off(
      "discourse-ai:bot-reply-started",
      this,
      this.handleBotReplyStarted
    );
    this.appEvents.off(
      "discourse-ai:bot-reply-finished",
      this,
      this.handleBotReplyFinished
    );
    this.#mutationObserver?.disconnect();
    this.#mutationObserver = null;
    this.#streamEndObserver?.disconnect();
    this.#streamEndObserver = null;
    this.#placeholderEl = null;
    clearTimeout(this.#pendingBotReplyTimeout);
    this.#pendingBotReplyTimeout = null;
  }

  @action
  scrollToBottom() {
    this.#scrollPostsToBottom("smooth");
  }

  #syncKeyboardScroll() {
    if (
      !this.#composerEl ||
      this.keyboardSpacerHeight === null ||
      (!this.#keyboardScroll.stream &&
        !this.#composerEl.contains(document.activeElement)) ||
      window.visualViewport.scale !== 1
    ) {
      return;
    }
    this.#keyboardScroll.open(
      this.#composerEl.closest("#topic")?.querySelector(".post-stream")
    );
    this.#keyboardScroll.fit();
  }

  #scrollPostsToBottom(behavior = "instant") {
    const scroller = this.#keyboardScroll?.stream ?? document.scrollingElement;
    scroller.scrollTo({ top: scroller.scrollHeight, behavior });
  }

  #swapPlaceholderForPost(postId) {
    // data-post-id is the database ID; the DOM id uses post_number instead.
    const postEl = document.querySelector(`[data-post-id="${postId}"]`);
    if (!postEl) {
      return false;
    }
    postEl.classList.add("ai-bot-streaming-placeholder");
    if (this.#placeholderEl) {
      this.#placeholderEl.style.display = "none";
      this.#placeholderEl = null;
    }
    this.pendingBotReply = false;
    return true;
  }

  async #startEditing(post) {
    const fullPost = await this.store.find("post", post.id);
    this.editingPost = fullPost;
    this.#composerApi?.setReply(fullPost.raw);
    schedule("afterRender", () => {
      this.#composerEl?.querySelector(".d-editor-input")?.focus();
    });
  }

  async #submitEdit(raw) {
    const post = this.editingPost;

    const result = await ajax(`/posts/${post.id}.json`, {
      type: "PUT",
      data: { post: { raw } },
    });

    const topic = this.topic;
    const loadedPost = topic?.postStream?.findLoadedPost(post.id);
    if (loadedPost) {
      loadedPost.setProperties({
        raw: result.post.raw,
        cooked: result.post.cooked,
        version: result.post.version,
        updated_at: result.post.updated_at,
      });
    }

    this.editingPost = null;
    return { ok: true };
  }

  <template>
    {{#if this.isExternalBotPm}}
      {{bodyClass "has-external-bot-pm"}}
    {{/if}}
    {{#if this.showPlaceholder}}
      <DConditionalInElement
        @append={{true}}
        @element={{this.placeholderScrollRoot}}
        @inline={{not this.placeholderScrollRoot}}
      >
        <div
          class="ai-bot-reply-placeholder"
          {{didInsert this.registerPlaceholder}}
        >
          <div class="ai-bot-reply-placeholder__row">
            <div class="ai-bot-reply-placeholder__avatar">
              {{dAvatar this.botUser imageSize="large"}}
            </div>
            <div class="ai-bot-reply-placeholder__body">
              <span
                class="ai-bot-reply-placeholder__username"
              >{{this.botUser.username}}</span>
            </div>
          </div>
        </div>
      </DConditionalInElement>
    {{/if}}
    {{#if (and this.isBotPm this.keyboardSpacerHeight)}}
      <div
        aria-hidden="true"
        style={{trustHTML (concat "height: " this.keyboardSpacerHeight "px")}}
      ></div>
    {{/if}}
    <DockedComposer
      @autoResize={{true}}
      @bodyClassName="has-ai-bot-docked-composer"
      @class={{this.composerClass}}
      @disabled={{this.isStreaming}}
      @draftKey={{this.draftKey}}
      @isSubmitting={{this.aiBotDockedSubmit.loading}}
      @maxResizeOffset={{this.maxResizeOffset}}
      @minLength={{this.minLength}}
      @onRegisterApi={{this.registerComposerApi}}
      @onSubmit={{this.onSubmit}}
      @placeholder={{i18n "discourse_ai.ai_bot.conversations.placeholder"}}
      @reportReplyPresence={{not this.editingPost}}
      @show={{this.isBotPm}}
      @submitOnEnter={{if this.capabilities.isMobileDevice false}}
      @submitTitle={{i18n "discourse_ai.ai_bot.conversations.header"}}
      @topicId={{this.topicId}}
      @uploaderId="ai-bot-docked-file-uploader"
      @uploadTitle="discourse_ai.ai_bot.conversations.upload_files"
      @uploadType="ai-bot-conversation"
      {{didInsert this.setupScrollListener}}
      {{willDestroy this.teardownScrollListener}}
    >
      <:header>
        <div class="ai-bot-docked-composer__status">
          <div
            class={{if
              (or this.isExternalBotPm this.showScrollIndicator)
              "ai-bot-scroll-indicator"
            }}
          >
            {{#if this.isExternalBotPm}}
              <PluginOutlet
                @name="docked-composer-topic-presence"
                @outletArgs={{lazyHash model=this.topic}}
              />
            {{/if}}
            {{#if this.showScrollIndicator}}
              <DButton
                class="btn-transparent ai-bot-scroll-indicator__button"
                @action={{this.scrollToBottom}}
                @ariaLabel={{if
                  this.isStreaming
                  "discourse_ai.ai_bot.conversations.streaming_below"
                  "discourse_ai.ai_bot.conversations.scroll_to_bottom"
                }}
                @icon={{unless this.isStreaming "chevron-down"}}
              >
                {{#if this.isStreaming}}
                  <span class="ai-bot-scroll-indicator__dots">
                    <span class="ai-bot-scroll-indicator__dot"></span><span
                      class="ai-bot-scroll-indicator__dot"
                    ></span><span class="ai-bot-scroll-indicator__dot"></span>
                  </span>
                {{/if}}
              </DButton>
            {{/if}}
          </div>
        </div>
        {{#if this.editingPost}}
          <div class="ai-bot-docked-composer__editing">
            <span class="ai-bot-docked-composer__editing-text">
              {{dAvatar this.editingPost imageSize="tiny"}}
              {{i18n "discourse_ai.ai_bot.conversations.editing_post"}}
            </span>
            <DButton
              class="btn-transparent ai-bot-docked-composer__editing-dismiss"
              @action={{this.cancelEditing}}
              @icon="xmark"
            />
          </div>
        {{/if}}
      </:header>
      <:submit as |ctx|>
        <DButton
          class="ai-bot-docked-composer__toolbar-toggle"
          @action={{this.toggleToolbar}}
          @icon={{if this.showToolbar "xmark" "plus"}}
          @title={{if
            this.showToolbar
            "discourse_ai.ai_bot.conversations.hide_toolbar"
            "discourse_ai.ai_bot.conversations.show_toolbar"
          }}
        />
        {{#if this.isStreaming}}
          <DButton
            class="docked-composer__submit-btn"
            @action={{this.onStopStreaming}}
            @icon="pause"
            @title="discourse_ai.ai_bot.cancel_streaming"
          />
        {{else}}
          <DButton
            class="docked-composer__submit-btn"
            @action={{ctx.submit}}
            @disabled={{ctx.disabled}}
            @icon="paper-plane"
            @isLoading={{ctx.isSubmitting}}
            @title="discourse_ai.ai_bot.conversations.header"
          />
        {{/if}}
      </:submit>
    </DockedComposer>
  </template>
}
