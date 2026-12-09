import { tracked } from "@glimmer/tracking";
import { bind } from "discourse/lib/decorators";
import Topic from "discourse/models/topic";
import { i18n } from "discourse-i18n";
import { hasSidebarLinks } from "./doc-index-tree.js";

const MODE_NONE = "none";
const MODE_TOPIC = "topic";
const MODE_DIRECT = "direct";

export default class DocIndexModeState {
  @tracked mode;
  @tracked indexTopic = null;
  @tracked loadingIndexTopic;
  @tracked indexTopicContent = [];

  #category;
  #form;
  #getTransientData;
  #dialog;
  #owner;
  #revision;

  constructor({ category, form, getTransientData, dialog, owner }) {
    this.#category = category;
    this.#form = form;
    this.#getTransientData = getTransientData;
    this.#dialog = dialog;
    this.#owner = owner;
    this.#revision =
      getTransientData()?.doc_index_revision ?? category.doc_index_revision;
    this.mode = this.initialMode;
    this.loadingIndexTopic = !!this.indexTopicId;
  }

  get category() {
    return this.#category;
  }

  get initialMode() {
    if (this.#category.isNew) {
      return MODE_DIRECT;
    }
    const topicId =
      this.#getTransientData()?.doc_index_topic_id ??
      this.#category.doc_index_topic_id;
    if (topicId != null && topicId > 0) {
      return MODE_TOPIC;
    }
    if (topicId === -1) {
      return MODE_DIRECT;
    }
    return MODE_NONE;
  }

  get indexTopicId() {
    const id =
      this.#getTransientData()?.doc_index_topic_id ??
      this.#category.doc_index_topic_id;
    return id > 0 ? id : null;
  }

  get isNoneMode() {
    return this.mode === MODE_NONE;
  }

  get isTopicMode() {
    return this.mode === MODE_TOPIC;
  }

  get isDirectMode() {
    return this.mode === MODE_DIRECT;
  }

  get inheritedIndexCategory() {
    if (!this.isNoneMode) {
      return null;
    }

    let category = this.#category?.parentCategory;
    while (category) {
      if (category.doc_category_index) {
        return hasSidebarLinks(category.doc_category_index) ? category : null;
      }
      category = category.parentCategory;
    }

    return null;
  }

  get indexData() {
    return (
      this.#category.doc_index_editor_sections ??
      this.#category.doc_category_index
    );
  }

  get currentModeLabel() {
    if (this.isTopicMode) {
      return i18n(
        "documentation.category_settings.sidebar_structure_editor.mode_topic"
      );
    } else if (this.isDirectMode) {
      return i18n(
        "documentation.category_settings.sidebar_structure_editor.mode_direct"
      );
    }
    return i18n(
      "documentation.category_settings.sidebar_structure_editor.mode_none"
    );
  }

  get searchFilters() {
    if (!this.#category.id) {
      return "in:title include:unlisted";
    }
    return `in:title include:unlisted category:=${this.#category.id}`;
  }

  get topicErrorMessage() {
    if (this.loadingIndexTopic) {
      return;
    }

    if (this.indexTopicId && !this.indexTopic) {
      return i18n(
        "documentation.category_settings.index_topic.errors.topic_not_found"
      );
    }

    if (this.indexTopic && this.indexTopic.category_id !== this.#category.id) {
      return i18n(
        "documentation.category_settings.index_topic.errors.mismatched_category",
        { category_name: this.indexTopic.category?.name }
      );
    }
  }

  @bind
  captureRevision() {
    if (
      this.#revision &&
      this.#getTransientData()?.doc_index_revision !== this.#revision
    ) {
      this.#form.set("doc_index_revision", this.#revision);
    }
  }

  @bind
  async loadIndexTopic() {
    if (!this.indexTopicId) {
      return;
    }

    this.loadingIndexTopic = true;
    try {
      const topic = await Topic.find(this.indexTopicId, {});
      if (this.#owner?.isDestroying || this.#owner?.isDestroyed) {
        return;
      }
      this.indexTopic = topic;
      this.indexTopicContent = [topic];
    } finally {
      if (!this.#owner?.isDestroying && !this.#owner?.isDestroyed) {
        this.loadingIndexTopic = false;
      }
    }
  }

  @bind
  switchToNoneMode(dMenu) {
    dMenu.close();

    if (this.isNoneMode) {
      return;
    }

    this.#applyNoneMode();
  }

  @bind
  switchToDirectMode(dMenu) {
    dMenu.close();
    if (this.isDirectMode) {
      return;
    }
    if (this.isTopicMode && this.indexTopicId) {
      this.#dialog.yesNoConfirm({
        message: i18n(
          "documentation.category_settings.sidebar_structure_editor.switch_to_direct_warning"
        ),
        didConfirm: () => {
          this.captureRevision();
          this.mode = MODE_DIRECT;
          this.#form.set("doc_index_topic_id", -1);
        },
      });
      return;
    }
    this.captureRevision();
    this.mode = MODE_DIRECT;
    this.#form.set("doc_index_topic_id", -1);
  }

  @bind
  switchToTopicMode(dMenu) {
    dMenu.close();

    if (this.isTopicMode) {
      return;
    }

    this.#applyTopicMode();
  }

  @bind
  onChangeIndexTopic(topicId, topic) {
    this.captureRevision();
    this.indexTopic = topic;
    this.indexTopicContent = topic ? [topic] : [];
    this.#form.set("doc_index_topic_id", topicId);
  }

  reset() {
    this.#revision = this.#category.doc_index_revision;
    this.mode = this.initialMode;
    this.indexTopic = null;
    this.indexTopicContent = [];

    if (this.indexTopicId) {
      this.loadIndexTopic();
    }
  }

  #applyNoneMode() {
    this.captureRevision();
    this.mode = MODE_NONE;
    this.#form.set("doc_index_topic_id", null);
    // An empty array clears the saved index.
    this.#form.set("doc_index_sections", "[]");
  }

  #applyTopicMode() {
    this.captureRevision();
    this.mode = MODE_TOPIC;
    this.#form.set("doc_index_topic_id", null);
    // Null skips the section update so the index topic can supply its own links.
    this.#form.set("doc_index_sections", null);
  }
}
