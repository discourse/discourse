import { isDestroying, registerDestructor } from "@ember/destroyable";
import EmberObject from "@ember/object";
import { setOwner } from "@ember/owner";
import { cancel, next, schedule } from "@ember/runloop";
import { service } from "@ember/service";
import { bind } from "discourse/lib/decorators";
import TextareaTextManipulation from "discourse/lib/textarea-text-manipulation";

// This class sole purpose is to provide a way to interact with the textarea
// using the existing TextareaTextManipulation mixin without using it directly
// in the composer component. It will make future migration easier.
export default class TextareaInteractor extends EmberObject {
  @service capabilities;
  @service site;

  textManipulation;
  #blurTimer = null;
  #caretTimer = null;
  #focusTimers = new Set();
  #heightTimer = null;

  constructor(owner, textarea) {
    super(...arguments);
    setOwner(this, owner);
    this.textarea = textarea;
    this.element = textarea;

    this.textManipulation = new TextareaTextManipulation(owner, {
      textarea,
      // we don't need app events
      eventPrefix: null,
    });

    // paste is using old native ember events defined on composer
    this.textarea.addEventListener("paste", this.textManipulation.paste);
    registerDestructor(this, (instance) => instance.teardown());
  }

  set value(value) {
    this.textarea.value = value;
    const event = new Event("input", {
      bubbles: true,
      cancelable: true,
    });
    this.textarea.dispatchEvent(event);
  }

  teardown() {
    cancel(this.#blurTimer);
    cancel(this.#caretTimer);
    this.#focusTimers.forEach((timer) => cancel(timer));
    this.#focusTimers.clear();
    cancel(this.#heightTimer);
    this.#blurTimer = null;
    this.#caretTimer = null;
    this.#heightTimer = null;

    this.textarea?.removeEventListener("paste", this.textManipulation?.paste);
    this.textarea = null;
    this.element = null;
    this.textManipulation = null;
  }

  @bind
  blur() {
    cancel(this.#blurTimer);
    this.#blurTimer = next(() => {
      this.#blurTimer = null;
      if (isDestroying(this) || !this.textarea) {
        return;
      }

      this.textarea.blur();
    });
  }

  @bind
  focus(opts = { ensureAtEnd: false, refreshHeight: true, addText: null }) {
    const timer = next(() => {
      this.#focusTimers.delete(timer);
      if (isDestroying(this) || !this.textarea) {
        return;
      }

      if (opts.refreshHeight) {
        this.refreshHeight();
      }

      if (opts.ensureAtEnd) {
        this.ensureCaretAtEnd();
      }

      if (this.capabilities.isIpadOS || this.site.mobileView) {
        return;
      }

      if (opts.addText) {
        this.textManipulation.addText(
          this.textManipulation.getSelected(),
          opts.addText
        );
      }

      this.textManipulation.blurAndFocus();
    });
    this.#focusTimers.add(timer);
  }

  @bind
  ensureCaretAtEnd() {
    cancel(this.#caretTimer);
    this.#caretTimer = schedule("afterRender", () => {
      this.#caretTimer = null;
      if (isDestroying(this) || !this.textarea) {
        return;
      }

      this.textarea.setSelectionRange(
        this.textarea.value.length,
        this.textarea.value.length
      );
    });
  }

  @bind
  refreshHeight() {
    cancel(this.#heightTimer);
    this.#heightTimer = schedule("afterRender", () => {
      this.#heightTimer = null;
      if (isDestroying(this) || !this.textarea) {
        return;
      }

      // this is a quirk which forces us to `auto` first or textarea
      // won't resize
      this.textarea.style.height = "auto";

      // +1 is to workaround a rounding error visible on electron
      // causing scrollbars to show when they shouldn’t
      this.textarea.style.height = this.textarea.scrollHeight + 1 + "px";
    });
  }

  @bind
  getSelected() {
    return this.textManipulation.getSelected(...arguments);
  }

  @bind
  applySurround() {
    return this.textManipulation.applySurround(...arguments);
  }

  @bind
  addText() {
    return this.textManipulation.addText(...arguments);
  }

  @bind
  applyLink() {
    return this.textManipulation.applyLink(...arguments);
  }

  @bind
  isInside() {
    return this.textManipulation.isInside(...arguments);
  }

  emojiSelected(code) {
    this.textManipulation.emojiSelected(code);
  }
}
