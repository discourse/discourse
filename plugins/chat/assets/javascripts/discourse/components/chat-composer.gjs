import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { concat } from "@ember/helper";
import { action } from "@ember/object";
import { getOwner } from "@ember/owner";
import didInsert from "@ember/render-modifiers/modifiers/did-insert";
import didUpdate from "@ember/render-modifiers/modifiers/did-update";
import willDestroy from "@ember/render-modifiers/modifiers/will-destroy";
import { cancel, next, schedule } from "@ember/runloop";
import { service } from "@ember/service";
import { isPresent } from "@ember/utils";
import { normalizeEmoji } from "pretty-text/emoji";
import { replacements } from "pretty-text/emoji/data";
import TextareaEditor from "discourse/components/composer/textarea-editor";
import ToolbarButtons from "discourse/components/composer/toolbar-buttons";
import EmojiPickerDetached from "discourse/components/emoji-picker/detached";
import UpsertHyperlink from "discourse/components/modal/upsert-hyperlink";
import PluginOutlet from "discourse/components/plugin-outlet";
import lazyHash from "discourse/helpers/lazy-hash";
import {
  emojiAutocompleteOptions,
  mentionAutocompleteOptions,
} from "discourse/lib/composer/autocomplete-options";
import {
  setCompositionMode,
  toggledCompositionMode,
} from "discourse/lib/composer/composition-mode";
import { getExtensions } from "discourse/lib/composer/rich-editor-extensions";
import selectionToolbarExtension from "discourse/lib/composer/selection-toolbar-extension";
import {
  buildToolbarEvent,
  shortcutKeymap,
} from "discourse/lib/composer/toolbar";
import { SEND_SHORTCUT_META_ENTER } from "discourse/lib/constants";
import { hashtagAutocompleteOptions } from "discourse/lib/hashtag-autocomplete";
import loadRichEditor from "discourse/lib/load-rich-editor";
import { cloneJSON } from "discourse/lib/object";
import optionalService from "discourse/lib/optional-service";
import virtualElementFromTextRange from "discourse/lib/virtual-element-from-text-range";
import { waitForClosedKeyboard } from "discourse/lib/wait-for-keyboard";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import { isAutocompleteOpen } from "discourse/ui-kit/modifiers/d-autocomplete";
import { i18n } from "discourse-i18n";
import DButton from "discourse/plugins/chat/discourse/components/chat/composer/button";
import ChatComposerDropdown from "discourse/plugins/chat/discourse/components/chat-composer-dropdown";
import ChatComposerMessageDetails from "discourse/plugins/chat/discourse/components/chat-composer-message-details";
import ChatComposerUploads from "discourse/plugins/chat/discourse/components/chat-composer-uploads";
import ChatReplyingIndicator from "discourse/plugins/chat/discourse/components/chat-replying-indicator";
import ChatVoiceRecorder from "discourse/plugins/chat/discourse/components/chat-voice-recorder";
import { chatComposerButtons } from "discourse/plugins/chat/discourse/lib/chat-composer-buttons";
import ChatFormattingToolbar, {
  SELECTION_TOOLBAR_BUTTONS,
} from "discourse/plugins/chat/discourse/lib/chat-formatting-toolbar";
import ChatMessageInteractor from "discourse/plugins/chat/discourse/lib/chat-message-interactor";
import LocalDatesCreateModal from "discourse/plugins/discourse-local-dates/discourse/components/modal/local-dates-create" with {
  discourseImport: "optional",
};

const CHAT_PRESENCE_KEEP_ALIVE = 5 * 1000; // 5 seconds

export default class ChatComposer extends Component {
  @service site;
  @service siteSettings;
  @service capabilities;
  @service store;
  @service chat;
  @service chatComposerWarningsTracker;
  @service emojiStore;
  @service currentUser;
  @service modal;
  @service menu;
  @service chatFormattingBar;

  @optionalService composerPresenceManager;

  @tracked isFocused = false;
  @tracked inProgressUploadsCount = 0;
  @tracked richEditorComponent;
  @tracked contextualToolbar;

  formattingToolbar = this.#buildToolbar();
  richEditorExtensions;

  // chat addresses the whole channel with @all
  globalMentions = ["all"];

  #recordingToSend = null;
  #registeredScroller = null;
  #richEditorLoading;
  #uploadsApi;

  constructor() {
    super(...arguments);

    if (this.useRichEditor) {
      this.composer.awaitEditor(this);
      this.#loadRichEditor();
    }
  }

  // the same limits chat cooks with, so the editor can't author more
  get markdownOptions() {
    const chat = this.site.markdown_additional_options?.chat;
    return {
      featuresOverride: chat?.limited_pretty_text_features,
      markdownItRules: chat?.limited_pretty_text_markdown_rules,
    };
  }

  get showFormattingBar() {
    return this.canUseRichEditor && this.chatFormattingBar.shown;
  }

  get showFormattingRow() {
    return this.showFormattingBar && !this.disabled;
  }

  get canUseRichEditor() {
    return this.siteSettings.enable_composer_picker_and_rich_chat;
  }

  // mobile keeps its buttons beside the input box until the formatting rows,
  // which need them inside it, are available
  get buttonsBesideInput() {
    return this.site.mobileView && !this.canUseRichEditor;
  }

  get useRichEditor() {
    return this.canUseRichEditor && !!this.currentUser?.useRichEditor;
  }

  get editor() {
    return this.composer.editor;
  }

  get shouldRenderMessageDetails() {
    return (
      this.draft?.editing ||
      (!!this.draft?.inReplyTo &&
        (this.siteSettings.chat_thread_improvements ||
          this.context === "channel"))
    );
  }

  get inlineButtons() {
    return chatComposerButtons(this, "inline", this.context);
  }

  get dropdownButtons() {
    return chatComposerButtons(this, "dropdown", this.context);
  }

  get fileUploadElementId() {
    return this.context + "-file-uploader";
  }

  get canAttachUploads() {
    return (
      this.siteSettings.chat_allow_uploads &&
      isPresent(this.args.uploadDropZone)
    );
  }

  get hasContent() {
    const minLength = this.siteSettings.chat_minimum_message_length || 1;
    return (
      this.draft?.message?.length >= minLength ||
      (this.canAttachUploads && this.hasUploads)
    );
  }

  get hasPendingContent() {
    return (
      this.hasContent ||
      this.draft?.editing ||
      this.inProgressUploadsCount > 0 ||
      this.draft?.localRecordings?.length > 0
    );
  }

  get hasUploads() {
    return this.draft?.uploads?.length > 0;
  }

  get sendEnabled() {
    return (
      (this.hasContent || this.draft?.editing) &&
      !this.pane.sending &&
      !this.inProgressUploadsCount &&
      !this.draft?.localRecordings?.length
    );
  }

  get disabled() {
    return !this.currentUser || this.args.disabled;
  }

  get editorComponent() {
    return this.useRichEditor ? this.richEditorComponent : TextareaEditor;
  }

  get submitOnEnter() {
    return (
      !this.capabilities.isMobileDevice &&
      this.currentUser?.user_option.send_shortcut !== SEND_SHORTCUT_META_ENTER
    );
  }

  // a handler returning false consumes the key, in either editor
  get keymap() {
    const keymap = {
      ...shortcutKeymap(this.formattingToolbar, () =>
        buildToolbarEvent(this.editor)
      ),
    };

    if (this.canUseRichEditor) {
      keymap["ctrl+m"] = () => {
        this.toggleEditor();
        return false;
      };
      keymap["mod+shift+f"] = () => {
        this.toggleFormattingBar();
        return false;
      };
    }

    if (!this.capabilities.isMobileDevice) {
      // handlers return whether they acted
      const unlessCompleting = (handle) => (event) =>
        this.#isComposingOrCompleting(event) || !handle(event);

      keymap.esc = unlessCompleting((event) => {
        this.handleEscape(event);
        return true;
      });
      keymap.up = unlessCompleting(() => this.#editOrReplyToLastMessage(false));
      keymap["shift+up"] = unlessCompleting(() =>
        this.#editOrReplyToLastMessage(true)
      );
    }

    return keymap;
  }

  get showBroadcastOption() {
    return false;
  }

  get broadcastChecked() {
    return false;
  }

  get broadcastOptionLabel() {
    return "";
  }

  @action
  toggleBroadcast() {}

  @action
  persistDraft() {}

  @action
  setupEditor(textManipulation) {
    const { element } = textManipulation;

    // an attribute, as composers of one context can overlap in a transition
    element.id = this.composerId;

    if (element.tagName === "TEXTAREA") {
      element.rows = 1;
      element.setAttribute("autocapitalize", "sentences");
      element.setAttribute("autocorrect", "on");
    }

    element.addEventListener("paste", textManipulation.paste);
    this.composer.registerEditor(textManipulation);
    // reading the registered editor here would re-run this setup whenever
    // another composer registers its own
    this.#refreshTextareaHeight(element);

    this.#applyAutocompletes((options) =>
      textManipulation.autocomplete({
        triggerRule: async () => !(await textManipulation.inCodeBlock()),
        ...options,
      })
    );

    this.#autofocus();

    return () => {
      textManipulation.autocomplete("destroy");
      element.removeEventListener("paste", textManipulation.paste);
      this.composer.unregisterEditor(textManipulation);
    };
  }

  @action
  async toggleEditor({ refocus = true } = {}) {
    if (!this.canUseRichEditor) {
      return;
    }

    const preference = toggledCompositionMode(this.currentUser);

    if (!this.useRichEditor) {
      this.composer.awaitEditor(this);
      await this.#loadRichEditor();
    }

    // Removing a focused editor mid-render would flip isFocused during the
    // same render that reads it.
    this.editor?.element.blur();
    this.contextualToolbar = null;

    setCompositionMode(this.currentUser, preference);

    if (refocus) {
      next(() => this.composer.focus({ ensureAtEnd: true }));
    }
  }

  @action
  replaceToolbar(toolbar, owner) {
    if (toolbar === null && owner && this.contextualToolbar !== owner) {
      return;
    }
    this.contextualToolbar = toolbar;
  }

  @action
  setupUploads(api) {
    this.#uploadsApi = api;
  }

  @action
  uploadFiles(files) {
    if (!this.canAttachUploads || !this.#uploadsApi) {
      return false;
    }
    return this.#uploadsApi.addFiles(files, { pasted: true });
  }

  @action
  uploadRecording(file, metadata, { send }) {
    this.#recordingToSend = send
      ? { file, draft: this.draft, replyToId: this.draft.inReplyTo?.id }
      : null;
    return this.#uploadsApi?.addRecording(file, metadata) ?? false;
  }

  @action
  sendUploadedRecording(file) {
    const pending = this.#recordingToSend;
    if (file !== pending?.file) {
      return;
    }

    this.#recordingToSend = null;
    if (
      this.draft === pending.draft &&
      this.draft.inReplyTo?.id === pending.replyToId &&
      this.draft.uploads?.length === 1 &&
      !this.draft.message
    ) {
      this.onSend();
    }
  }

  // the mode is a user preference shared with other open composers
  @action
  didUpdateEditorMode() {
    if (this.useRichEditor) {
      this.#loadRichEditor();
    }
  }

  @action
  toggleFormattingBar() {
    if (!this.canUseRichEditor) {
      return;
    }

    this.chatFormattingBar.toggle();
  }

  @action
  didUpdateMessage() {
    this.cancelPersistDraft();
    this.#refreshTextareaHeight();
    this.persistDraft();
    this.captureMentions({ skipDebounce: true });
  }

  @action
  didUpdateInReplyTo() {
    this.cancelPersistDraft();
    this.persistDraft();
  }

  @action
  cancelPersistDraft() {
    cancel(this._persistHandler);
  }

  @action
  handleInlineButtonAction(buttonAction, event) {
    event.stopPropagation();

    buttonAction();
  }

  @action
  focusOrPromptLogin(event) {
    if (!this.currentUser) {
      this.showLogin();
      return;
    }

    // clicks inside the editor focus it on their own, and stealing focus
    // from its controls closes them
    if (event.target.closest(".chat-composer__input")) {
      return;
    }

    this.composer.focus();
  }

  showLogin() {
    getOwner(this).lookup("route:application").send("showLogin");
  }

  @action
  setup() {
    this.#registeredScroller = this.args.scroller;
    this.composer.scroller = this.#registeredScroller;
  }

  @action
  teardown() {
    this.composer.stopAwaitingEditor(this);

    if (this.composer.scroller === this.#registeredScroller) {
      this.composer.scroller = null;
    }
    this.#registeredScroller = null;

    this.pane.sending = false;
  }

  @action
  insertDiscourseLocalDate() {
    this.modal.show(LocalDatesCreateModal, {
      model: {
        insertDate: (markup) => {
          this.editor.addText(this.editor.getSelected(), markup);
          this.composer.focus();
        },
      },
    });
  }

  @action
  uploadClicked() {
    document.querySelector(`#${this.fileUploadElementId}`).click();
  }

  @action
  computeIsFocused(isFocused) {
    next(() => {
      this.isFocused = isFocused;
    });
  }

  @action
  onInput(event) {
    this.#recordingToSend = null;
    this.draft.draftSaved = false;
    this.draft.message = event.target.value;
    this.#refreshTextareaHeight();
    this.reportReplyingPresence();
    this.persistDraft();
    this.captureMentions();
  }

  @action
  onUploadChanged(uploads, { inProgressUploadsCount }) {
    this.draft.draftSaved = false;

    this.inProgressUploadsCount = inProgressUploadsCount || 0;

    this.composer.focus();
    this.reportReplyingPresence();

    // Only persist once uploads settle.
    if (
      typeof uploads !== "undefined" &&
      inProgressUploadsCount === 0 &&
      this.draft
    ) {
      this.draft.uploads = cloneJSON(uploads);
      this.persistDraft();
    }
    this.args.onUploadActivity?.(this.inProgressUploadsCount);
  }

  @action
  trapMouseDown(event) {
    event?.preventDefault();
  }

  @action
  async onSend(event) {
    if (!this.currentUser) {
      this.showLogin();
      return;
    }

    if (!this.sendEnabled) {
      return;
    }

    event?.preventDefault();

    if (
      this.draft.editing &&
      !this.hasUploads &&
      this.draft.message.length === 0
    ) {
      this.#deleteEmptyMessage();
      return;
    }

    if (await this.reactingToLastMessage()) {
      return;
    }

    await this.args.onSendMessage(this.draft);
    if (!this.isDestroying) {
      this.#refreshTextareaHeight();
    }
  }

  async reactingToLastMessage() {
    if (!this.siteSettings.enable_emoji) {
      return false;
    }

    // Check if the message is a reaction to the latest message in the channel.
    const message = this.draft.message.trim();
    let reactionCode = "";
    if (message.startsWith("+")) {
      const reaction = message.substring(1);
      // First check if the message is +{emoji}
      if (replacements[reaction]) {
        reactionCode = replacements[reaction];
      } else {
        // Then check if the message is +:{emoji_code}:
        const emojiCode = reaction.substring(1, reaction.length - 1);
        reactionCode = normalizeEmoji(emojiCode);
      }
    }

    if (reactionCode && this.lastMessage?.id) {
      const interactor = new ChatMessageInteractor(
        getOwner(this),
        this.lastMessage,
        this.context
      );

      await interactor.react(reactionCode, "add");
      this.resetDraft();
      return true;
    }

    return false;
  }

  reportReplyingPresence() {
    if (!this.args.channel || !this.draft || !this.presenceChannelName) {
      return;
    }

    this.composerPresenceManager?.notifyState(
      this.presenceChannelName,
      !this.draft.editing && this.hasContent,
      CHAT_PRESENCE_KEEP_ALIVE
    );
  }

  forceScrollPosition() {
    if (!this.capabilities.isIOS || this.capabilities.isIpadOS) {
      return;
    }

    // attempts to reposition body
    if (window.pageYOffset <= 100) {
      // on iOS scrolling to 0 doesn’t work correctly
      // scrolling to -1 is more consistent
      window.scrollTo(0, -1);
    }
  }

  @action
  onTextareaFocusOut() {
    this.forceScrollPosition();
    this.isFocused = false;
  }

  @action
  onTextareaFocusIn() {
    if (!this.currentUser) {
      this.showLogin();
      return;
    }

    this.forceScrollPosition();
    this.isFocused = true;
  }

  @action
  openLinkModal(toolbarEvent) {
    const { selected } = toolbarEvent;
    this.modal.show(UpsertHyperlink, {
      model: {
        hasSelection: selected.start !== selected.end,
        toolbarEvent,
      },
    });
  }

  @action
  onSelectEmoji(emoji) {
    this.editor.emojiSelected(emoji);

    if (this.site.desktopView) {
      this.composer.focus();
    }
  }

  @action
  captureMentions(opts = { skipDebounce: false }) {
    if (this.hasContent) {
      this.chatComposerWarningsTracker.trackMentions(
        this.draft,
        opts.skipDebounce
      );
    } else {
      this.chatComposerWarningsTracker.reset();
    }
  }

  async #loadRichEditor() {
    this.#richEditorLoading ??= this.#importRichEditor();
    await this.#richEditorLoading;
  }

  async #importRichEditor() {
    const component = await loadRichEditor();

    // read after the load, which registers the default extensions; mobile
    // keeps its native selection menu
    if (!this.site.mobileView) {
      const selectionToolbar = this.#buildToolbar(SELECTION_TOOLBAR_BUTTONS);
      this.richEditorExtensions = [
        ...getExtensions(),
        // the formatting bar already offers the same buttons
        selectionToolbarExtension(() =>
          this.showFormattingBar || this.contextualToolbar
            ? null
            : selectionToolbar
        ),
      ];
    }

    this.richEditorComponent = component;
  }

  #buildToolbar(only) {
    return new ChatFormattingToolbar({
      siteSettings: this.siteSettings,
      capabilities: this.capabilities,
      site: this.site,
      only,
      getEditor: () => this.editor,
      openLinkModal: this.openLinkModal,
    });
  }

  #autofocus() {
    if (this.site.desktopView && this.args.autofocus) {
      next(() => this.composer.focus({ ensureAtEnd: true }));
    }
  }

  #editOrReplyToLastMessage(reply) {
    if (this.hasPendingContent) {
      return false;
    }

    if (reply && this.lastMessage?.replyable) {
      this.composer.replyTo(this.lastMessage);
      return true;
    }

    const editableMessage = this.lastUserMessage(this.currentUser);
    if (!editableMessage?.editable) {
      return false;
    }

    this.composer.edit(editableMessage);
    this.args.channel.draft = editableMessage;
    return true;
  }

  #addMentionedUser(userData) {
    const user = this.store.createRecord("user", userData);
    this.draft.mentionedUsers.set(user.id, user);
  }

  #applyAutocompletes(apply) {
    if (this.siteSettings.enable_mentions) {
      apply(this.#userAutocompleteOptions());
    }

    if (this.siteSettings.enable_emoji) {
      apply(this.#emojiAutocompleteOptions());
    }

    apply(
      hashtagAutocompleteOptions(
        this.site.hashtag_configurations["chat-composer"],
        {
          fixedTextareaPosition: true,
          afterComplete: () => this.composer.focus(),
        }
      )
    );
  }

  #userAutocompleteOptions() {
    return {
      ...mentionAutocompleteOptions({
        owner: getOwner(this),
        decorateUsers: (users) => {
          const present = this.chat.presenceChannel.users?.map(
            (user) => user.username
          );
          users.forEach((user) => {
            if (present?.includes(user.username)) {
              user.cssClasses = "is-online";
            }
          });
        },
        onSelect: (result) => {
          if (result.isUser) {
            this.#addMentionedUser(cloneJSON(result));
          }
        },
      }),
      width: "100%",
      fixedTextareaPosition: true,
      autoSelectFirstSuggestion: true,
      afterComplete: () => {
        this.composer.focus();
        this.captureMentions();
      },
    };
  }

  #emojiAutocompleteOptions() {
    return {
      ...emojiAutocompleteOptions({
        site: this.site,
        siteSettings: this.siteSettings,
        emojiStore: this.emojiStore,
        context: "chat",
        openPicker: (term) => this.#openEmojiPicker(term),
        // quick typing shouldn't trip the autocomplete
        minLength: 2,
        ignoreEmoticons: true,
      }),
      fixedTextareaPosition: true,
      afterComplete: () => this.composer.focus(),
    };
  }

  async #openEmojiPicker(term) {
    // the picker takes focus, which resets a textarea's selection
    const { start, end } = this.editor.getSelected();

    // Close the keyboard before showing the emoji picker
    // it avoids a whole range of bugs on iOS
    await waitForClosedKeyboard(this.site, this.capabilities);

    this.menuInstance = await this.menu.show(virtualElementFromTextRange(), {
      identifier: "emoji-picker",
      groupIdentifier: "emoji-picker",
      component: EmojiPickerDetached,
      context: "chat",
      modalForMobile: true,
      data: {
        didSelectEmoji: (emoji) => {
          this.editor.selectText(start, end - start, { scroll: false });
          this.onSelectEmoji(emoji);
        },
        term,
        context: "chat",
      },
    });
  }

  #isComposingOrCompleting(event) {
    return event.isComposing || isAutocompleteOpen();
  }

  #refreshTextareaHeight(textarea = this.editor?.element) {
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

  #deleteEmptyMessage() {
    new ChatMessageInteractor(
      getOwner(this),
      this.draft,
      this.context
    ).delete();
    this.resetDraft();
  }

  <template>
    {{! eslint-disable ember/template-no-pointer-down-event-binding }}
    {{! eslint-disable ember/template-no-invalid-interactive }}

    <div
      class={{dConcatClass
        "chat-composer__wrapper"
        (if this.buttonsBesideInput "--buttons-beside-input")
      }}
    >
      {{#if this.shouldRenderMessageDetails}}
        <ChatComposerMessageDetails
          @cancelAction={{this.resetDraft}}
          @message={{if this.draft.editing this.draft this.draft.inReplyTo}}
        />
      {{/if}}

      <div
        aria-label={{i18n "chat.aria_roles.composer"}}
        class={{dConcatClass
          "chat-composer"
          (if this.isFocused "is-focused")
          (if this.pane.sending "is-sending")
          (if this.sendEnabled "is-send-enabled" "is-send-disabled")
          (if this.disabled "is-disabled" "is-enabled")
          (if this.draft.draftSaved "is-draft-saved" "is-draft-unsaved")
        }}
        role="region"
        {{didUpdate this.didUpdateMessage this.draft}}
        {{didUpdate this.didUpdateInReplyTo this.draft.inReplyTo}}
        {{didInsert this.setup}}
        {{willDestroy this.teardown}}
        {{willDestroy this.cancelPersistDraft}}
      >
        <div class="chat-composer__outer-container">
          {{#if this.buttonsBesideInput}}
            <ChatComposerDropdown
              @buttons={{this.dropdownButtons}}
              @isDisabled={{this.disabled}}
            />
          {{/if}}

          <div class="chat-composer__inner-container">
            {{#if
              (and
                this.useRichEditor this.contextualToolbar (not this.disabled)
              )
            }}
              <div
                aria-label={{i18n "chat.composer.formatting"}}
                class="chat-composer__contextual-toolbar"
                role="toolbar"
              >
                <ToolbarButtons @data={{this.contextualToolbar}} />
              </div>
            {{else if this.showFormattingRow}}
              <div
                aria-label={{i18n "chat.composer.formatting"}}
                class="chat-composer__formatting-bar"
                inert={{not this.editor}}
                role="toolbar"
                {{on "mousedown" this.trapMouseDown}}
              >
                <ToolbarButtons @data={{this.formattingToolbar}} />
              </div>
            {{/if}}

            <div class="chat-composer__input-row">
              {{#unless this.buttonsBesideInput}}
                <ChatComposerDropdown
                  @buttons={{this.dropdownButtons}}
                  @isDisabled={{this.disabled}}
                />
              {{/unless}}

              <div
                class="chat-composer__input-container"
                {{on "click" this.focusOrPromptLogin}}
                {{didUpdate this.didUpdateEditorMode this.useRichEditor}}
              >
                {{#if this.editorComponent}}
                  <this.editorComponent
                    @change={{this.onInput}}
                    @class="chat-composer__input"
                    @disabled={{this.disabled}}
                    @eventPrefix={{null}}
                    @extensions={{this.richEditorExtensions}}
                    @focusIn={{this.onTextareaFocusIn}}
                    @focusOut={{this.onTextareaFocusOut}}
                    @globalMentions={{this.globalMentions}}
                    @hashtagContext="chat-composer"
                    @keymap={{this.keymap}}
                    @lineBreakOnEnter={{true}}
                    @markdownOptions={{this.markdownOptions}}
                    @onSetup={{this.setupEditor}}
                    @onSubmit={{this.onSend}}
                    @placeholder={{this.placeholder}}
                    @replaceToolbar={{this.replaceToolbar}}
                    @submitOnEnter={{this.submitOnEnter}}
                    @toggleRichEditor={{this.toggleEditor}}
                    @trailingParagraph={{false}}
                    @uploadFiles={{this.uploadFiles}}
                    @value={{this.draft.message}}
                  />
                {{/if}}
              </div>

              {{#each this.inlineButtons as |button|}}
                <DButton
                  aria-label={{button.ariaLabel}}
                  class={{dConcatClass
                    (concat "-" button.id)
                    button.classNames
                  }}
                  disabled={{or this.disabled button.disabled}}
                  tabindex={{if button.disabled -1 0}}
                  title={{button.title}}
                  @icon={{button.icon}}
                  {{on
                    "click"
                    (fn this.handleInlineButtonAction button.action)
                  }}
                  {{on "focus" (fn this.computeIsFocused true)}}
                  {{on "blur" (fn this.computeIsFocused false)}}
                />
              {{/each}}

              <PluginOutlet
                @name="chat-composer-inline-buttons"
                @outletArgs={{lazyHash composer=this channel=@channel}}
              />

              {{#unless this.buttonsBesideInput}}
                <ChatVoiceRecorder
                  @canAttachUploads={{this.canAttachUploads}}
                  @disabled={{this.disabled}}
                  @draft={{this.draft}}
                  @hasContent={{this.hasPendingContent}}
                  @onRecordingReady={{this.uploadRecording}}
                >
                  <DButton
                    class="-send"
                    disabled={{or this.disabled (not this.sendEnabled)}}
                    tabindex={{if this.sendEnabled 0 -1}}
                    title={{i18n "chat.composer.send"}}
                    @icon="paper-plane"
                    {{on "click" this.onSend}}
                    {{on "mousedown" this.trapMouseDown}}
                    {{on "focus" (fn this.computeIsFocused true)}}
                    {{on "blur" (fn this.computeIsFocused false)}}
                  />
                </ChatVoiceRecorder>
              {{/unless}}
            </div>
          </div>

          {{#if this.buttonsBesideInput}}
            <ChatVoiceRecorder
              @canAttachUploads={{this.canAttachUploads}}
              @disabled={{this.disabled}}
              @draft={{this.draft}}
              @hasContent={{this.hasPendingContent}}
              @onRecordingReady={{this.uploadRecording}}
            >
              <DButton
                class="-send"
                disabled={{or this.disabled (not this.sendEnabled)}}
                tabindex={{if this.sendEnabled 0 -1}}
                title={{i18n "chat.composer.send"}}
                @icon="paper-plane"
                {{on "click" this.onSend}}
                {{on "mousedown" this.trapMouseDown}}
                {{on "focus" (fn this.computeIsFocused true)}}
                {{on "blur" (fn this.computeIsFocused false)}}
              />
            </ChatVoiceRecorder>
          {{/if}}
        </div>

        {{#if this.showBroadcastOption}}
          <label class="chat-composer__broadcast-option checkbox-label">
            <input
              checked={{this.broadcastChecked}}
              type="checkbox"
              {{on "change" this.toggleBroadcast}}
            />
            <span>{{this.broadcastOptionLabel}}</span>
          </label>
        {{/if}}
      </div>

      {{#if this.canAttachUploads}}
        <ChatComposerUploads
          @composerInputEl={{this.editor.element}}
          @draft={{this.draft}}
          @existingUploads={{this.draft.uploads}}
          @fileUploadElementId={{this.fileUploadElementId}}
          @onRecordingUploaded={{this.sendUploadedRecording}}
          @onSetup={{this.setupUploads}}
          @onUploadChanged={{this.onUploadChanged}}
          @uploadDropZone={{@uploadDropZone}}
        />
      {{/if}}

      {{#if this.presenceChannelName}}
        <div class="chat-replying-indicator-container">
          <ChatReplyingIndicator
            @presenceChannelName={{this.presenceChannelName}}
          />
        </div>
      {{/if}}
    </div>
  </template>
}
