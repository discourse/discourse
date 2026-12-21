import Component from "@glimmer/component";
import { isDestroying } from "@ember/destroyable";
import { action, get } from "@ember/object";
import { cancel, schedule } from "@ember/runloop";
import { service } from "@ember/service";
import { dasherize } from "@ember/string";
import helperFn from "discourse/helpers/helper-fn";
import discourseDebounce from "discourse/lib/debounce";
import discourseLater from "discourse/lib/later";
import Composer from "discourse/models/composer";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";

// A space or new line typed after the end of a sentence counts as a pause.
const SENTENCE_END_REGEXP = /(?:[.!?]\s|\n)$/;

export default class ComposerBody extends Component {
  @service appEvents;
  @service capabilities;
  @service currentUser;

  triggerOpened = helperFn(() => {
    if (this.composeState === Composer.OPEN) {
      schedule("afterRender", () => this.appEvents.trigger("composer:opened"));
    }
  });

  triggerResized = helperFn(() => {
    void this.composeState;
    void this.prefixedComposerAction;
    void this.args.composer?.canEditTopicFeaturedLink;

    if (this.#rendered) {
      this._triggerComposerResized();
    }
    this.#rendered = true;
  });

  #lastKeyTimeout = null;
  #lastKeyUp = null;
  #pausedComposer = null;
  #pausedContent = null;
  #rendered = false;
  #typedComposer = null;
  #typedReply = "";

  willDestroy() {
    super.willDestroy(...arguments);
    cancel(this.#lastKeyTimeout);
  }

  get prefixedComposerAction() {
    const composerAction = get(this.args.composer ?? {}, "action");
    return composerAction ? `composer-action-${dasherize(composerAction)}` : "";
  }

  get currentUserPrimaryGroupClass() {
    const name = get(this.currentUser ?? {}, "primary_group_name");
    return name && `group-${name}`;
  }

  get composeState() {
    return this.args.composer?.composeState || Composer.CLOSED;
  }

  @action
  keyUp() {
    this.args.typed();

    const lastKeyUp = new Date();
    this.#lastKeyUp = lastKeyUp;

    const { composer } = this.args;
    if (this.#appendedSentenceEnd(composer)) {
      this.#typingPaused(composer);
    }

    // One second from now, check to see if the last key was hit when
    // we recorded it. If it was, the user paused typing.
    cancel(this.#lastKeyTimeout);
    this.#lastKeyTimeout = discourseLater(() => {
      if (lastKeyUp !== this.#lastKeyUp) {
        return;
      }
      this.appEvents.trigger("composer:find-similar");

      if (this.args.composer === composer) {
        this.#typingPaused(composer);
      }
    }, 1000);
  }

  @action
  click() {
    this.args.openIfDraft();
  }

  @action
  keyDown(e) {
    if (e.key === "Escape") {
      e.preventDefault();
      this.args.cancelled();
    } else if (
      e.key === "Enter" &&
      (e.ctrlKey || e.metaKey || (this.capabilities.isIpadOS && e.altKey))
    ) {
      // Ctrl+Enter or Cmd+Enter
      // iPad physical keyboard does not offer Command or Ctrl detection
      // so use Alt+Enter
      e.preventDefault();
      this.args.save(undefined, e);
    }
  }

  @action
  transitionEnd(event) {
    if (event.propertyName === "height" || event.propertyName === "max-width") {
      this.composerResized();
    }
  }

  composerResized() {
    if (isDestroying(this)) {
      return;
    }

    this.appEvents.trigger("composer:resized");
  }

  // Only an edit at the end counts, so editing earlier text in a reply that
  // already ends a sentence doesn't fire on every key.
  #appendedSentenceEnd(composer) {
    const reply = composer?.reply || "";
    const previous = composer === this.#typedComposer ? this.#typedReply : "";

    this.#typedComposer = composer;
    this.#typedReply = reply;

    return (
      reply.length > previous.length &&
      reply.startsWith(previous) &&
      SENTENCE_END_REGEXP.test(reply)
    );
  }

  #typingPaused(composer) {
    const content = `${composer?.title}\n${composer?.reply}`;

    // Only pauses after an edit count, so a sentence end and the idle timer
    // that follows it fire once.
    if (composer === this.#pausedComposer && content === this.#pausedContent) {
      return;
    }

    this.#pausedComposer = composer;
    this.#pausedContent = content;
    this.appEvents.trigger("composer:typing-paused", composer);
  }

  _triggerComposerResized() {
    schedule("afterRender", () => {
      discourseDebounce(this, this.composerResized, 300);
    });
  }

  <template>
    {{! eslint-disable-next-line ember/template-no-invalid-interactive }}
    <div
      id="reply-control"
      ...attributes
      class={{dConcatClass
        (if @composer.creatingPrivateMessage "private-message")
        this.composeState
        (if @composer.loading "loading")
        this.prefixedComposerAction
        (if @composer.canEditTitle "edit-title")
        (if @composer.createdPost "created-post")
        (if @composer.creatingTopic "topic")
        (if @composer.whisper "composing-whisper")
        (if @composer.sharedDraft "composing-shared-draft")
        (if @showPreview "show-preview" "hide-preview")
        this.currentUserPrimaryGroupClass
      }}
      {{on "click" this.click}}
      {{on "keydown" this.keyDown}}
      {{on "keyup" this.keyUp}}
      {{on "transitionend" this.transitionEnd}}
    >
      {{this.triggerOpened}}
      {{this.triggerResized}}
      {{yield}}
    </div>
  </template>
}
