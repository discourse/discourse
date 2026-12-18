import { tracked } from "@glimmer/tracking";
import { registerDestructor } from "@ember/destroyable";
import Service, { service } from "@ember/service";
import { bind } from "discourse/lib/decorators";
import { deepEqual } from "discourse/lib/object";
import { ADMIN_PANEL, MAIN_PANEL } from "discourse/lib/sidebar/panels";
import { hasSidebarLinks } from "../lib/doc-index-tree.js";

export const SIDEBAR_DOCS_PANEL = "discourse-docs-sidebar";

export default class DocCategorySidebarService extends Service {
  @service router;
  @service messageBus;
  @service sidebarState;
  @service siteSettings;

  @tracked editorPreview = null;
  @tracked _indexCategoryId = null;
  @tracked _indexConfig = null;

  constructor() {
    super(...arguments);

    if (!this.siteSettings.documentation_enabled) {
      return;
    }

    this.router.on("routeDidChange", this, this.currentRouteChanged);
    this.messageBus.subscribe("/categories", this.maybeUpdateIndexContent);
    registerDestructor(this, () => {
      this.router.off("routeDidChange", this, this.currentRouteChanged);
      this.messageBus.unsubscribe("/categories", this.maybeUpdateIndexContent);
    });
  }

  get activeCategory() {
    if (this.sidebarState.currentPanel?.key === ADMIN_PANEL) {
      return;
    }

    return (
      this.router.currentRoute?.attributes?.category ||
      this.router.currentRoute?.parent?.attributes?.category
    );
  }

  get isEnabled() {
    return !!this._activeIndex;
  }

  get isVisible() {
    return this.sidebarState.isCurrentPanel(SIDEBAR_DOCS_PANEL);
  }

  get loading() {
    return this._loading;
  }

  get sectionsConfig() {
    return this.editorPreview?.sections ?? this._indexConfig ?? [];
  }

  previewWhileEditing(owner, category, getSections) {
    const preview = {
      category,
      get sections() {
        return getSections();
      },
    };
    this.editorPreview = preview;
    registerDestructor(owner, () => {
      if (this.editorPreview === preview) {
        this.editorPreview = null;
      }
    });
  }

  hideDocsSidebar() {
    if (!this.isVisible) {
      return;
    }

    this.sidebarState.setPanel(MAIN_PANEL);
  }

  showDocsSidebar() {
    this.sidebarState.setPanel(SIDEBAR_DOCS_PANEL);
    this.sidebarState.setSeparatedMode();
    this.sidebarState.hideSwitchPanelButtons();
  }

  disableDocsSidebar() {
    this.hideDocsSidebar();
    this._indexCategoryId = null;
    this._indexConfig = null;
  }

  @bind
  maybeUpdateIndexContent(data) {
    this.#maybeForceDocsSidebar(data);
  }

  @bind
  currentRouteChanged(transition) {
    if (transition.isAborted) {
      return;
    }

    this.#maybeForceDocsSidebar();
  }

  #resolveActiveIndex(updates) {
    let category = this.activeCategory;

    while (category != null) {
      const categoryId = category.id;
      if (updates?.deleted_categories?.includes(categoryId)) {
        return {};
      }
      const update = updates?.categories?.find(
        (entry) => entry.id === categoryId
      );
      if (update?.doc_category_index !== undefined) {
        // Anonymous sessions don't merge category broadcasts into the site model.
        category.set("doc_category_index", update.doc_category_index);
      }

      const indexConfig = category.doc_category_index;
      if (indexConfig) {
        return { categoryId, indexConfig };
      }

      category = category.parentCategory;
    }

    return {};
  }

  #maybeForceDocsSidebar(updates) {
    const { categoryId, indexConfig: newIndexConfig } =
      this.#resolveActiveIndex(updates);

    if (!hasSidebarLinks(newIndexConfig)) {
      this.disableDocsSidebar();
      return;
    }

    if (
      this._indexCategoryId !== categoryId ||
      !deepEqual(this._indexConfig, newIndexConfig)
    ) {
      this._indexCategoryId = categoryId;
      this._indexConfig = newIndexConfig;
      this.showDocsSidebar();
    }
  }
}
