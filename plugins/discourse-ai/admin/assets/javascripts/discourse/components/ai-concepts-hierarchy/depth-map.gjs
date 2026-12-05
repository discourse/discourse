import Component from "@glimmer/component";
import { cached, tracked } from "@glimmer/tracking";
import { fn, hash } from "@ember/helper";
import { on } from "@ember/modifier";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import { modifier } from "ember-modifier";
import { ajax } from "discourse/lib/ajax";
import DButton from "discourse/ui-kit/d-button";
import DFilterInput from "discourse/ui-kit/d-filter-input";
import DNativeSelect from "discourse/ui-kit/d-native-select";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";
import Inspector from "discourse/plugins/discourse-ai/discourse/components/ai-concepts-hierarchy/inspector";
import Lineage from "discourse/plugins/discourse-ai/discourse/components/ai-concepts-hierarchy/lineage";
import {
  layoutDepthMap,
  matchesConceptFilter,
} from "discourse/plugins/discourse-ai/discourse/lib/concept-hierarchy";

const SCOPES = ["deep", "top", "all"];
const METRICS = ["concepts", "topics"];
const SCOPE_MIN_TREES = 12;
const NEIGHBORS_LIMIT = 5;
const COMPACT_ROWS = 2;
const ROOMY_ROWS = 3;

const round = (value) => Math.round(value * 100) / 100;

const revealWhenSelected = modifier((element, [isSelected]) => {
  if (isSelected) {
    element.scrollIntoView({ block: "nearest", inline: "nearest" });
  }
});

export default class DepthMap extends Component {
  @service siteSettings;

  #details = tracked(null);
  #detailsCache = new Map();
  #filter = tracked("");
  #focusId = tracked(null);
  #metric = tracked("concepts");
  #scope = tracked("auto");

  constructor() {
    super(...arguments);

    const selectedNode = this.selectedNode;
    if (selectedNode) {
      const root = selectedNode.ancestors[0] ?? selectedNode;
      const shownRoots = layoutDepthMap(this.args.forest.roots).columns[0];

      if (!shownRoots?.cells.some((cell) => cell.node === root)) {
        this.#scope.value = "all";
      }

      this.#loadDetails(selectedNode.id);
    }
  }

  get filter() {
    return this.#filter.value;
  }

  get metric() {
    return this.#metric.value;
  }

  get metricOptions() {
    return METRICS.map((value) => ({
      value,
      label: i18n(`discourse_ai.concepts.hierarchy.depth_map.metrics.${value}`),
    }));
  }

  get scopeOptions() {
    const { stats } = this.args.forest;

    return SCOPES.filter(
      (value) => value !== "deep" || stats.deepTreeCount
    ).map((value) => ({
      value,
      label: i18n(`discourse_ai.concepts.hierarchy.depth_map.scopes.${value}`),
    }));
  }

  get canChangeScope() {
    return (
      !this.focusNode && this.args.forest.stats.treeCount > SCOPE_MIN_TREES
    );
  }

  get focusNode() {
    return this.args.forest.byId.get(this.#focusId.value) || null;
  }

  get selectedNode() {
    return this.args.forest.byId.get(this.args.selectedId) || null;
  }

  get selectedDetails() {
    const details = this.#details.value;
    return details?.id === this.selectedNode?.id ? details : null;
  }

  get neighbors() {
    const node = this.selectedNode;
    const rootOf = (other) => other.ancestors[0] ?? other;

    return (this.selectedDetails?.neighbors || [])
      .map((neighbor) => ({
        node: this.args.forest.byId.get(neighbor.id),
        similarity: i18n("discourse_ai.concepts.hierarchy.percent", {
          value: Math.round((neighbor.similarity || 0) * 100),
        }),
      }))
      .filter(
        (neighbor) => neighbor.node && rootOf(neighbor.node) !== rootOf(node)
      )
      .slice(0, NEIGHBORS_LIMIT);
  }

  @cached
  get layout() {
    return layoutDepthMap(this.args.forest.roots, {
      metric: this.metric,
      scope: this.#scope.value,
      focusNode: this.focusNode,
    });
  }

  @cached
  get columns() {
    const { forest, levelFilter } = this.args;
    const query = this.filter.trim().toLowerCase();
    const selectedNode = this.selectedNode;
    let highlighted = null;

    if (query || levelFilter !== null) {
      highlighted = new Set();

      for (const node of forest.allNodes) {
        if (
          (!query || matchesConceptFilter(node, query)) &&
          (levelFilter === null || node.depth === levelFilter)
        ) {
          highlighted.add(node);
          node.ancestors.forEach((ancestor) => highlighted.add(ancestor));
        }
      }
    }

    return this.layout.columns.map((column) => ({
      ...column,
      cells: column.cells.map(({ node, top, rows }) => ({
        node,
        isSelected: node === selectedNode,
        isDimmed: Boolean(highlighted) && !highlighted.has(node),
        isCompact: rows < COMPACT_ROWS,
        isRoomy: rows >= ROOMY_ROWS,
        style: trustHTML(
          `--ai-concepts-depth-map-cell-top: ${round(top)}; --ai-concepts-depth-map-cell-rows: ${round(rows)}`
        ),
      })),
    }));
  }

  get gridStyle() {
    const { columns, rows } = this.layout;
    return trustHTML(
      `--ai-concepts-depth-map-columns: ${columns.length}; --ai-concepts-depth-map-rows: ${round(rows)}`
    );
  }

  @action
  onFilterInput(event) {
    this.#filter.value = event.target.value;
  }

  @action
  clearFilter() {
    this.#filter.value = "";
  }

  @action
  setScope(value) {
    this.#scope.value = value;
  }

  @action
  setMetric(value) {
    this.#metric.value = value;
  }

  @action
  select(node) {
    this.args.onSelect?.(node.id);
    this.#loadDetails(node.id);
  }

  @action
  zoom(node) {
    this.#focusId.value = node?.id ?? null;
  }

  async #loadDetails(conceptId) {
    if (!this.#detailsCache.has(conceptId)) {
      try {
        const response = await ajax(
          `/admin/plugins/discourse-ai/ai-concepts/${conceptId}.json`
        );
        this.#detailsCache.set(conceptId, {
          id: conceptId,
          description: response.ai_concept?.description,
          neighbors: response.neighbor_concepts || [],
        });
      } catch {
        // the inspector still works from the tree data alone
        return;
      }
    }

    if (!this.isDestroying) {
      this.#details.value = this.#detailsCache.get(conceptId);
    }
  }

  <template>
    <div class="ai-concepts-depth-map">
      <div class="ai-concepts-depth-map__toolbar">
        <DFilterInput
          placeholder={{i18n
            "discourse_ai.concepts.hierarchy.filter_placeholder"
          }}
          @containerClass="ai-concepts-depth-map__filter"
          @filterAction={{this.onFilterInput}}
          @icons={{hash left="magnifying-glass"}}
          @onClearInput={{this.clearFilter}}
          @value={{this.filter}}
        />
        {{#if this.canChangeScope}}
          {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
          {{#if this.siteSettings.enable_new_select_controls}}
            <DSelect
              class="ai-concepts-depth-map__scope"
              @clearMode="never"
              @labelField="label"
              @onChange={{this.setScope}}
              @options={{this.scopeOptions}}
              @texts={{hash
                ariaLabel=(i18n
                  "discourse_ai.concepts.hierarchy.depth_map.scope_label"
                )
              }}
              @value={{this.layout.scope}}
              @valueField="value"
              @variant="static"
            />
          {{else}}
            <DNativeSelect
              aria-label={{i18n
                "discourse_ai.concepts.hierarchy.depth_map.scope_label"
              }}
              class="ai-concepts-depth-map__scope"
              @includeNone={{false}}
              @onChange={{this.setScope}}
              @value={{this.layout.scope}}
              as |select|
            >
              {{#each this.scopeOptions as |option|}}
                <select.Option @value={{option.value}}>
                  {{option.label}}
                </select.Option>
              {{/each}}
            </DNativeSelect>
          {{/if}}
        {{/if}}
        {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
        {{#if this.siteSettings.enable_new_select_controls}}
          <DSelect
            class="ai-concepts-depth-map__metric"
            @clearMode="never"
            @labelField="label"
            @onChange={{this.setMetric}}
            @options={{this.metricOptions}}
            @texts={{hash
              ariaLabel=(i18n
                "discourse_ai.concepts.hierarchy.depth_map.metric_label"
              )
            }}
            @value={{this.metric}}
            @valueField="value"
            @variant="static"
          />
        {{else}}
          <DNativeSelect
            aria-label={{i18n
              "discourse_ai.concepts.hierarchy.depth_map.metric_label"
            }}
            class="ai-concepts-depth-map__metric"
            @includeNone={{false}}
            @onChange={{this.setMetric}}
            @value={{this.metric}}
            as |select|
          >
            {{#each this.metricOptions as |option|}}
              <select.Option @value={{option.value}}>
                {{option.label}}
              </select.Option>
            {{/each}}
          </DNativeSelect>
        {{/if}}
      </div>

      {{#if this.focusNode}}
        <Lineage
          class="ai-concepts-depth-map__focus"
          @node={{this.focusNode}}
          @onReset={{fn this.zoom null}}
          @onSelect={{this.zoom}}
          @resetLabel="discourse_ai.concepts.hierarchy.all_concepts"
        />
      {{/if}}

      <div class="ai-concepts-depth-map__body">
        <div class="ai-concepts-depth-map__canvas">
          {{#if this.columns.length}}
            <div class="ai-concepts-depth-map__scroller">
              <div class="ai-concepts-depth-map__grid" style={{this.gridStyle}}>
                {{#each this.columns key="level" as |column|}}
                  <div
                    class={{dConcatClass
                      "ai-concepts-depth-map__column"
                      (if column.isDeep "--deep")
                    }}
                    data-level={{column.level}}
                  >
                    <div class="ai-concepts-depth-map__column-heading">
                      {{#if column.isDeep}}
                        {{dIcon "triangle-exclamation"}}
                      {{/if}}
                      {{i18n
                        "discourse_ai.concepts.hierarchy.level"
                        level=column.level
                      }}
                    </div>
                    <div class="ai-concepts-depth-map__cells">
                      {{#each column.cells key="node.id" as |cell|}}
                        <button
                          aria-pressed={{if cell.isSelected "true" "false"}}
                          class={{dConcatClass
                            "ai-concepts-depth-map__cell"
                            (if cell.node.isInversion "--inversion")
                            (if cell.isCompact "--compact")
                            (if cell.isRoomy "--roomy")
                            (if cell.isDimmed "--dimmed")
                          }}
                          data-concept-id={{cell.node.id}}
                          style={{cell.style}}
                          title={{cell.node.name}}
                          type="button"
                          {{on "click" (fn this.select cell.node)}}
                          {{revealWhenSelected cell.isSelected}}
                        >
                          <span class="ai-concepts-depth-map__cell-label">
                            <span class="ai-concepts-depth-map__cell-name">
                              {{#if cell.node.isInversion}}
                                {{dIcon "triangle-exclamation"}}
                              {{/if}}
                              {{cell.node.name}}
                            </span>
                            <span class="ai-concepts-depth-map__cell-meta">
                              {{i18n
                                "discourse_ai.concepts.hierarchy.topics_count"
                                count=cell.node.totalTopics
                              }}
                            </span>
                          </span>
                        </button>
                      {{/each}}
                    </div>
                  </div>
                {{/each}}
              </div>
            </div>
          {{else}}
            <p class="ai-concepts-depth-map__empty">
              {{i18n "discourse_ai.concepts.hierarchy.depth_map.empty"}}
            </p>
          {{/if}}

          <p class="ai-concepts-depth-map__footnote">
            {{#if (gt this.layout.hiddenTreeCount 0)}}
              {{i18n
                "discourse_ai.concepts.hierarchy.depth_map.hidden_trees"
                count=this.layout.hiddenTreeCount
              }}
            {{/if}}
            {{#if (gt @forest.stats.standaloneCount 0)}}
              {{i18n
                "discourse_ai.concepts.hierarchy.depth_map.standalone"
                count=@forest.stats.standaloneCount
              }}
            {{/if}}
            <DButton
              class="btn-link ai-concepts-depth-map__show-tree"
              @action={{@onShowTree}}
              @label="discourse_ai.concepts.hierarchy.depth_map.show_tree"
            />
          </p>
        </div>

        {{#if this.selectedNode}}
          <Inspector
            @details={{this.selectedDetails}}
            @isSaving={{@isSaving}}
            @neighbors={{this.neighbors}}
            @node={{this.selectedNode}}
            @onDetach={{@onDetach}}
            @onMerge={{@onMerge}}
            @onMoveUp={{@onMoveUp}}
            @onSelect={{this.select}}
            @onZoom={{this.zoom}}
          />
        {{else}}
          <aside class="ai-concepts-inspector --empty">
            {{i18n "discourse_ai.concepts.hierarchy.inspector.empty"}}
          </aside>
        {{/if}}
      </div>
    </div>
  </template>
}
