import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { next, schedule } from "@ember/runloop";
import Service, { service } from "@ember/service";

// The rich editor mounts asynchronously; a focus requested meanwhile is
// replayed when it registers. Only the latest request across composers is kept,
// matching the markdown editor, where the last focus call wins, but text typed
// meanwhile accumulates.
let pendingFocus = null;

export function refreshTextareaHeight(textarea) {
  if (textarea?.tagName !== "TEXTAREA") {
    return;
  }

  schedule("afterRender", () => {
    // `auto` first, or the textarea won't shrink
    textarea.style.height = "auto";
    // +1 avoids a scrollbar from rounding on some browsers
    textarea.style.height = `${textarea.scrollHeight + 1}px`;
  });
}

const legacyTextareas = new WeakMap();

// What plugins and themes knew as `composer.textarea`: the editor, plus the
// members that only the object it replaced had.
function legacyTextarea(editor) {
  const { element } = editor;

  const members = {
    textarea: element,
    textManipulation: editor,
    blur: () => next(() => element.blur()),
    refreshHeight: () => refreshTextareaHeight(element),
    ensureCaretAtEnd: () =>
      schedule("afterRender", () =>
        element.setSelectionRange?.(element.value.length, element.value.length)
      ),
  };

  return new Proxy(editor, {
    get(target, key) {
      if (Object.hasOwn(members, key)) {
        return members[key];
      }
      const value = target[key];
      return typeof value === "function" ? value.bind(target) : value;
    },

    set(target, key, value) {
      if (key !== "value") {
        target[key] = value;
        return true;
      }
      element.value = value;
      element.dispatchEvent(
        new Event("input", { bubbles: true, cancelable: true })
      );
      return true;
    },
  });
}

export default class ChatComposerService extends Service {
  @service appEvents;
  @service capabilities;
  @service site;

  /** @type {import("discourse/lib/composer/text-manipulation").TextManipulation | null} */
  @tracked editor;
  @tracked scroller;

  #awaitingEditorFor = null;

  init() {
    super.init(...arguments);
    this.appEvents.on("discourse:focus-changed", this, this.blur);
  }

  willDestroy() {
    super.willDestroy(...arguments);
    this.appEvents.off("discourse:focus-changed", this, this.blur);
  }

  get textarea() {
    const { editor } = this;
    if (!editor) {
      return editor;
    }

    if (!legacyTextareas.has(editor)) {
      legacyTextareas.set(editor, legacyTextarea(editor));
    }
    return legacyTextareas.get(editor);
  }

  /**
   * Marks the composer as mounted but still loading its editor, so focus
   * requests are kept for it instead of being dropped.
   */
  awaitEditor(owner) {
    this.#awaitingEditorFor = owner;
  }

  // a composer replacing another starts awaiting before the old one tears down
  stopAwaitingEditor(owner) {
    if (this.#awaitingEditorFor !== owner) {
      return;
    }

    this.#awaitingEditorFor = null;

    if (pendingFocus?.owner === this) {
      pendingFocus = null;
    }
  }

  registerEditor(editor) {
    this.editor = editor;
    this.#awaitingEditorFor = null;

    const request = pendingFocus?.owner === this ? pendingFocus : null;
    if (!request) {
      return;
    }

    pendingFocus = null;

    // an editor registers before it loads the draft, and typed text replayed
    // into it then would replace the draft
    schedule("afterRender", () => {
      // never steal focus from a composer the user is already in
      if (
        this.editor === editor &&
        !document.activeElement?.classList.contains("chat-composer__input")
      ) {
        this.focus(request.options);
      }
    });
  }

  unregisterEditor(editor) {
    if (this.editor === editor) {
      this.editor = null;
    }
  }

  /**
   * @param {Object} [options]
   * @param {boolean} [options.ensureAtEnd] moves the caret to the end
   * @param {string} [options.addText] text typed while the editor wasn't focused
   */
  @action
  focus(options = {}) {
    const { editor } = this;

    // an outgoing composer's editor stays registered until it tears down
    if (!editor?.element?.isConnected) {
      if (this.#awaitingEditorFor) {
        const pendingText =
          pendingFocus?.owner === this ? pendingFocus.options.addText : null;
        const addText = [pendingText, options.addText].filter(Boolean).join("");
        pendingFocus = {
          owner: this,
          options: { ...options, addText: addText || null },
        };
      }
      return;
    }

    if (this.capabilities.isIpadOS || this.site.mobileView) {
      return;
    }

    // inserted now to keep typed keys in order
    if (options.addText) {
      editor.insertTypedText(options.addText);
    }

    // Focusing fires the composer's focus handlers, which must not run inside
    // the render that mounted the editor.
    next(() => {
      if (options.ensureAtEnd) {
        editor.putCursorAtEnd();
      } else {
        editor.focus();
      }
    });
  }

  @action
  blur() {
    const element = this.editor?.element;
    next(() => element?.blur());
  }
}
