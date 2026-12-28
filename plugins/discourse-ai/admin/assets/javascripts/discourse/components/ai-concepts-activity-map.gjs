import Component from "@glimmer/component";
import { cached, tracked } from "@glimmer/tracking";
import { concat } from "@ember/helper";
import { action } from "@ember/object";
import didUpdate from "@ember/render-modifiers/modifiers/did-update";
import { trustHTML } from "@ember/template";
import { modifier } from "ember-modifier";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { number } from "discourse/lib/formatter";
import getURL from "discourse/lib/get-url";
import DButton from "discourse/ui-kit/d-button";
import DFilterInput from "discourse/ui-kit/d-filter-input";
import DStatTiles from "discourse/ui-kit/d-stat-tiles";
import DUserAvatar from "discourse/ui-kit/d-user-avatar";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import dOnResize from "discourse/ui-kit/modifiers/d-on-resize";
import { i18n } from "discourse-i18n";
import {
  buildActivityLayout,
  netSentiment,
  sentimentSegments,
} from "../lib/concept-activity-layout.js";

const DEFAULT_WIDTH = 800;
const DEFAULT_HEIGHT = 500;
const MIN_CANVAS_SIZE = 100;
const LAYOUT_STEP = 20;
const RANKING_LIMIT = 15;
const INITIAL_PARTICIPANT_ROWS = 3;
const MORE_PARTICIPANT_ROWS = 10;
const AVATAR_CELL = 44; // avatar width + grid gap, keep in sync with the SCSS
const TOOLTIP_WIDTH = 240;
const TOOLTIP_HEIGHT = 150;
const TOOLTIP_OFFSET = 14;
const SENTIMENT_TINT_THRESHOLD = 0.08;

function sentimentStyle(concept) {
  if (!concept.classified) {
    return null;
  }
  const net = netSentiment(concept);
  if (Math.abs(net) < SENTIMENT_TINT_THRESHOLD) {
    return null;
  }
  const color = net >= 0 ? "var(--success)" : "var(--danger)";
  const bgStrength = Math.round(7 + Math.min(1, Math.abs(net) * 1.5) * 10);
  return `background-color: color-mix(in srgb, ${color} ${bgStrength}%, var(--secondary)); border-color: color-mix(in srgb, ${color} 32%, var(--primary-low))`;
}

function sentimentPercentages(concept) {
  const classified = concept.classified || 0;
  if (!classified) {
    return {
      hasClassified: false,
      positivePct: 0,
      neutralPct: 0,
      negativePct: 0,
    };
  }
  const positive = concept.positive || 0;
  const negative = concept.negative || 0;
  const neutral = Math.max(0, classified - positive - negative);
  return {
    hasClassified: true,
    positivePct: Math.round((positive / classified) * 100),
    neutralPct: Math.round((neutral / classified) * 100),
    negativePct: Math.round((negative / classified) * 100),
  };
}

function toPercent(value, total) {
  return `${((value / total) * 100).toFixed(3)}%`;
}

export default class AiConceptsActivityMap extends Component {
  @tracked canvasSize = { width: DEFAULT_WIDTH, height: DEFAULT_HEIGHT };
  @tracked details = null;
  @tracked filterQuery = "";
  @tracked focusId = null;
  @tracked hoveredId = null;
  @tracked loadingParticipants = false;
  @tracked loadingTopTopics = false;
  @tracked participantColumns = 6;
  @tracked participantRows = INITIAL_PARTICIPANT_ROWS;
  @tracked participants = [];
  @tracked participantsCount = 0;
  @tracked selectedId = null;
  @tracked tooltipPosition = null;

  setupCanvasClick = modifier((element) => {
    const handler = (event) => {
      if (event.target.closest(".ai-concepts-activity__node")) {
        return;
      }
      if (this.selectedId !== null) {
        this.select(null);
      }
    };
    element.addEventListener("click", handler);
    return () => element.removeEventListener("click", handler);
  });

  #detailsGeneration = 0;

  get data() {
    return Array.isArray(this.args.data?.concepts) ? this.args.data : null;
  }

  get metric() {
    return this.args.metric || "views";
  }

  get filterParams() {
    return this.args.filterParams || {};
  }

  get metricLabel() {
    return this.metric === "posts"
      ? i18n("discourse_ai.concepts.activity.posts")
      : this.viewsLabel;
  }

  get viewsLabel() {
    return this.data?.group_views
      ? i18n("discourse_ai.concepts.activity.post_reads")
      : i18n("discourse_ai.concepts.activity.views");
  }

  get conceptsById() {
    return new Map((this.data?.concepts || []).map((c) => [c.id, c]));
  }

  get activeConcepts() {
    return (this.data?.concepts || []).filter((c) => c[this.metric] > 0);
  }

  get parentIds() {
    return new Set(this.activeConcepts.map((c) => c.parent_id).filter(Boolean));
  }

  get hasSentiment() {
    return this.activeConcepts.some((c) => c.classified > 0);
  }

  get summary() {
    const active = this.activeConcepts;
    const leaves = active.filter((c) => !this.parentIds.has(c.id));
    const basis = leaves.length ? leaves : active;
    const totalValue = basis.reduce((sum, c) => sum + c[this.metric], 0);
    const classified = basis.reduce((sum, c) => sum + (c.classified || 0), 0);
    const positive = basis.reduce((sum, c) => sum + (c.positive || 0), 0);

    const totalKey =
      this.metric === "posts"
        ? "summary_posts"
        : this.data?.group_views
          ? "summary_post_reads"
          : "summary_views";

    return {
      conceptCount: active.length,
      conceptsLabel: i18n("discourse_ai.concepts.activity.concepts_count", {
        count: active.length,
      }),
      totalLabel: i18n(`discourse_ai.concepts.activity.${totalKey}`, {
        count: totalValue,
        formatted_number: number(totalValue),
      }),
      positiveLabel:
        classified > 0
          ? i18n("discourse_ai.concepts.activity.summary_positive", {
              percent: Math.round((positive / classified) * 100),
            })
          : null,
    };
  }

  get breadcrumbs() {
    const trail = [
      {
        id: null,
        name: i18n("discourse_ai.concepts.activity.all_concepts"),
        current: !this.focusId,
      },
    ];
    if (!this.focusId) {
      return trail;
    }

    const chain = [];
    const seen = new Set();
    let current = this.conceptsById.get(this.focusId);
    while (current && !seen.has(current.id)) {
      seen.add(current.id);
      chain.unshift({
        id: current.id,
        name: current.name,
        current: current.id === this.focusId,
      });
      current = current.parent_id
        ? this.conceptsById.get(current.parent_id)
        : null;
    }
    return [...trail, ...chain];
  }

  get normalizedQuery() {
    return this.filterQuery.trim().toLowerCase();
  }

  get filteredIds() {
    const query = this.normalizedQuery;
    if (!query) {
      return null;
    }

    const matched = new Set();
    for (const concept of this.activeConcepts) {
      if (concept.name.toLowerCase().includes(query)) {
        let cursor = concept;
        while (cursor && !matched.has(cursor.id)) {
          matched.add(cursor.id);
          cursor = cursor.parent_id
            ? this.conceptsById.get(cursor.parent_id)
            : null;
        }
      }
    }
    return matched;
  }

  get layoutWidth() {
    const width = this.canvasSize.width;
    if (width < MIN_CANVAS_SIZE) {
      return DEFAULT_WIDTH;
    }
    return Math.round(width / LAYOUT_STEP) * LAYOUT_STEP;
  }

  get layoutHeight() {
    const height = this.canvasSize.height;
    if (height < MIN_CANVAS_SIZE) {
      return DEFAULT_HEIGHT;
    }
    return Math.round(height / LAYOUT_STEP) * LAYOUT_STEP;
  }

  @cached
  get baseLayout() {
    if (!this.data) {
      return null;
    }
    return buildActivityLayout(
      this.data.concepts,
      this.data.neighbors,
      this.metric,
      {
        width: this.layoutWidth,
        height: this.layoutHeight,
        focusId: this.focusId,
      }
    );
  }

  @cached
  get layout() {
    const layout = this.baseLayout;
    if (!layout) {
      return null;
    }

    const visibleById = new Map(layout.nodes.map((node) => [node.id, node]));
    const selected = this.selectedId;
    const filterSet = this.filteredIds;
    const related = new Set();
    const family = new Set();
    const activeLinks = [];
    const seenPairs = new Set();

    if (selected) {
      let ancestor = this.conceptsById.get(selected);
      while (ancestor && !family.has(ancestor.id)) {
        family.add(ancestor.id);
        ancestor = ancestor.parent_id
          ? this.conceptsById.get(ancestor.parent_id)
          : null;
      }
      this.#collectDescendants(selected, family);

      const selectedNode = this.#resolveVisibleNode(selected, visibleById);
      for (const link of layout.links) {
        if (link.a !== selected && link.b !== selected) {
          continue;
        }
        const otherId = link.a === selected ? link.b : link.a;
        related.add(otherId);
        const otherNode = this.#resolveVisibleNode(otherId, visibleById);
        if (otherNode) {
          related.add(otherNode.id);
        }
        if (selectedNode && otherNode && selectedNode.id !== otherNode.id) {
          const pairKey = [selectedNode.id, otherNode.id]
            .sort((a, b) => a - b)
            .join(":");
          if (!seenPairs.has(pairKey)) {
            seenPairs.add(pairKey);
            activeLinks.push(
              this.#buildLinkPath(selectedNode, otherNode, link)
            );
          }
        }
      }
    }

    const nodes = layout.nodes.map((node) => {
      const rectParts = [
        `left: ${toPercent(node.x, layout.width)}`,
        `top: ${toPercent(node.y, layout.height)}`,
        `width: ${toPercent(node.w, layout.width)}`,
        `height: ${toPercent(node.h, layout.height)}`,
      ];
      if (!node.isGroup) {
        const tint = sentimentStyle(node);
        if (tint) {
          rectParts.push(tint);
        }
      }

      const matchesFilter = !filterSet || filterSet.has(node.id);
      const isSelected = selected === node.id;
      const isRelated = !isSelected && related.has(node.id);
      const isDimmed =
        !matchesFilter ||
        (selected && !isSelected && !isRelated && !family.has(node.id));

      let state = "";
      if (isSelected) {
        state = "selected";
      } else if (isRelated) {
        state = "related";
      } else if (isDimmed) {
        state = "dimmed";
      }

      const sizeClass =
        node.w >= 120 && node.h >= 72
          ? "--lg"
          : node.w >= 64 && node.h >= 44
            ? "--md"
            : "--sm";

      return {
        ...node,
        boxStyle: trustHTML(rectParts.join("; ")),
        formattedValue: number(node.value),
        isSelected,
        isShort: node.h < 56,
        segments: this.#buildSegmentStyles(node),
        showMetric: node.isGroup ? node.w >= 160 : node.w >= 64 && node.h >= 58,
        sizeClass,
        state,
        zoomTitle: i18n("discourse_ai.concepts.activity.zoom_into_group", {
          name: node.name,
        }),
      };
    });

    return {
      nodes,
      links: activeLinks,
      width: layout.width,
      height: layout.height,
      viewBox: `0 0 ${layout.width} ${layout.height}`,
    };
  }

  get hoveredConcept() {
    if (!this.hoveredId || !this.tooltipPosition) {
      return null;
    }
    const concept = this.conceptsById.get(this.hoveredId);
    if (!concept) {
      return null;
    }

    const parent = concept.parent_id
      ? this.conceptsById.get(concept.parent_id)
      : null;
    const isBranch = this.parentIds.has(concept.id);

    const views = concept.views || 0;
    const posts = concept.posts || 0;
    const topics = concept.topic_count || 0;
    const viewsKey = this.data?.group_views
      ? "summary_post_reads"
      : "summary_views";
    const sentiment = sentimentPercentages(concept);

    return {
      name: concept.name,
      parentName: parent?.name,
      viewsLabel: i18n(`discourse_ai.concepts.activity.${viewsKey}`, {
        count: views,
        formatted_number: number(views),
      }),
      postsLabel: i18n("discourse_ai.concepts.activity.summary_posts", {
        count: posts,
        formatted_number: number(posts),
      }),
      topicsLabel: i18n("discourse_ai.concepts.activity.summary_topics", {
        count: topics,
        formatted_number: number(topics),
      }),
      sentiment,
      positiveLabel: i18n("discourse_ai.concepts.activity.summary_positive", {
        percent: sentiment.positivePct,
      }),
      negativeLabel: i18n("discourse_ai.concepts.activity.summary_negative", {
        percent: sentiment.negativePct,
      }),
      segments: this.#buildSegmentStyles(concept),
      hint: this.args.compact
        ? null
        : isBranch
          ? i18n("discourse_ai.concepts.activity.tooltip_branch_hint")
          : i18n("discourse_ai.concepts.activity.tooltip_hint"),
    };
  }

  get tooltipStyle() {
    if (!this.tooltipPosition) {
      return null;
    }
    const { x, y } = this.tooltipPosition;
    return trustHTML(`left: ${x}px; top: ${y}px`);
  }

  get ranking() {
    const query = this.normalizedQuery;
    const filtered = this.activeConcepts
      .filter((c) => !this.parentIds.has(c.id))
      .filter((c) => !query || c.name.toLowerCase().includes(query))
      .sort((a, b) => b[this.metric] - a[this.metric]);
    const list = query ? filtered : filtered.slice(0, RANKING_LIMIT);
    const maxValue = list[0]?.[this.metric] || 1;

    return list.map((c, index) => ({
      ...c,
      rank: index + 1,
      formattedValue: number(c[this.metric]),
      barStyle: trustHTML(
        `width: ${((c[this.metric] / maxValue) * 100).toFixed(1)}%`
      ),
      hasClassified: c.classified > 0,
      segments: this.#buildSegmentStyles(c),
    }));
  }

  get noFilterMatchesLabel() {
    return i18n("discourse_ai.concepts.activity.no_matches", {
      query: this.filterQuery.trim(),
    });
  }

  get selected() {
    const concept = this.conceptsById.get(this.selectedId);
    if (!concept) {
      return null;
    }
    const children = this.activeConcepts
      .filter((c) => c.parent_id === concept.id)
      .sort((a, b) => b[this.metric] - a[this.metric])
      .map((c) => ({
        ...c,
        formattedValue: number(c[this.metric]),
      }));
    const neighbors = (this.data.neighbors || [])
      .filter((n) => n.a === concept.id || n.b === concept.id)
      .map((n) => {
        const other = this.conceptsById.get(n.a === concept.id ? n.b : n.a);
        return other
          ? {
              ...other,
              similarityLabel: i18n("discourse_ai.concepts.activity.percent", {
                value: Math.round((n.similarity || 0) * 100),
              }),
            }
          : null;
      })
      .filter(Boolean);

    const topTopics = (this.details?.top_topics?.[this.metric] || []).map(
      (topic) => ({
        ...topic,
        formattedMetric:
          typeof topic[this.metric] === "number"
            ? number(topic[this.metric])
            : null,
      })
    );

    return {
      ...concept,
      parent: concept.parent_id
        ? this.conceptsById.get(concept.parent_id)
        : null,
      children,
      canZoomIn: children.length > 0 && concept.id !== this.focusId,
      neighbors,
      topTopics,
      sentiment: sentimentPercentages(concept),
      sentimentBar: this.#buildSegmentStyles(concept),
      filterUrl: getURL(
        `/filter?q=${encodeURIComponent(`concept:${concept.slug || concept.name}`)}`
      ),
    };
  }

  get participantGrid() {
    const capacity = this.participantRows * this.participantColumns;
    const overflow = this.participantsCount > capacity;
    const shown = overflow ? capacity - 1 : this.participantsCount;
    return {
      people: this.participants.slice(0, shown).map((user) => ({
        ...user,
        badge: this.#participantBadge(user),
        title: `${user.username}: ${this.#participantSummary(user)}`,
      })),
      more: overflow ? this.participantsCount - shown : 0,
      moreLabel: `+${number(this.participantsCount - shown)}`,
      moreTitle: i18n("discourse_ai.concepts.activity.more_participants", {
        count: this.participantsCount - shown,
      }),
    };
  }

  @action
  dataChanged() {
    this.focusId = null;
    this.hoveredId = null;
    this.tooltipPosition = null;
    if (this.selectedId && !this.conceptsById.has(this.selectedId)) {
      this.selectedId = null;
    }
    this.#loadTopTopics();
  }

  @action
  measureCanvas(entries) {
    const { width, height } = entries[0].contentRect;
    if (width > 0 && height > 0) {
      this.canvasSize = { width, height };
    }
  }

  @action
  select(id, event) {
    event?.stopPropagation();
    this.selectedId = id;
    this.#loadTopTopics();
  }

  @action
  zoomInto(id, event) {
    if (this.args.compact) {
      return;
    }
    event?.stopPropagation();
    this.focusId = id;
    this.hoveredId = null;
    this.tooltipPosition = null;
  }

  @action
  handleTileDblClick(node, event) {
    if (this.args.compact || !node.hasChildren) {
      return;
    }
    this.zoomInto(node.id, event);
  }

  @action
  onNodePointerEnter(id, event) {
    if (event.pointerType === "touch") {
      return;
    }
    this.hoveredId = id;
    this.#updateTooltipPosition(event);
  }

  @action
  onNodePointerMove(event) {
    if (event.pointerType === "touch" || !this.hoveredId) {
      return;
    }
    this.#updateTooltipPosition(event);
  }

  @action
  onNodePointerLeave() {
    this.hoveredId = null;
    this.tooltipPosition = null;
  }

  @action
  onRankHover(id) {
    this.hoveredId = id;
  }

  @action
  onRankLeave() {
    if (!this.tooltipPosition) {
      this.hoveredId = null;
    }
  }

  @action
  onFilterInput(event) {
    this.filterQuery = event.target.value;
  }

  @action
  clearFilter() {
    this.filterQuery = "";
  }

  @action
  measureParticipants(entries) {
    const width = entries[0].contentRect.width;
    this.participantColumns = Math.max(
      1,
      Math.floor((width + 4) / AVATAR_CELL)
    );
    this.#loadMissingParticipants();
  }

  @action
  async showMoreParticipants() {
    this.participantRows =
      this.participantRows === INITIAL_PARTICIPANT_ROWS
        ? MORE_PARTICIPANT_ROWS
        : this.participantRows + MORE_PARTICIPANT_ROWS;
    await this.#loadMissingParticipants();
  }

  #collectDescendants(id, out) {
    for (const concept of this.activeConcepts) {
      if (concept.parent_id === id && !out.has(concept.id)) {
        out.add(concept.id);
        this.#collectDescendants(concept.id, out);
      }
    }
  }

  #resolveVisibleNode(id, visibleById) {
    let cursor = id;
    const seen = new Set();
    while (cursor && !seen.has(cursor)) {
      seen.add(cursor);
      const visible = visibleById.get(cursor);
      if (visible) {
        return visible;
      }
      cursor = this.conceptsById.get(cursor)?.parent_id;
    }
    return null;
  }

  #buildLinkPath(from, to, link) {
    const dx = to.cx - from.cx;
    const dy = to.cy - from.cy;
    const distance = Math.hypot(dx, dy) || 1;
    const bow = Math.min(48, distance * 0.16);
    const mx = (from.cx + to.cx) / 2 - (dy / distance) * bow;
    const my = (from.cy + to.cy) / 2 + (dx / distance) * bow;

    return {
      ...link,
      d: `M${from.cx.toFixed(1)},${from.cy.toFixed(1)} Q${mx.toFixed(1)},${my.toFixed(1)} ${to.cx.toFixed(1)},${to.cy.toFixed(1)}`,
      ax: from.cx.toFixed(1),
      ay: from.cy.toFixed(1),
      bx: to.cx.toFixed(1),
      by: to.cy.toFixed(1),
    };
  }

  #buildSegmentStyles(concept) {
    return sentimentSegments(concept).map((s) => ({
      key: s.key,
      style: trustHTML(`width: ${(s.share * 100).toFixed(1)}%`),
    }));
  }

  #updateTooltipPosition(event) {
    const canvas = event.currentTarget.closest(".ai-concepts-activity__canvas");
    if (!canvas) {
      return;
    }
    const rect = canvas.getBoundingClientRect();
    let x = event.clientX - rect.left + TOOLTIP_OFFSET;
    let y = event.clientY - rect.top + TOOLTIP_OFFSET;

    if (x + TOOLTIP_WIDTH > rect.width - 8) {
      x = Math.max(
        8,
        event.clientX - rect.left - TOOLTIP_WIDTH - TOOLTIP_OFFSET
      );
    }
    if (y + TOOLTIP_HEIGHT > rect.height - 8) {
      y = Math.max(
        8,
        event.clientY - rect.top - TOOLTIP_HEIGHT - TOOLTIP_OFFSET
      );
    }

    this.tooltipPosition = { x, y };
  }

  #participantBadge(user) {
    const [icon, count] =
      user.posts > 0
        ? ["reply", user.posts]
        : user.reactions > 0
          ? ["heart", user.reactions]
          : ["eye", user.reads];
    return { icon, count: number(count) };
  }

  #participantSummary(user) {
    return ["posts", "reactions", "reads"]
      .filter((key) => user[key] > 0)
      .map((key) =>
        i18n(`discourse_ai.concepts.activity.participant_${key}`, {
          count: user[key],
        })
      )
      .join(" · ");
  }

  async #loadMissingParticipants() {
    if (this.loadingParticipants || !this.selectedId) {
      return;
    }
    const needed = Math.min(
      this.participantsCount,
      this.participantRows * this.participantColumns
    );
    if (this.participants.length >= needed) {
      return;
    }

    const generation = this.#detailsGeneration;
    this.loadingParticipants = true;
    try {
      const result = await ajax(
        "/admin/plugins/discourse-ai/ai-concepts/activity.json",
        {
          data: {
            ...this.filterParams,
            concept_id: this.selectedId,
            participants_offset: this.participants.length,
            participants_limit: needed - this.participants.length,
          },
        }
      );
      if (generation === this.#detailsGeneration) {
        this.participants = [...this.participants, ...result.participants];
      }
    } catch (e) {
      popupAjaxError(e);
    } finally {
      if (generation === this.#detailsGeneration) {
        this.loadingParticipants = false;
      }
    }
  }

  async #loadTopTopics() {
    const generation = ++this.#detailsGeneration;
    this.loadingParticipants = false;
    this.details = null;
    this.participants = [];
    this.participantsCount = 0;
    this.participantRows = INITIAL_PARTICIPANT_ROWS;
    const id = this.selectedId;
    if (!id || this.args.compact) {
      this.loadingTopTopics = false;
      return;
    }
    this.loadingTopTopics = true;
    try {
      const result = await ajax(
        "/admin/plugins/discourse-ai/ai-concepts/activity.json",
        { data: { ...this.filterParams, concept_id: id } }
      );
      if (generation === this.#detailsGeneration) {
        this.details = result;
        this.participants = result.participants;
        this.participantsCount = result.participants_count;
      }
    } catch (e) {
      popupAjaxError(e);
    } finally {
      if (generation === this.#detailsGeneration) {
        this.loadingTopTopics = false;
      }
    }
  }

  <template>
    <div
      class={{dConcatClass "ai-concepts-activity" (if @compact "--compact")}}
      ...attributes
      {{didUpdate this.dataChanged @data}}
    >
      {{#unless @compact}}
        <div class="ai-concepts-activity__toolbar">
          <div class="ai-concepts-activity__toolbar-lead">
            {{#if this.focusId}}
              <nav
                aria-label={{i18n
                  "discourse_ai.concepts.activity.all_concepts"
                }}
                class="ai-concepts-activity__breadcrumbs"
              >
                {{#each this.breadcrumbs as |crumb index|}}
                  {{#if index}}
                    <span
                      aria-hidden="true"
                      class="ai-concepts-activity__breadcrumb-sep"
                    >{{dIcon "chevron-right"}}</span>
                  {{/if}}
                  {{#if crumb.current}}
                    <span
                      aria-current="location"
                      class="ai-concepts-activity__breadcrumb-current"
                    >{{crumb.name}}</span>
                  {{else}}
                    <button
                      class="ai-concepts-activity__breadcrumb-link"
                      type="button"
                      {{on "click" (fn this.zoomInto crumb.id)}}
                    >{{crumb.name}}</button>
                  {{/if}}
                {{/each}}
              </nav>
            {{else if this.summary.conceptCount}}
              <div class="ai-concepts-activity__summary">
                <span>{{this.summary.conceptsLabel}}</span>
                <span aria-hidden="true">·</span>
                <span>{{this.summary.totalLabel}}</span>
                {{#if this.summary.positiveLabel}}
                  <span aria-hidden="true">·</span>
                  <span class="ai-concepts-activity__summary-positive">
                    {{this.summary.positiveLabel}}
                  </span>
                {{/if}}
              </div>
            {{/if}}
          </div>

          <div class="ai-concepts-activity__toolbar-end">
            {{#if this.hasSentiment}}
              <div class="ai-concepts-activity__legend">
                <span class="--positive">{{i18n
                    "discourse_ai.concepts.activity.positive"
                  }}</span>
                <span class="--neutral">{{i18n
                    "discourse_ai.concepts.activity.neutral"
                  }}</span>
                <span class="--negative">{{i18n
                    "discourse_ai.concepts.activity.negative"
                  }}</span>
                <span class="--unclassified">{{i18n
                    "discourse_ai.concepts.activity.unclassified"
                  }}</span>
              </div>
            {{/if}}
            {{yield to="toolbarActions"}}
          </div>
        </div>
      {{/unless}}

      <div class="ai-concepts-activity__body">
        <div
          class="ai-concepts-activity__canvas"
          {{dOnResize this.measureCanvas}}
          {{this.setupCanvasClick}}
        >
          {{#if this.layout.nodes.length}}
            <div class="ai-concepts-activity__stage">
              {{#each this.layout.nodes key="id" as |node|}}
                {{#if node.isGroup}}
                  <div
                    class={{dConcatClass
                      "ai-concepts-activity__group"
                      "ai-concepts-activity__node"
                      (if node.state (concat "--" node.state))
                      (if (eq this.hoveredId node.id) "is-hovered")
                    }}
                    data-concept-id={{node.id}}
                    style={{node.boxStyle}}
                  >
                    <div class="ai-concepts-activity__group-header">
                      <button
                        aria-pressed={{if node.isSelected "true" "false"}}
                        class="ai-concepts-activity__group-title"
                        type="button"
                        {{on "click" (fn this.select node.id)}}
                        {{on "dblclick" (fn this.handleTileDblClick node)}}
                        {{on
                          "pointerenter"
                          (fn this.onNodePointerEnter node.id)
                        }}
                        {{on "pointermove" this.onNodePointerMove}}
                        {{on "pointerleave" this.onNodePointerLeave}}
                      >
                        <span
                          class="ai-concepts-activity__group-name"
                        >{{node.name}}</span>
                        {{#if node.showMetric}}
                          <span
                            class="ai-concepts-activity__group-value"
                          >{{node.formattedValue}}</span>
                        {{/if}}
                      </button>
                      {{#unless @compact}}
                        <DButton
                          class="btn-flat btn-small ai-concepts-activity__zoom-btn"
                          @action={{fn this.zoomInto node.id}}
                          @icon="magnifying-glass-plus"
                          @translatedTitle={{node.zoomTitle}}
                        />
                      {{/unless}}
                    </div>
                  </div>
                {{else}}
                  <button
                    aria-label={{node.name}}
                    aria-pressed={{if node.isSelected "true" "false"}}
                    class={{dConcatClass
                      "ai-concepts-activity__tile"
                      "ai-concepts-activity__node"
                      node.sizeClass
                      (if node.isShort "--short")
                      (if node.hasChildren "--branch")
                      (if node.state (concat "--" node.state))
                      (if (eq this.hoveredId node.id) "is-hovered")
                    }}
                    data-concept-id={{node.id}}
                    style={{node.boxStyle}}
                    type="button"
                    {{on "click" (fn this.select node.id)}}
                    {{on "dblclick" (fn this.handleTileDblClick node)}}
                    {{on "pointerenter" (fn this.onNodePointerEnter node.id)}}
                    {{on "pointermove" this.onNodePointerMove}}
                    {{on "pointerleave" this.onNodePointerLeave}}
                  >
                    <span class="ai-concepts-activity__tile-content">
                      <span class="ai-concepts-activity__tile-header">
                        <span
                          class="ai-concepts-activity__tile-name"
                        >{{node.name}}</span>
                        {{#if node.hasChildren}}
                          <span
                            class="ai-concepts-activity__tile-count"
                          >+{{node.childCount}}</span>
                        {{/if}}
                      </span>
                      {{#if node.showMetric}}
                        <span
                          class="ai-concepts-activity__tile-value"
                        >{{node.formattedValue}}</span>
                      {{/if}}
                    </span>
                    {{#if this.hasSentiment}}
                      <span
                        aria-hidden="true"
                        class="ai-concepts-activity__tile-sentiment"
                      >
                        {{#each node.segments as |segment|}}
                          <span
                            class="--{{segment.key}}"
                            style={{segment.style}}
                          ></span>
                        {{/each}}
                      </span>
                    {{/if}}
                  </button>
                {{/if}}
              {{/each}}

              {{#if this.layout.links.length}}
                <svg
                  aria-hidden="true"
                  class="ai-concepts-activity__overlay"
                  preserveAspectRatio="none"
                  viewBox={{this.layout.viewBox}}
                >
                  {{#each this.layout.links as |link|}}
                    <path
                      class="ai-concepts-activity__link --active"
                      d={{link.d}}
                      vector-effect="non-scaling-stroke"
                    />
                    <circle
                      class="ai-concepts-activity__link-dot"
                      cx={{link.ax}}
                      cy={{link.ay}}
                      r="4"
                    />
                    <circle
                      class="ai-concepts-activity__link-dot"
                      cx={{link.bx}}
                      cy={{link.by}}
                      r="4"
                    />
                  {{/each}}
                </svg>
              {{/if}}
            </div>

            {{#if this.hoveredConcept}}
              <div
                class="ai-concepts-activity__tooltip"
                role="tooltip"
                style={{this.tooltipStyle}}
              >
                {{#if this.hoveredConcept.parentName}}
                  <div
                    class="ai-concepts-activity__tooltip-parent"
                  >{{this.hoveredConcept.parentName}}</div>
                {{/if}}
                <div
                  class="ai-concepts-activity__tooltip-title"
                >{{this.hoveredConcept.name}}</div>
                <div class="ai-concepts-activity__tooltip-metrics">
                  <span>{{this.hoveredConcept.viewsLabel}}</span>
                  <span aria-hidden="true">·</span>
                  <span>{{this.hoveredConcept.postsLabel}}</span>
                  <span aria-hidden="true">·</span>
                  <span>{{this.hoveredConcept.topicsLabel}}</span>
                </div>
                {{#if this.hoveredConcept.sentiment.hasClassified}}
                  <div class="ai-concepts-activity__sentiment-bar --compact">
                    {{#each this.hoveredConcept.segments as |segment|}}
                      <span
                        class="--{{segment.key}}"
                        style={{segment.style}}
                      ></span>
                    {{/each}}
                  </div>
                  <div class="ai-concepts-activity__tooltip-sentiment">
                    <span
                      class="--positive"
                    >{{this.hoveredConcept.positiveLabel}}</span>
                    <span
                      class="--negative"
                    >{{this.hoveredConcept.negativeLabel}}</span>
                  </div>
                {{/if}}
                {{#if this.hoveredConcept.hint}}
                  <div
                    class="ai-concepts-activity__tooltip-hint"
                  >{{this.hoveredConcept.hint}}</div>
                {{/if}}
              </div>
            {{/if}}
          {{else}}
            <p class="ai-concepts-activity__empty">{{i18n
                "discourse_ai.concepts.activity.empty"
              }}</p>
          {{/if}}
        </div>

        {{#unless @compact}}
          <aside class="ai-concepts-activity__sidebar">
            {{#if this.selected}}
              <div class="ai-concepts-activity__details">
                <div class="ai-concepts-activity__details-nav">
                  <DButton
                    class="btn-flat btn-small ai-concepts-activity__back-btn"
                    @action={{fn this.select null}}
                    @icon="arrow-left"
                    @label="discourse_ai.concepts.activity.back_to_ranking"
                  />
                  {{#if this.selected.canZoomIn}}
                    <DButton
                      class="btn-default btn-small"
                      @action={{fn this.zoomInto this.selected.id}}
                      @icon="magnifying-glass-plus"
                      @label="discourse_ai.concepts.activity.zoom_in_group"
                    />
                  {{/if}}
                </div>

                <div class="ai-concepts-activity__details-head">
                  {{#if this.selected.parent}}
                    <DButton
                      class="btn-link ai-concepts-activity__parent"
                      @action={{fn this.select this.selected.parent.id}}
                      @icon="arrow-up"
                      @translatedLabel={{this.selected.parent.name}}
                    />
                  {{/if}}
                  <h3
                    class="ai-concepts-activity__details-title"
                  >{{this.selected.name}}</h3>
                </div>

                <DStatTiles as |tiles|>
                  <tiles.Tile
                    @label={{this.viewsLabel}}
                    @value={{this.selected.views}}
                  />
                  <tiles.Tile
                    @label={{i18n "discourse_ai.concepts.activity.posts"}}
                    @value={{this.selected.posts}}
                  />
                  <tiles.Tile
                    @label={{i18n "discourse_ai.concepts.activity.topics"}}
                    @value={{this.selected.topic_count}}
                  />
                </DStatTiles>

                {{#if this.selected.sentiment.hasClassified}}
                  <div class="ai-concepts-activity__section">
                    <h4>{{i18n "discourse_ai.concepts.activity.sentiment"}}</h4>
                    <div class="ai-concepts-activity__sentiment-bar">
                      {{#each this.selected.sentimentBar as |part|}}
                        <span
                          class="--{{part.key}}"
                          style={{part.style}}
                        ></span>
                      {{/each}}
                    </div>
                    <div class="ai-concepts-activity__sentiment-summary">
                      <span class="--positive">{{i18n
                          "discourse_ai.concepts.activity.summary_positive"
                          percent=this.selected.sentiment.positivePct
                        }}</span>
                      <span class="--neutral">{{i18n
                          "discourse_ai.concepts.activity.summary_neutral"
                          percent=this.selected.sentiment.neutralPct
                        }}</span>
                      <span class="--negative">{{i18n
                          "discourse_ai.concepts.activity.summary_negative"
                          percent=this.selected.sentiment.negativePct
                        }}</span>
                    </div>
                  </div>
                {{/if}}

                {{#if this.selected.children.length}}
                  <div class="ai-concepts-activity__section">
                    <h4>{{i18n "discourse_ai.concepts.activity.children"}}</h4>
                    <div class="ai-concepts-activity__pills">
                      {{#each this.selected.children as |child|}}
                        <button
                          class="ai-concepts-activity__pill"
                          type="button"
                          {{on "click" (fn this.select child.id)}}
                        >
                          <span
                            class="ai-concepts-activity__pill-name"
                          >{{child.name}}</span>
                          <span
                            class="ai-concepts-activity__pill-meta"
                          >{{child.formattedValue}}</span>
                        </button>
                      {{/each}}
                    </div>
                  </div>
                {{/if}}

                {{#if this.selected.neighbors.length}}
                  <div class="ai-concepts-activity__section">
                    <h4>{{i18n "discourse_ai.concepts.activity.neighbors"}}</h4>
                    <div class="ai-concepts-activity__pills">
                      {{#each this.selected.neighbors as |neighbor|}}
                        <button
                          class="ai-concepts-activity__pill"
                          type="button"
                          {{on "click" (fn this.select neighbor.id)}}
                        >
                          <span
                            class="ai-concepts-activity__pill-name"
                          >{{neighbor.name}}</span>
                          <span
                            class="ai-concepts-activity__pill-meta"
                          >{{neighbor.similarityLabel}}</span>
                        </button>
                      {{/each}}
                    </div>
                  </div>
                {{/if}}

                {{#if this.loadingTopTopics}}
                  <div class="ai-concepts-activity__section">
                    <div class="spinner small"></div>
                  </div>
                {{else if this.selected.topTopics.length}}
                  <div class="ai-concepts-activity__section">
                    <h4>{{i18n
                        "discourse_ai.concepts.activity.top_topics"
                      }}</h4>
                    <ul class="ai-concepts-activity__topics">
                      {{#each this.selected.topTopics as |topic|}}
                        <li class="ai-concepts-activity__topic-item">
                          <a href={{topic.url}}>{{topic.title}}</a>
                          {{#if topic.formattedMetric}}
                            <span
                              class="ai-concepts-activity__topic-metric"
                            >{{topic.formattedMetric}}</span>
                          {{/if}}
                        </li>
                      {{/each}}
                    </ul>
                  </div>
                {{/if}}

                {{#if this.participantsCount}}
                  <div class="ai-concepts-activity__section">
                    <h4>{{i18n
                        "discourse_ai.concepts.activity.top_participants"
                      }}</h4>
                    <ul
                      class="ai-concepts-activity__participants"
                      {{dOnResize this.measureParticipants}}
                    >
                      {{#each this.participantGrid.people as |participant|}}
                        <li
                          class="ai-concepts-activity__participant"
                          title={{participant.title}}
                        >
                          <DUserAvatar @size="large" @user={{participant}} />
                          <span
                            class="ai-concepts-activity__participant-badge"
                          >{{dIcon
                              participant.badge.icon
                            }}{{participant.badge.count}}</span>
                        </li>
                      {{/each}}
                      {{#if this.participantGrid.more}}
                        <li class="ai-concepts-activity__participant --more">
                          <DButton
                            class="btn-transparent ai-concepts-activity__more"
                            @action={{this.showMoreParticipants}}
                            @disabled={{this.loadingParticipants}}
                            @translatedLabel={{this.participantGrid.moreLabel}}
                            @translatedTitle={{this.participantGrid.moreTitle}}
                          />
                        </li>
                      {{/if}}
                    </ul>
                  </div>
                {{/if}}

                <DButton
                  class="btn-default ai-concepts-activity__filter-link"
                  @href={{this.selected.filterUrl}}
                  @icon="filter"
                  @label="discourse_ai.concepts.activity.open_filter"
                />
              </div>
            {{else}}
              <div class="ai-concepts-activity__ranking">
                <div class="ai-concepts-activity__ranking-head">
                  <h3 class="ai-concepts-activity__ranking-title">{{i18n
                      "discourse_ai.concepts.activity.ranking"
                    }}</h3>
                  <DFilterInput
                    placeholder={{i18n
                      "discourse_ai.concepts.activity.filter_placeholder"
                    }}
                    @containerClass="ai-concepts-activity__filter"
                    @filterAction={{this.onFilterInput}}
                    @icons={{hash left="magnifying-glass"}}
                    @onClearInput={{this.clearFilter}}
                    @value={{this.filterQuery}}
                  />
                </div>

                {{#if this.ranking.length}}
                  <ol class="ai-concepts-activity__rank-list">
                    {{#each this.ranking key="id" as |concept|}}
                      <li data-concept-id={{concept.id}}>
                        <button
                          class={{dConcatClass
                            "ai-concepts-activity__rank-item"
                            (if (eq this.hoveredId concept.id) "is-hovered")
                          }}
                          type="button"
                          {{on "click" (fn this.select concept.id)}}
                          {{on "pointerenter" (fn this.onRankHover concept.id)}}
                          {{on "pointerleave" this.onRankLeave}}
                        >
                          <span
                            class="ai-concepts-activity__rank-index"
                          >{{concept.rank}}</span>
                          <span
                            class="ai-concepts-activity__rank-name"
                          >{{concept.name}}</span>
                          {{#if concept.hasClassified}}
                            <span
                              aria-hidden="true"
                              class="ai-concepts-activity__rank-sentiment"
                            >
                              {{#each concept.segments as |segment|}}
                                <span
                                  class="--{{segment.key}}"
                                  style={{segment.style}}
                                ></span>
                              {{/each}}
                            </span>
                          {{/if}}
                          <span
                            class="ai-concepts-activity__rank-value"
                          >{{concept.formattedValue}}</span>
                          <span
                            aria-hidden="true"
                            class="ai-concepts-activity__rank-bar"
                            style={{concept.barStyle}}
                          ></span>
                        </button>
                      </li>
                    {{/each}}
                  </ol>
                {{else if this.normalizedQuery}}
                  <p
                    class="ai-concepts-activity__empty-filter"
                  >{{this.noFilterMatchesLabel}}</p>
                {{/if}}
              </div>
            {{/if}}
          </aside>
        {{/unless}}
      </div>
    </div>
  </template>
}
