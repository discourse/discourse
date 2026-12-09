import Component from "@glimmer/component";
import { cached, tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import { i18n } from "discourse-i18n";
import DepthMap from "discourse/plugins/discourse-ai/discourse/components/ai-concepts-hierarchy/depth-map";
import Summary from "discourse/plugins/discourse-ai/discourse/components/ai-concepts-hierarchy/summary";
import Tree from "discourse/plugins/discourse-ai/discourse/components/ai-concepts-hierarchy/tree";
import {
  buildConceptForest,
  reparentConcept,
} from "discourse/plugins/discourse-ai/discourse/lib/concept-hierarchy";
import showLazyModal from "../lib/show-lazy-modal.js";

export default class AiConceptsHierarchy extends Component {
  @service modal;
  @service toasts;

  #isSaving = tracked(false);
  #levelFilter = tracked(null);
  #maxDepth = tracked(undefined);
  #nodes = tracked(null);

  constructor() {
    super(...arguments);
    this.#load();
  }

  @cached
  get forest() {
    return buildConceptForest(this.#nodes.value ?? [], {
      maxDepth: this.#maxDepth.value,
    });
  }

  get isLoading() {
    return this.#nodes.value === null;
  }

  get isSaving() {
    return this.#isSaving.value;
  }

  get levelFilter() {
    return this.#levelFilter.value;
  }

  @action
  toggleLevelFilter(depth) {
    this.#levelFilter.value = this.levelFilter === depth ? null : depth;
  }

  @action
  moveUp(node) {
    const grandparent = node.parentNode?.parentNode;

    if (!grandparent) {
      return this.detach(node);
    }

    return this.#reparent(
      node,
      grandparent.id,
      i18n("discourse_ai.concepts.hierarchy.moved_up", {
        name: node.name,
        parent: grandparent.name,
      })
    );
  }

  @action
  detach(node) {
    return this.#reparent(
      node,
      null,
      i18n("discourse_ai.concepts.hierarchy.detached", { name: node.name })
    );
  }

  @action
  merge(node) {
    showLazyModal(
      this.modal,
      () =>
        import("discourse/plugins/discourse-ai/discourse/components/modal/ai-concept-merge-modal"),
      {
        model: {
          concept: { id: node.id, name: node.name },
          onMerged: () => this.#reload(),
        },
      }
    );
  }

  async #load() {
    try {
      const response = await ajax(
        "/admin/plugins/discourse-ai/ai-concepts/tree.json"
      );

      if (!this.isDestroying) {
        this.#maxDepth.value = response.meta?.max_depth;
        this.#nodes.value = response.nodes || [];
      }
    } catch (error) {
      if (!this.isDestroying) {
        this.#nodes.value ??= [];
        popupAjaxError(error);
      }
    }
  }

  async #reload() {
    await this.#load();
    this.args.onChanged?.();
  }

  async #reparent(node, parentId, message) {
    if (this.isSaving) {
      return;
    }

    this.#isSaving.value = true;

    try {
      await reparentConcept(node.id, parentId);
      this.toasts.success({ data: { message }, duration: "short" });
      await this.#reload();
    } catch (error) {
      popupAjaxError(error);
    } finally {
      this.#isSaving.value = false;
    }
  }

  <template>
    <div class="ai-concepts-hierarchy">
      <DConditionalLoadingSpinner @condition={{this.isLoading}}>
        <Summary
          @levelFilter={{this.levelFilter}}
          @onToggleLevel={{this.toggleLevelFilter}}
          @stats={{this.forest.stats}}
        />

        {{#if (eq @view "tree")}}
          <Tree
            @forest={{this.forest}}
            @isSaving={{this.isSaving}}
            @levelFilter={{this.levelFilter}}
            @onDetach={{this.detach}}
            @onMerge={{this.merge}}
            @onMoveUp={{this.moveUp}}
          />
        {{else}}
          <DepthMap
            @forest={{this.forest}}
            @isSaving={{this.isSaving}}
            @levelFilter={{this.levelFilter}}
            @onDetach={{this.detach}}
            @onMerge={{this.merge}}
            @onMoveUp={{this.moveUp}}
            @onSelect={{@onSelect}}
            @onShowTree={{@onShowTree}}
            @selectedId={{@selectedId}}
          />
        {{/if}}
      </DConditionalLoadingSpinner>
    </div>
  </template>
}
