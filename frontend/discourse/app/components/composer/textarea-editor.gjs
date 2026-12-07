import Component from "@glimmer/component";
import { getOwner } from "@ember/owner";
import { service } from "@ember/service";
import ItsATrap from "@discourse/itsatrap";
import { modifier } from "ember-modifier";
import { bind } from "discourse/lib/decorators";
import TextareaTextManipulation from "discourse/lib/textarea-text-manipulation";
import forceScrollingElementPosition from "discourse/modifiers/force-scrolling-element-position";
import preventScrollOnFocus from "discourse/modifiers/prevent-scroll-on-focus";
import DTextarea from "discourse/ui-kit/d-textarea";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import { isAutocompleteOpen } from "discourse/ui-kit/modifiers/d-autocomplete";

/**
 * @typedef {import("discourse/lib/composer/text-manipulation").EditorArgs} EditorArgs
 *
 * `eventPrefix` names the app events that add text to this editor, null for none.
 * @extends {Component<{ Args: EditorArgs & { eventPrefix?: string | null } }>}
 */
export default class TextareaEditor extends Component {
  @service currentUser;

  textarea;

  registerTextarea = modifier((textarea) => {
    this.textarea = textarea;

    // ahead of the keymap and smart lists, so Enter can submit instead
    textarea.addEventListener("keydown", this.onKeyDownSubmit);
    this.#itsatrap = new ItsATrap(textarea);

    this.textManipulation = new TextareaTextManipulation(getOwner(this), {
      markdownOptions: this.args.markdownOptions,
      eventPrefix: this.args.eventPrefix,
      textarea,
    });

    for (const [key, callback] of Object.entries(this.args.keymap)) {
      this.#itsatrap.bind(key, callback);
    }

    const destructor = this.args.onSetup(this.textManipulation);

    this.setupSmartList();

    return () => {
      this.destroySmartList();
      destructor?.();
      this.#itsatrap?.destroy();
      this.#itsatrap = null;
      textarea.removeEventListener("keydown", this.onKeyDownSubmit);
    };
  });

  #itsatrap;
  #handleSmartListAutocomplete = false;
  #shiftPressed = false;

  @bind
  onKeyDownSubmit(event) {
    if (
      !this.args.onSubmit ||
      event.key !== "Enter" ||
      event.isComposing ||
      event.altKey ||
      isAutocompleteOpen()
    ) {
      return;
    }

    if (
      event.metaKey ||
      event.ctrlKey ||
      (this.args.submitOnEnter && !event.shiftKey)
    ) {
      event.preventDefault();
      this.args.onSubmit();
    }
  }

  @bind
  onInputSmartList() {
    if (this.#handleSmartListAutocomplete) {
      this.textManipulation.maybeContinueList();
    }
    this.#handleSmartListAutocomplete = false;
  }

  @bind
  onBeforeInputSmartListShiftDetect(event) {
    this.#shiftPressed = event.shiftKey;
  }

  @bind
  onBeforeInputSmartList(event) {
    // This inputType is much more consistently fired in `beforeinput`
    // rather than `input`.
    if (!this.#shiftPressed) {
      this.#handleSmartListAutocomplete = event.inputType === "insertLineBreak";
    }
  }

  setupSmartList() {
    // These must be bound manually because itsatrap does not support
    // beforeinput or input events.
    //
    // beforeinput is better used to detect line breaks because it is
    // fired before the actual value of the textarea is changed,
    // and sometimes in the input event no `insertLineBreak` event type
    // is fired.
    //
    // c.f. https://developer.mozilla.org/en-US/docs/Web/API/Element/beforeinput_event
    if (this.currentUser.user_option.enable_smart_lists) {
      this.textarea.addEventListener(
        "beforeinput",
        this.onBeforeInputSmartList
      );
      this.textarea.addEventListener(
        "keydown",
        this.onBeforeInputSmartListShiftDetect
      );
      this.textarea.addEventListener("input", this.onInputSmartList);
    }
  }

  destroySmartList() {
    if (this.currentUser.user_option.enable_smart_lists) {
      this.textarea.removeEventListener(
        "beforeinput",
        this.onBeforeInputSmartList
      );
      this.textarea.removeEventListener(
        "keydown",
        this.onBeforeInputSmartListShiftDetect
      );
      this.textarea.removeEventListener("input", this.onInputSmartList);
    }
  }

  <template>
    <DTextarea
      class={{dConcatClass
        @class
        (if
          this.currentUser.user_option.enable_markdown_monospace_font
          "--markdown-monospace"
        )
      }}
      @aria-label={{@placeholder}}
      @autocomplete="off"
      @autocorrect="on"
      @disabled={{@disabled}}
      @focusIn={{@focusIn}}
      @focusOut={{@focusOut}}
      @id={{@id}}
      @input={{@change}}
      @placeholder={{@placeholder}}
      @value={{@value}}
      {{forceScrollingElementPosition}}
      {{preventScrollOnFocus}}
      {{this.registerTextarea}}
    />
  </template>
}
