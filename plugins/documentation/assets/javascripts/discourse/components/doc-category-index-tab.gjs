import Component from "@glimmer/component";
import { cached, tracked } from "@glimmer/tracking";
import { registerDestructor } from "@ember/destroyable";
import { action } from "@ember/object";
import didInsert from "@ember/render-modifiers/modifiers/did-insert";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import TopicChooser from "discourse/select-kit/components/topic-chooser";
import { i18n } from "discourse-i18n";
import DocIndexModeState from "../lib/doc-index-mode-state.js";
import { hasSidebarLinks } from "../lib/doc-index-tree.js";
import validateDocIndexSections from "../lib/doc-index-validation.js";
import DocCategoryIndexEditor from "./doc-category-index-editor/index.gjs";
import DocIndexModeSelector from "./doc-index-mode-selector.gjs";

const INDEX_FIELDS = [
  "doc_index_topic_id",
  "doc_index_sections",
  "doc_index_revision",
  "_docIndexEditorState",
];

const initialIndexValidators = new WeakSet();

function reportIndexErrors(errors, addError) {
  if (errors.length) {
    addError?.("doc_index_sections", {
      title: i18n(
        "documentation.category_settings.sidebar_structure_editor.mode_direct"
      ),
      message: errors.join(" "),
    });
    return true;
  }
}

function validateInitialIndex(data, { addError, removeError } = {}) {
  const sections = data?._docIndexEditorState;
  if (!sections || !data.category_type_settings?.doc_initial_index) {
    return;
  }
  removeError("doc_index_sections");
  if (data.category_type_ids.includes("documentation")) {
    return reportIndexErrors(validateDocIndexSections(sections), addError);
  }
}

export default class DocCategoryIndexTab extends Component {
  @service dialog;
  @service docCategorySidebar;
  @service router;
  @service siteSettings;

  @tracked toolbarElement = null;
  modeState = new DocIndexModeState({
    category: this.args.category,
    form: this.args.form,
    getTransientData: () => this.args.transientData,
    dialog: this.dialog,
    owner: this,
  });
  #editorInstance = tracked(null);
  #savedFormValues;
  #removeIndexError;
  #discarding = false;
  #confirmingNavigation = false;

  constructor() {
    super(...arguments);
    if (this.args.category.isNew) {
      // The category form can submit the draft after this tab unmounts.
      const register = this.args.registerValidator;
      if (!initialIndexValidators.has(register)) {
        register(validateInitialIndex);
        initialIndexValidators.add(register);
      }
      return;
    }
    this.#savedFormValues = Object.fromEntries(
      INDEX_FIELDS.map((name) => [name, this.args.transientData?.[name]])
    );
    this.router.on("routeWillChange", this.checkUnsavedIndex);
    registerDestructor(this, () =>
      this.router.off("routeWillChange", this.checkUnsavedIndex)
    );
    this.args.registerValidator((data, { addError, removeError } = {}) => {
      if (this.isDestroying || this.#discarding) {
        return;
      }
      this.#removeIndexError = () => removeError?.("doc_index_sections");
      this.#removeIndexError();

      if (!this.modeState.isDirectMode || !this.#editorInstance.value) {
        return;
      }

      return reportIndexErrors(
        this.#editorInstance.value.validationErrors,
        addError
      );
    });
    this.args.registerAfterReset(() => {
      if (!this.isDestroying) {
        this.modeState.reset();
      }
    });
  }

  get showEditorOption() {
    return (
      this.siteSettings.documentation_index_editor ||
      this.modeState.isDirectMode
    );
  }

  @cached
  get previewSections() {
    if (this.modeState.isNoneMode) {
      return this.modeState.inheritedIndexCategory?.doc_category_index;
    }
    if (this.modeState.isTopicMode) {
      return this.modeState.indexTopicId ===
        this.args.category.doc_index_topic_id &&
        hasSidebarLinks(this.modeState.indexData)
        ? this.modeState.indexData
        : null;
    }
    return (
      this.#editorInstance.value?.previewSections ??
      this.modeState.indexData ??
      []
    );
  }

  @action
  registerSidebarPreview() {
    this.docCategorySidebar.previewWhileEditing(
      this,
      this.args.category,
      () => this.previewSections
    );
  }

  @action
  checkUnsavedIndex(transition) {
    if (transition.isAborted) {
      return;
    }
    if (this.#discarding) {
      return;
    }
    const from = transition.from;
    const to = transition.to;
    if (
      !from?.name?.startsWith("editCategory.tabs") ||
      from.params.tab !== "documentation" ||
      (to?.name === from.name &&
        to.params.tab === "documentation" &&
        JSON.stringify(to.parent?.params) ===
          JSON.stringify(from.parent?.params))
    ) {
      return;
    }
    const changed = INDEX_FIELDS.some(
      (name) =>
        JSON.stringify(this.args.transientData?.[name]) !==
        JSON.stringify(this.#savedFormValues[name])
    );
    if (!changed) {
      return;
    }

    transition.abort();
    if (this.#confirmingNavigation) {
      return;
    }
    this.#confirmingNavigation = true;
    this.dialog.confirm({
      message: i18n(
        "documentation.category_settings.sidebar_structure_editor.unsaved_navigation"
      ),
      confirmButtonLabel:
        "documentation.category_settings.sidebar_structure_editor.discard_and_leave",
      cancelButtonLabel:
        "documentation.category_settings.sidebar_structure_editor.stay",
      didCancel: () => {
        this.#confirmingNavigation = false;
      },
      didConfirm: () => {
        this.#discarding = true;
        for (const name of INDEX_FIELDS) {
          this.args.form.set(name, this.#savedFormValues[name]);
          this.args.form.commitField(name);
        }
        this.#removeIndexError?.();
        transition.retry();
      },
    });
  }

  @action
  registerEditor(editor) {
    this.#editorInstance.value = editor;
  }

  @action
  registerToolbarElement(element) {
    this.toolbarElement = element;
  }

  <template>
    <fieldset
      class="doc-category-index-tab"
      {{didInsert this.modeState.loadIndexTopic}}
      {{didInsert this.registerSidebarPreview}}
    >
      <div class="doc-category-index-tab__header">
        {{#if @category.id}}
          <div class="doc-category-index-tab__mode-selector">
            <DocIndexModeSelector
              @currentModeLabel={{this.modeState.currentModeLabel}}
              @onSwitchToDirect={{this.modeState.switchToDirectMode}}
              @onSwitchToNone={{this.modeState.switchToNoneMode}}
              @onSwitchToTopic={{this.modeState.switchToTopicMode}}
              @showEditorOption={{this.showEditorOption}}
            />
          </div>
        {{/if}}
        <div
          class="doc-category-index-tab__toolbar"
          {{didInsert this.registerToolbarElement}}
        ></div>
      </div>

      {{#if this.modeState.isNoneMode}}
        <p class="doc-category-index-tab__none-help">
          {{#if this.modeState.inheritedIndexCategory}}
            {{i18n
              "documentation.category_settings.sidebar_structure_editor.inherited_mode_help"
              category_name=this.modeState.inheritedIndexCategory.name
            }}
          {{else}}
            {{i18n
              "documentation.category_settings.sidebar_structure_editor.none_mode_help"
            }}
          {{/if}}
        </p>
      {{else if this.modeState.isTopicMode}}
        <div class="doc-category-index-tab__topic-mode">
          <p class="doc-category-index-tab__topic-help">
            {{trustHTML
              (i18n
                "documentation.category_settings.sidebar_structure_editor.topic_mode_help"
              )
            }}
          </p>
          <TopicChooser
            @content={{this.modeState.indexTopicContent}}
            @onChange={{this.modeState.onChangeIndexTopic}}
            @options={{hash additionalFilters=this.modeState.searchFilters}}
            @value={{this.modeState.indexTopicId}}
          />
          {{#if this.modeState.topicErrorMessage}}
            <div class="doc-category-index-tab__error">
              {{this.modeState.topicErrorMessage}}
            </div>
          {{/if}}
        </div>
      {{/if}}

      {{#if this.modeState.isDirectMode}}
        <DocCategoryIndexEditor
          @captureRevision={{this.modeState.captureRevision}}
          @category={{this.modeState.category}}
          @categoryId={{this.modeState.category.id}}
          @form={{@form}}
          @indexData={{this.modeState.indexData}}
          @onRegisterEditor={{this.registerEditor}}
          @registerAfterReset={{@registerAfterReset}}
          @toolbarElement={{this.toolbarElement}}
          @transientData={{@transientData}}
        />
      {{/if}}
    </fieldset>
  </template>
}
