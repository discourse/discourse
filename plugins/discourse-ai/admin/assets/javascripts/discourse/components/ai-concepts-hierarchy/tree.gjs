import Component from "@glimmer/component";
import { cached, tracked } from "@glimmer/tracking";
import { concat, fn, hash } from "@ember/helper";
import { action } from "@ember/object";
import { LinkTo } from "@ember/routing";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import DMenu from "discourse/float-kit/components/d-menu";
import DButton from "discourse/ui-kit/d-button";
import DDropdownMenu from "discourse/ui-kit/d-dropdown-menu";
import DFilterInput from "discourse/ui-kit/d-filter-input";
import DNativeSelect from "discourse/ui-kit/d-native-select";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";
import Lineage from "discourse/plugins/discourse-ai/discourse/components/ai-concepts-hierarchy/lineage";
import { matchesConceptFilter } from "discourse/plugins/discourse-ai/discourse/lib/concept-hierarchy";

const ROW_BATCH = 100;
const AUTO_EXPAND_ROOTS_LIMIT = 30;

const PRESETS = {
  all: null,
  deep: (node) => node.isDeep,
  inversion: (node) => node.isInversion,
  single_child: (node) => node.isSingleChildLink,
  standalone: (node) => node.isStandalone,
  candidate: (node) => node.status === "candidate",
};

const indentStyle = (indent) =>
  trustHTML(`--ai-concepts-tree-indent: ${Number(indent)}`);

export default class Tree extends Component {
  @service siteSettings;

  #expandedIds = tracked(new Set());
  #filter = tracked("");
  #focusId = tracked(null);
  #preset = tracked("all");
  #rowLimit = tracked(ROW_BATCH);

  constructor() {
    super(...arguments);

    const { roots } = this.args.forest;
    if (roots.length <= AUTO_EXPAND_ROOTS_LIMIT) {
      this.#expandedIds.value = new Set(
        roots.filter((root) => root.children.length).map((root) => root.id)
      );
    }
  }

  get filter() {
    return this.#filter.value;
  }

  get preset() {
    return this.#preset.value;
  }

  get presetOptions() {
    const { stats } = this.args.forest;
    const counts = {
      all: stats.total,
      deep: stats.deepCount,
      inversion: stats.inversionCount,
      single_child: stats.singleChildLinkCount,
      standalone: stats.standaloneCount,
      candidate: stats.candidateCount,
    };

    return Object.keys(PRESETS).map((value) => ({
      value,
      label: i18n(`discourse_ai.concepts.hierarchy.tree.presets.${value}`, {
        count: counts[value],
      }),
    }));
  }

  get focusNode() {
    return this.args.forest.byId.get(this.#focusId.value) || null;
  }

  get isFiltering() {
    return (
      Boolean(this.#query) ||
      this.preset !== "all" ||
      this.args.levelFilter !== null
    );
  }

  @cached
  get rows() {
    const { forest, levelFilter } = this.args;
    const query = this.#query;
    const preset = PRESETS[this.preset];
    const expandedIds = this.#expandedIds.value;
    const focusNode = this.focusNode;
    const baseDepth = focusNode ? focusNode.depth : 0;

    let matched = null;
    let kept = null;

    if (this.isFiltering) {
      matched = new Set();
      kept = new Set();

      for (const node of forest.allNodes) {
        if (
          (!query || matchesConceptFilter(node, query)) &&
          (!preset || preset(node)) &&
          (levelFilter === null || node.depth === levelFilter)
        ) {
          matched.add(node);
          kept.add(node);
          node.ancestors.forEach((ancestor) => kept.add(ancestor));
        }
      }
    }

    const rows = [];
    const walk = (node) => {
      if (kept && !kept.has(node)) {
        return;
      }

      const isExpanded = Boolean(kept) || expandedIds.has(node.id);
      rows.push({
        node,
        indent: node.depth - baseDepth,
        isExpanded,
        isContext: Boolean(matched) && !matched.has(node),
      });

      if (isExpanded) {
        node.children.forEach(walk);
      }
    };

    (focusNode ? [focusNode] : forest.roots).forEach(walk);

    return rows;
  }

  get visibleRows() {
    return this.rows.slice(0, this.#rowLimit.value);
  }

  get hiddenRowCount() {
    return Math.max(0, this.rows.length - this.#rowLimit.value);
  }

  get #query() {
    return this.filter.trim().toLowerCase();
  }

  @action
  onFilterInput(event) {
    this.#filter.value = event.target.value;
    this.#rowLimit.value = ROW_BATCH;
  }

  @action
  clearFilter() {
    this.#filter.value = "";
  }

  @action
  setPreset(value) {
    this.#preset.value = value;
    this.#rowLimit.value = ROW_BATCH;
  }

  @action
  toggleExpanded(node) {
    const next = new Set(this.#expandedIds.value);

    if (!next.delete(node.id)) {
      next.add(node.id);
    }

    this.#expandedIds.value = next;
  }

  @action
  expandAll() {
    this.#expandedIds.value = new Set(
      this.args.forest.allNodes
        .filter((node) => node.children.length)
        .map((node) => node.id)
    );
  }

  @action
  collapseAll() {
    this.#expandedIds.value = new Set();
    this.#rowLimit.value = ROW_BATCH;
  }

  @action
  focus(node, closeMenu) {
    closeMenu?.();
    this.#focusId.value = node?.id ?? null;
    this.#rowLimit.value = ROW_BATCH;

    if (node) {
      this.#expandedIds.value = new Set(this.#expandedIds.value).add(node.id);
    }
  }

  @action
  showMore() {
    this.#rowLimit.value += ROW_BATCH;
  }

  @action
  runAction(callback, node, closeMenu) {
    closeMenu();
    return callback(node);
  }

  <template>
    <div class="ai-concepts-tree">
      <div class="ai-concepts-tree__toolbar">
        <DFilterInput
          placeholder={{i18n
            "discourse_ai.concepts.hierarchy.filter_placeholder"
          }}
          @containerClass="ai-concepts-tree__filter"
          @filterAction={{this.onFilterInput}}
          @icons={{hash left="magnifying-glass"}}
          @onClearInput={{this.clearFilter}}
          @value={{this.filter}}
        />
        {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
        {{#if this.siteSettings.enable_new_select_controls}}
          <DSelect
            class="ai-concepts-tree__preset"
            @clearMode="never"
            @labelField="label"
            @onChange={{this.setPreset}}
            @options={{this.presetOptions}}
            @texts={{hash
              ariaLabel=(i18n
                "discourse_ai.concepts.hierarchy.tree.preset_label"
              )
            }}
            @value={{this.preset}}
            @valueField="value"
            @variant="static"
          />
        {{else}}
          <DNativeSelect
            aria-label={{i18n
              "discourse_ai.concepts.hierarchy.tree.preset_label"
            }}
            class="ai-concepts-tree__preset"
            @includeNone={{false}}
            @onChange={{this.setPreset}}
            @value={{this.preset}}
            as |select|
          >
            {{#each this.presetOptions as |option|}}
              <select.Option @value={{option.value}}>
                {{option.label}}
              </select.Option>
            {{/each}}
          </DNativeSelect>
        {{/if}}
        <DButton
          class="btn-default btn-small ai-concepts-tree__expand-all"
          @action={{this.expandAll}}
          @disabled={{this.isFiltering}}
          @label="discourse_ai.concepts.hierarchy.tree.expand_all"
        />
        <DButton
          class="btn-default btn-small ai-concepts-tree__collapse-all"
          @action={{this.collapseAll}}
          @disabled={{this.isFiltering}}
          @label="discourse_ai.concepts.hierarchy.tree.collapse_all"
        />
      </div>

      {{#if this.focusNode}}
        <Lineage
          class="ai-concepts-tree__focus"
          @node={{this.focusNode}}
          @onReset={{fn this.focus null}}
          @onSelect={{this.focus}}
          @resetLabel="discourse_ai.concepts.hierarchy.all_concepts"
        />
      {{/if}}

      {{#if this.rows.length}}
        <table class="d-table ai-concepts-tree__table">
          <thead class="d-table__header">
            <tr>
              <th>{{i18n "discourse_ai.concepts.columns.name"}}</th>
              <th>{{i18n "discourse_ai.concepts.hierarchy.columns.level"}}</th>
              <th>{{i18n "discourse_ai.concepts.columns.status"}}</th>
              <th>{{i18n "discourse_ai.concepts.columns.topics"}}</th>
              <th>
                {{i18n
                  "discourse_ai.concepts.hierarchy.columns.subtree_topics"
                }}
              </th>
              <th>
                {{i18n "discourse_ai.concepts.hierarchy.columns.sub_concepts"}}
              </th>
              <th></th>
            </tr>
          </thead>
          <tbody class="d-table__body">
            {{#each this.visibleRows key="node.id" as |row|}}
              <tr
                class={{dConcatClass
                  "d-table__row ai-concepts-tree__row"
                  (if row.isContext "--context")
                }}
                data-concept-id={{row.node.id}}
                data-level={{row.node.level}}
              >
                <td class="d-table__cell --overview">
                  <div
                    class="ai-concepts-tree__name"
                    style={{indentStyle row.indent}}
                  >
                    {{#if row.node.children.length}}
                      <DButton
                        aria-expanded={{if row.isExpanded "true" "false"}}
                        class="btn-transparent btn-small ai-concepts-tree__toggle"
                        @action={{fn this.toggleExpanded row.node}}
                        @disabled={{this.isFiltering}}
                        @icon={{if
                          row.isExpanded
                          "chevron-down"
                          "chevron-right"
                        }}
                        @title="discourse_ai.concepts.hierarchy.tree.toggle"
                      />
                    {{/if}}
                    <LinkTo
                      class="d-table__overview-link"
                      @model={{row.node.id}}
                      @route="adminPlugins.show.discourse-ai-concepts.edit"
                    >
                      <span class="d-table__overview-name">
                        {{row.node.name}}
                      </span>
                    </LinkTo>
                    {{#if row.node.isInversion}}
                      <span
                        class="ai-concepts-flag --inversion"
                        title={{i18n
                          "discourse_ai.concepts.hierarchy.inversion_description"
                          ratio=row.node.inversionRatio
                          parent=row.node.parentNode.name
                        }}
                      >
                        {{dIcon "triangle-exclamation"}}
                        {{i18n "discourse_ai.concepts.hierarchy.inversion"}}
                      </span>
                    {{/if}}
                    {{#if row.node.isSingleChildLink}}
                      <span
                        class="ai-concepts-flag"
                        title={{i18n
                          "discourse_ai.concepts.hierarchy.single_child_description"
                        }}
                      >
                        {{i18n "discourse_ai.concepts.hierarchy.single_child"}}
                      </span>
                    {{/if}}
                  </div>
                </td>
                <td class="d-table__cell --detail">
                  <div class="d-table__mobile-label">
                    {{i18n "discourse_ai.concepts.hierarchy.columns.level"}}
                  </div>
                  <span
                    class={{dConcatClass
                      "ai-concepts-level"
                      (if row.node.isDeep "--deep")
                    }}
                  >
                    {{#if row.node.isDeep}}
                      {{dIcon "triangle-exclamation"}}
                    {{/if}}
                    {{row.node.level}}
                  </span>
                </td>
                <td class="d-table__cell --detail">
                  <div class="d-table__mobile-label">
                    {{i18n "discourse_ai.concepts.columns.status"}}
                  </div>
                  <span
                    class="ai-concept-status"
                    data-status={{row.node.status}}
                  >
                    {{i18n
                      (concat "discourse_ai.concepts.statuses." row.node.status)
                    }}
                  </span>
                </td>
                <td class="d-table__cell --detail">
                  <div class="d-table__mobile-label">
                    {{i18n "discourse_ai.concepts.columns.topics"}}
                  </div>
                  {{row.node.topics_count}}
                </td>
                <td class="d-table__cell --detail">
                  <div class="d-table__mobile-label">
                    {{i18n
                      "discourse_ai.concepts.hierarchy.columns.subtree_topics"
                    }}
                  </div>
                  {{row.node.totalTopics}}
                </td>
                <td class="d-table__cell --detail">
                  <div class="d-table__mobile-label">
                    {{i18n
                      "discourse_ai.concepts.hierarchy.columns.sub_concepts"
                    }}
                  </div>
                  {{row.node.descendantCount}}
                </td>
                <td class="d-table__cell --controls">
                  <div class="d-table__cell-actions">
                    <DButton
                      class="btn-default btn-small ai-concepts-tree__edit-btn"
                      @label="discourse_ai.concepts.edit"
                      @route="adminPlugins.show.discourse-ai-concepts.edit"
                      @routeModels={{row.node.id}}
                    />
                    <DMenu
                      class="btn-default btn-small ai-concepts-tree__actions-menu"
                      @icon="ellipsis-vertical"
                      @identifier="ai-concept-tree-actions"
                      @title={{i18n "discourse_ai.concepts.open_actions"}}
                    >
                      <:content as |args|>
                        <DDropdownMenu as |dropdown|>
                          {{#if row.node.children.length}}
                            <dropdown.item>
                              <DButton
                                class="btn-transparent ai-concepts-tree__focus-btn"
                                @action={{fn this.focus row.node args.close}}
                                @icon="crosshairs"
                                @label="discourse_ai.concepts.hierarchy.tree.focus"
                              />
                            </dropdown.item>
                          {{/if}}
                          {{#if row.node.parentNode.parentNode}}
                            <dropdown.item>
                              <DButton
                                class="btn-transparent ai-concepts-tree__move-up-btn"
                                @action={{fn
                                  this.runAction
                                  @onMoveUp
                                  row.node
                                  args.close
                                }}
                                @disabled={{@isSaving}}
                                @icon="arrow-up"
                                @label="discourse_ai.concepts.hierarchy.move_up"
                              />
                            </dropdown.item>
                          {{/if}}
                          {{#if row.node.parentNode}}
                            <dropdown.item>
                              <DButton
                                class="btn-transparent ai-concepts-tree__detach-btn"
                                @action={{fn
                                  this.runAction
                                  @onDetach
                                  row.node
                                  args.close
                                }}
                                @disabled={{@isSaving}}
                                @icon="arrow-up-from-bracket"
                                @label="discourse_ai.concepts.hierarchy.detach"
                              />
                            </dropdown.item>
                          {{/if}}
                          <dropdown.item>
                            <DButton
                              class="btn-transparent ai-concepts-tree__merge-btn"
                              @action={{fn
                                this.runAction
                                @onMerge
                                row.node
                                args.close
                              }}
                              @icon="code-merge"
                              @label="discourse_ai.concepts.merge.action"
                            />
                          </dropdown.item>
                        </DDropdownMenu>
                      </:content>
                    </DMenu>
                  </div>
                </td>
              </tr>
            {{/each}}
          </tbody>
        </table>

        {{#if this.hiddenRowCount}}
          <div class="ai-concepts-list__pagination">
            <DButton
              class="btn-default ai-concepts-tree__show-more"
              @action={{this.showMore}}
              @label="discourse_ai.concepts.load_more"
            />
          </div>
        {{/if}}
      {{else}}
        <p class="ai-concepts-tree__empty">
          {{i18n "discourse_ai.concepts.no_results"}}
        </p>
      {{/if}}
    </div>
  </template>
}
