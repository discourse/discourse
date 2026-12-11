import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { concat } from "@ember/helper";
import { action } from "@ember/object";
import didInsert from "@ember/render-modifiers/modifiers/did-insert";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import AdminConfigAreaCard from "discourse/admin/components/admin-config-area-card";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { number } from "discourse/lib/formatter";
import DiscourseURL, { applyQueryParams } from "discourse/lib/url";
import Category from "discourse/models/category";
import CategorySelector from "discourse/select-kit/components/category-selector";
import ComboBox from "discourse/select-kit/components/combo-box";
import DButton from "discourse/ui-kit/d-button";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DDateTimeInputRange from "discourse/ui-kit/d-date-time-input-range";
import DStatTiles from "discourse/ui-kit/d-stat-tiles";
import DUserAvatar from "discourse/ui-kit/d-user-avatar";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import dOnResize from "discourse/ui-kit/modifiers/d-on-resize";
import { i18n } from "discourse-i18n";
import {
  buildActivityLayout,
  netSentiment,
  ringSegment,
  sentimentSegments,
} from "../lib/concept-activity-layout.js";

const PERIODS = [7, 28, 90];
const ZOOM_STEP = 1.25;
const MIN_ZOOM = 0.5;
const MAX_ZOOM = 8;
const RANKING_LIMIT = 15;
const INITIAL_PARTICIPANT_ROWS = 3;
const MORE_PARTICIPANT_ROWS = 10;
const AVATAR_CELL = 44; // avatar width + grid gap, keep in sync with the SCSS

function sentimentFill(concept) {
  const net = netSentiment(concept);
  const color = net >= 0 ? "var(--success)" : "var(--danger)";
  const strength = Math.round(Math.min(1, Math.abs(net) * 2) * 45);
  return `color-mix(in srgb, ${color} ${strength}%, var(--secondary))`;
}

export default class AiConceptsActivityMap extends Component {
  @service router;
  @service site;

  @tracked period = 28;
  @tracked fromDate = moment().subtract(28, "days").startOf("day").toDate();
  @tracked toDate = moment().endOf("day").toDate();
  @tracked categories = [];
  @tracked groupId = null;
  @tracked metric = "views";
  @tracked selectedId = null;
  @tracked data = null;
  @tracked loading = true;
  @tracked details = null;
  @tracked participants = [];
  @tracked participantsCount = 0;
  @tracked participantRows = INITIAL_PARTICIPANT_ROWS;
  @tracked participantColumns = 6;
  @tracked loadingParticipants = false;
  @tracked loadingTopTopics = false;
  @tracked zoom = 1;
  @tracked pan = { x: 0, y: 0 };

  dragStart = null;

  constructor() {
    super(...arguments);
    this.#readQueryParams();
  }

  willDestroy() {
    super.willDestroy(...arguments);
    this.teardownCanvas?.();
  }

  get groupOptions() {
    return this.site.groups
      .filter((group) => !group.automatic)
      .map((group) => ({ id: group.id, name: group.name }));
  }

  get periodOptions() {
    return PERIODS.map((days) => ({
      days,
      label: i18n("discourse_ai.concepts.activity.last_days", { count: days }),
    }));
  }

  get isCustomPeriod() {
    return this.period === "custom";
  }

  get conceptsById() {
    return new Map((this.data?.concepts || []).map((c) => [c.id, c]));
  }

  get layout() {
    if (!this.data) {
      return null;
    }
    const layout = buildActivityLayout(
      this.data.concepts,
      this.data.neighbors,
      this.metric
    );
    const positions = new Map(layout.nodes.map((n) => [n.id, n]));
    const selected = this.selectedId;
    const related = new Set();
    const family = new Set();
    if (selected) {
      const concept = this.conceptsById.get(selected);
      family.add(selected);
      family.add(concept?.parent_id);
      layout.nodes
        .filter((n) => n.parent_id === selected)
        .forEach((n) => family.add(n.id));
      layout.links.forEach((l) => {
        if (l.a === selected) {
          related.add(l.b);
        }
        if (l.b === selected) {
          related.add(l.a);
        }
      });
    }

    return {
      ...layout,
      nodes: layout.nodes.map((node) => {
        const ring =
          node.depth === 0
            ? Math.max(3, node.r * 0.05)
            : Math.max(4, node.r * 0.2);
        return {
          ...node,
          transform: `translate(${node.x.toFixed(1)},${node.y.toFixed(1)})`,
          fill: trustHTML(
            `fill: ${node.depth === 0 ? "var(--secondary)" : sentimentFill(node)}`
          ),
          segments: sentimentSegments(node).map((s) => ({
            ...s,
            d: ringSegment(node.r - ring, node.r, s.start, s.end),
          })),
          state: selected
            ? node.id === selected
              ? "selected"
              : related.has(node.id)
                ? "related"
                : family.has(node.id)
                  ? ""
                  : "dimmed"
            : "",
          label: this.labelFor(node, ring),
        };
      }),
      links: layout.links.map((link) => {
        const a = positions.get(link.a);
        const b = positions.get(link.b);
        const mx = (a.x + b.x) / 2;
        const my = (a.y + b.y) / 2 - Math.hypot(b.x - a.x, b.y - a.y) * 0.15;
        return {
          ...link,
          d: `M${a.x},${a.y} Q${mx},${my} ${b.x},${b.y}`,
          active: selected && (link.a === selected || link.b === selected),
        };
      }),
    };
  }

  get viewBox() {
    const bounds = this.layout?.bounds;
    if (!bounds || !bounds.width) {
      return "0 0 100 100";
    }
    const width = bounds.width / this.zoom;
    const height = bounds.height / this.zoom;
    const x = bounds.x + (bounds.width - width) / 2 - this.pan.x;
    const y = bounds.y + (bounds.height - height) / 2 - this.pan.y;
    return `${x} ${y} ${width} ${height}`;
  }

  get ranking() {
    return (this.data?.concepts || [])
      .filter((c) => c[this.metric] > 0 && !this.hasChildren(c.id))
      .sort((a, b) => b[this.metric] - a[this.metric])
      .slice(0, RANKING_LIMIT)
      .map((c) => ({
        ...c,
        value: c[this.metric],
        dot: trustHTML(`background: ${sentimentFill(c)}`),
      }));
  }

  get selected() {
    const concept = this.conceptsById.get(this.selectedId);
    if (!concept) {
      return null;
    }
    const segments = sentimentSegments(concept);
    const neighborIds = this.data.neighbors
      .filter((n) => n.a === concept.id || n.b === concept.id)
      .map((n) => ({
        id: n.a === concept.id ? n.b : n.a,
        similarity: n.similarity,
      }));

    return {
      ...concept,
      parent: this.conceptsById.get(concept.parent_id),
      children: this.data.concepts.filter(
        (c) => c.parent_id === concept.id && c[this.metric] > 0
      ),
      neighbors: neighborIds
        .map((n) => ({
          ...this.conceptsById.get(n.id),
          similarity: n.similarity,
        }))
        .filter((c) => c.id),
      topTopics: this.details?.top_topics?.[this.metric] || [],
      sentimentBar: segments.map((s) => ({
        key: s.key,
        style: trustHTML(`width: ${(s.share * 100).toFixed(1)}%`),
      })),
      filterUrl: `/filter?q=${encodeURIComponent(`concept:${concept.slug || concept.name}`)}`,
    };
  }

  get filterParams() {
    return {
      start_date: moment(this.fromDate).format("YYYY-MM-DD"),
      end_date: moment(this.toDate).format("YYYY-MM-DD"),
      category_ids: this.categories.map((c) => c.id),
      group_id: this.groupId,
    };
  }

  get viewsLabel() {
    return this.data?.group_views
      ? i18n("discourse_ai.concepts.activity.post_reads")
      : i18n("discourse_ai.concepts.activity.views");
  }

  get participantGrid() {
    const capacity = this.participantRows * this.participantColumns;
    const overflow = this.participantsCount > capacity;
    const shown = overflow ? capacity - 1 : this.participantsCount;
    return {
      people: this.participants.slice(0, shown).map((user) => ({
        ...user,
        badge: this.participantBadge(user),
        title: `${user.username}: ${this.participantSummary(user)}`,
      })),
      more: overflow ? this.participantsCount - shown : 0,
      moreLabel: `+${number(this.participantsCount - shown)}`,
      moreTitle: i18n("discourse_ai.concepts.activity.more_participants", {
        count: this.participantsCount - shown,
      }),
    };
  }

  // One count per avatar, in order of precedence: posts, reactions, reads.
  participantBadge(user) {
    const [icon, count] =
      user.posts > 0
        ? ["reply", user.posts]
        : user.reactions > 0
          ? ["heart", user.reactions]
          : ["eye", user.reads];
    return { icon, count: number(count) };
  }

  participantSummary(user) {
    return ["posts", "reactions", "reads"]
      .filter((key) => user[key] > 0)
      .map((key) =>
        i18n(`discourse_ai.concepts.activity.participant_${key}`, {
          count: user[key],
        })
      )
      .join(" · ");
  }

  labelFor(node, ring) {
    const isParent = this.data.concepts.some(
      (c) => c.parent_id === node.id && c[this.metric] > 0
    );
    if (isParent) {
      return { text: node.name, y: -node.r - 6, className: "--parent" };
    }
    if (node.id === this.selectedId) {
      return {
        text: node.name,
        y: 4,
        size: trustHTML("font-size: 13px"),
        className: "--leaf --selected",
      };
    }
    // Labels may spill a little past the inner ring; the halo keeps them legible.
    const inner = 2 * (node.r - ring) * 1.2;
    const size = Math.max(7, Math.min(12, inner / (node.name.length * 0.52)));
    const fit = Math.floor(inner / (size * 0.52));
    if (fit < 4) {
      return null;
    }
    const text =
      node.name.length > fit ? `${node.name.slice(0, fit - 1)}…` : node.name;
    return {
      text,
      y: size / 3,
      size: trustHTML(`font-size: ${size}px`),
      className: "--leaf",
    };
  }

  hasChildren(id) {
    return this.data.concepts.some((c) => c.parent_id === id);
  }

  @action
  async load() {
    this.loading = true;
    try {
      this.data = await ajax(
        "/admin/plugins/discourse-ai/ai-concepts/activity.json",
        { data: this.filterParams }
      );
      this.#writeQueryParams();
      if (this.selectedId && !this.conceptsById.has(this.selectedId)) {
        this.selectedId = null;
      }
      this.loadTopTopics();
      this.resetView();
    } catch (e) {
      popupAjaxError(e);
    } finally {
      this.loading = false;
    }
  }

  @action
  selectPeriod(days) {
    this.period = days;
    this.toDate = moment().endOf("day").toDate();
    this.fromDate = moment().subtract(days, "days").startOf("day").toDate();
    this.load();
  }

  @action
  customPeriod() {
    this.period = "custom";
  }

  @action
  changeDateRange({ from, to }) {
    this.fromDate = moment(from).toDate();
    this.toDate = moment(to).toDate();
  }

  @action
  changeCategories(categories) {
    this.categories = categories;
    this.load();
  }

  @action
  changeGroup(groupId) {
    this.groupId = groupId;
    this.load();
  }

  @action
  setMetric(metric) {
    this.metric = metric;
    this.#writeQueryParams();
    this.resetView();
  }

  @action
  select(id, event) {
    event?.stopPropagation();
    this.selectedId = id;
    this.#writeQueryParams();
    this.loadTopTopics();
  }

  @action
  measureParticipants(entries) {
    const width = entries[0].contentRect.width;
    this.participantColumns = Math.max(
      1,
      Math.floor((width + 4) / AVATAR_CELL)
    );
    this.loadMissingParticipants();
  }

  @action
  async showMoreParticipants() {
    this.participantRows =
      this.participantRows === INITIAL_PARTICIPANT_ROWS
        ? MORE_PARTICIPANT_ROWS
        : this.participantRows + MORE_PARTICIPANT_ROWS;
    await this.loadMissingParticipants();
  }

  // Fetches the next page when the grid has room for more people than loaded.
  async loadMissingParticipants() {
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

    const id = this.selectedId;
    this.loadingParticipants = true;
    try {
      const result = await ajax(
        "/admin/plugins/discourse-ai/ai-concepts/activity.json",
        {
          data: {
            ...this.filterParams,
            concept_id: id,
            participants_offset: this.participants.length,
            participants_limit: needed - this.participants.length,
          },
        }
      );
      if (this.selectedId === id) {
        this.participants = [...this.participants, ...result.participants];
      }
    } catch (e) {
      popupAjaxError(e);
    } finally {
      this.loadingParticipants = false;
    }
  }

  @action
  selectWithKeyboard(id, event) {
    if (event.key === "Enter" || event.key === " ") {
      event.preventDefault();
      this.select(id, event);
    }
  }

  async loadTopTopics() {
    this.details = null;
    this.participants = [];
    this.participantsCount = 0;
    this.participantRows = INITIAL_PARTICIPANT_ROWS;
    const id = this.selectedId;
    if (!id) {
      return;
    }
    this.loadingTopTopics = true;
    try {
      const result = await ajax(
        "/admin/plugins/discourse-ai/ai-concepts/activity.json",
        { data: { ...this.filterParams, concept_id: id } }
      );
      if (this.selectedId === id) {
        this.details = result;
        this.participants = result.participants;
        this.participantsCount = result.participants_count;
      }
    } catch (e) {
      popupAjaxError(e);
    } finally {
      this.loadingTopTopics = false;
    }
  }

  @action
  zoomIn() {
    this.zoom = Math.min(MAX_ZOOM, this.zoom * ZOOM_STEP);
  }

  @action
  zoomOut() {
    this.zoom = Math.max(MIN_ZOOM, this.zoom / ZOOM_STEP);
  }

  @action
  resetView() {
    this.zoom = 1;
    this.pan = { x: 0, y: 0 };
  }

  @action
  setupCanvas(element) {
    this.teardownCanvas?.();
    const listeners = {
      pointerdown: this.startDrag,
      pointermove: this.drag,
      pointerup: this.endDrag,
      pointerleave: this.endDrag,
      wheel: this.wheelZoom,
    };
    Object.entries(listeners).forEach(([name, fn]) =>
      element.addEventListener(name, fn, { passive: name !== "wheel" })
    );
    this.teardownCanvas = () =>
      Object.entries(listeners).forEach(([name, fn]) =>
        element.removeEventListener(name, fn)
      );
  }

  // Ctrl/Cmd + wheel (and trackpad pinch, which sends ctrlKey) zooms around the
  // pointer. A plain wheel keeps scrolling the page.
  @action
  wheelZoom(event) {
    if (!(event.ctrlKey || event.metaKey) || !this.layout?.bounds.width) {
      return;
    }
    event.preventDefault();

    const pixels = event.deltaMode === 1 ? event.deltaY * 16 : event.deltaY;
    const zoom = Math.min(
      MAX_ZOOM,
      Math.max(MIN_ZOOM, this.zoom * Math.exp(-pixels * 0.002))
    );
    if (zoom === this.zoom) {
      return;
    }

    // Keep the point under the pointer still: with uniform scaling,
    // newViewX = pointX - (pointX - viewX) / factor.
    const svg = event.currentTarget;
    const point = new DOMPoint(event.clientX, event.clientY).matrixTransform(
      svg.getScreenCTM().inverse()
    );
    const [viewX, viewY] = this.viewBox.split(" ").map(Number);
    const factor = zoom / this.zoom;
    const { x, y, width, height } = this.layout.bounds;
    const newWidth = width / zoom;
    const newHeight = height / zoom;
    const newViewX = point.x - (point.x - viewX) / factor;
    const newViewY = point.y - (point.y - viewY) / factor;

    this.zoom = zoom;
    this.pan = {
      x: x + (width - newWidth) / 2 - newViewX,
      y: y + (height - newHeight) / 2 - newViewY,
    };
  }

  @action
  startDrag(event) {
    this.dragStart = { x: event.clientX, y: event.clientY, pan: this.pan };
  }

  @action
  drag(event) {
    if (!this.dragStart) {
      return;
    }
    const svg = event.currentTarget;
    const scale = this.layout.bounds.width / this.zoom / svg.clientWidth;
    this.pan = {
      x: this.dragStart.pan.x + (event.clientX - this.dragStart.x) * scale,
      y: this.dragStart.pan.y + (event.clientY - this.dragStart.y) * scale,
    };
  }

  @action
  endDrag(event) {
    const start = this.dragStart;
    this.dragStart = null;
    // A click on the empty canvas (not a drag, and not just leaving it) clears the selection.
    const clicked =
      start &&
      event.type === "pointerup" &&
      Math.hypot(event.clientX - start.x, event.clientY - start.y) <= 3;
    if (clicked && event.target.tagName === "svg") {
      this.select(null);
    }
  }

  #readQueryParams() {
    const url = this.router.currentURL;
    if (!url) {
      return;
    }
    const params = new URLSearchParams(url.split("?")[1] || "");
    const period = params.get("period");
    if (
      period === "custom" &&
      params.get("start_date") &&
      params.get("end_date")
    ) {
      this.period = "custom";
      this.fromDate = moment(params.get("start_date")).startOf("day").toDate();
      this.toDate = moment(params.get("end_date")).endOf("day").toDate();
    } else if (PERIODS.includes(parseInt(period, 10))) {
      this.period = parseInt(period, 10);
      this.fromDate = moment()
        .subtract(this.period, "days")
        .startOf("day")
        .toDate();
    }
    this.categories = (params.get("category_ids") || "")
      .split(",")
      .map((id) => Category.findById(parseInt(id, 10)))
      .filter(Boolean);
    this.groupId = parseInt(params.get("group_id"), 10) || null;
    this.metric = params.get("metric") === "posts" ? "posts" : "views";
    this.selectedId = parseInt(params.get("concept"), 10) || null;
  }

  #writeQueryParams() {
    if (!this.router.currentURL) {
      return;
    }
    const custom = this.isCustomPeriod;
    DiscourseURL.replaceState(
      applyQueryParams(this.router.currentURL, {
        period: this.period === 28 ? null : this.period,
        start_date: custom ? moment(this.fromDate).format("YYYY-MM-DD") : null,
        end_date: custom ? moment(this.toDate).format("YYYY-MM-DD") : null,
        category_ids: this.categories.map((c) => c.id).join(","),
        group_id: this.groupId,
        metric: this.metric === "views" ? null : this.metric,
        concept: this.selectedId,
      })
    );
  }

  <template>
    <div class="ai-concepts-activity" {{didInsert this.load}}>
      <div class="ai-concepts-activity__filters">
        <div class="ai-concepts-activity__period-buttons">
          {{#each this.periodOptions as |option|}}
            <DButton
              class={{if
                (eq this.period option.days)
                "btn-primary"
                "btn-default"
              }}
              @action={{fn this.selectPeriod option.days}}
              @translatedLabel={{option.label}}
            />
          {{/each}}
          <DButton
            class={{if this.isCustomPeriod "btn-primary" "btn-default"}}
            @action={{this.customPeriod}}
            @label="discourse_ai.concepts.activity.custom"
          />
        </div>

        {{#if this.isCustomPeriod}}
          <div class="ai-concepts-activity__custom-dates">
            <DDateTimeInputRange
              @from={{this.fromDate}}
              @onChange={{this.changeDateRange}}
              @showFromTime={{false}}
              @showToTime={{false}}
              @to={{this.toDate}}
            />
            <DButton @action={{this.load}} @label="refresh" />
          </div>
        {{/if}}

        <div class="ai-concepts-activity__filters-row">
          <CategorySelector
            class="ai-concepts-activity__categories"
            @categories={{this.categories}}
            @onChange={{this.changeCategories}}
            @options={{hash
              none="discourse_ai.concepts.activity.all_categories"
            }}
          />
          <ComboBox
            class="ai-concepts-activity__group"
            @content={{this.groupOptions}}
            @onChange={{this.changeGroup}}
            @options={{hash
              none="discourse_ai.concepts.activity.everyone"
              filterable=true
            }}
            @value={{this.groupId}}
          />
          <div class="ai-concepts-activity__metric">
            <DButton
              class={{if (eq this.metric "views") "btn-primary" "btn-default"}}
              @action={{fn this.setMetric "views"}}
              @translatedLabel={{this.viewsLabel}}
            />
            <DButton
              class={{if (eq this.metric "posts") "btn-primary" "btn-default"}}
              @action={{fn this.setMetric "posts"}}
              @label="discourse_ai.concepts.activity.posts"
            />
          </div>
        </div>
      </div>

      <DConditionalLoadingSpinner @condition={{this.loading}}>
        <div class="ai-concepts-activity__body">
          <div class="ai-concepts-activity__canvas">
            {{#if this.layout.nodes.length}}
              <svg
                class="ai-concepts-activity__svg"
                viewBox={{this.viewBox}}
                {{didInsert this.setupCanvas}}
              >
                <g class="ai-concepts-activity__links">
                  {{#each this.layout.links as |link|}}
                    <path
                      class="ai-concepts-activity__link
                        {{if link.active '--active'}}"
                      d={{link.d}}
                    />
                  {{/each}}
                </g>
                {{#each this.layout.nodes as |node|}}
                  <g
                    aria-label={{node.name}}
                    aria-pressed={{if
                      (eq node.state "selected")
                      "true"
                      "false"
                    }}
                    class="ai-concepts-activity__node --depth-{{node.depth}}
                      {{if node.state (concat '--' node.state)}}"
                    data-concept-id={{node.id}}
                    role="button"
                    tabindex="0"
                    transform={{node.transform}}
                    {{on "click" (fn this.select node.id)}}
                    {{on "keydown" (fn this.selectWithKeyboard node.id)}}
                  >
                    <title>{{node.name}}</title>
                    <circle
                      class="ai-concepts-activity__disc"
                      r={{node.r}}
                      style={{node.fill}}
                    />
                    {{#each node.segments as |segment|}}
                      <path
                        class="ai-concepts-activity__segment --{{segment.key}}"
                        d={{segment.d}}
                      />
                    {{/each}}
                  </g>
                {{/each}}
                <g class="ai-concepts-activity__labels">
                  {{#each this.layout.nodes as |node|}}
                    {{#if node.label}}
                      <text
                        class="ai-concepts-activity__label
                          {{node.label.className}}
                          {{if (eq node.state 'dimmed') '--dimmed'}}"
                        style={{node.label.size}}
                        transform={{node.transform}}
                        y={{node.label.y}}
                      >{{node.label.text}}</text>
                    {{/if}}
                  {{/each}}
                </g>
              </svg>
              <div class="ai-concepts-activity__controls">
                <DButton
                  class="btn-flat btn-small"
                  @action={{this.zoomOut}}
                  @icon="magnifying-glass-minus"
                  @title="discourse_ai.concepts.activity.zoom_out"
                />
                <DButton
                  class="btn-flat btn-small"
                  @action={{this.zoomIn}}
                  @icon="magnifying-glass-plus"
                  @title="discourse_ai.concepts.activity.zoom_in"
                />
                <DButton
                  class="btn-flat btn-small"
                  @action={{this.resetView}}
                  @icon="expand"
                  @title="discourse_ai.concepts.activity.fit"
                />
              </div>
              <div class="ai-concepts-activity__legend">
                <span class="--negative">{{i18n
                    "discourse_ai.concepts.activity.negative"
                  }}</span>
                <span class="--neutral">{{i18n
                    "discourse_ai.concepts.activity.neutral"
                  }}</span>
                <span class="--positive">{{i18n
                    "discourse_ai.concepts.activity.positive"
                  }}</span>
                <span class="--unclassified">{{i18n
                    "discourse_ai.concepts.activity.unclassified"
                  }}</span>
              </div>
            {{else}}
              <p class="ai-concepts-activity__empty">{{i18n
                  "discourse_ai.concepts.activity.empty"
                }}</p>
            {{/if}}
          </div>

          <div class="ai-concepts-activity__sidebar">
            {{#if this.selected}}
              <AdminConfigAreaCard
                class="ai-concepts-activity__details"
                @translatedHeading={{this.selected.name}}
              >
                <:headerAction>
                  <DButton
                    class="btn-flat btn-small"
                    @action={{fn this.select null}}
                    @icon="xmark"
                    @title="close"
                  />
                </:headerAction>
                <:content>
                  {{#if this.selected.parent}}
                    <DButton
                      class="btn-link ai-concepts-activity__parent"
                      @action={{fn this.select this.selected.parent.id}}
                      @icon="arrow-up"
                      @translatedLabel={{this.selected.parent.name}}
                    />
                  {{/if}}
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
                  <div class="ai-concepts-activity__sentiment-bar">
                    {{#each this.selected.sentimentBar as |part|}}
                      <span class="--{{part.key}}" style={{part.style}}></span>
                    {{/each}}
                  </div>

                  {{#if this.selected.children.length}}
                    <h4>{{i18n "discourse_ai.concepts.activity.children"}}</h4>
                    <div class="ai-concepts-activity__pills">
                      {{#each this.selected.children as |child|}}
                        <DButton
                          class="btn-default btn-small"
                          @action={{fn this.select child.id}}
                          @translatedLabel={{child.name}}
                        />
                      {{/each}}
                    </div>
                  {{/if}}

                  {{#if this.selected.neighbors.length}}
                    <h4>{{i18n "discourse_ai.concepts.activity.neighbors"}}</h4>
                    <div class="ai-concepts-activity__pills">
                      {{#each this.selected.neighbors as |neighbor|}}
                        <DButton
                          class="btn-default btn-small"
                          @action={{fn this.select neighbor.id}}
                          @translatedLabel={{neighbor.name}}
                        />
                      {{/each}}
                    </div>
                  {{/if}}

                  {{#if this.loadingTopTopics}}
                    <div class="spinner small"></div>
                  {{else if this.selected.topTopics.length}}
                    <h4>{{i18n
                        "discourse_ai.concepts.activity.top_topics"
                      }}</h4>
                    <ul class="ai-concepts-activity__topics">
                      {{#each this.selected.topTopics as |topic|}}
                        <li>
                          <a href={{topic.url}}>{{topic.title}}</a>
                        </li>
                      {{/each}}
                    </ul>
                  {{/if}}

                  {{#if this.participantsCount}}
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
                  {{/if}}

                  <DButton
                    class="btn-default"
                    @href={{this.selected.filterUrl}}
                    @icon="filter"
                    @label="discourse_ai.concepts.activity.open_filter"
                  />
                </:content>
              </AdminConfigAreaCard>
            {{else}}
              <AdminConfigAreaCard
                class="ai-concepts-activity__ranking"
                @heading="discourse_ai.concepts.activity.ranking"
              >
                <:content>
                  <table class="d-table">
                    <tbody class="d-table__body">
                      {{#each this.ranking as |concept|}}
                        <tr class="d-table__row" data-concept-id={{concept.id}}>
                          <td class="d-table__cell">
                            <DButton
                              class="btn-transparent ai-concepts-activity__rank-name"
                              @action={{fn this.select concept.id}}
                            >
                              <span
                                class="ai-concepts-activity__dot"
                                style={{concept.dot}}
                              ></span>
                              {{concept.name}}
                            </DButton>
                          </td>
                          <td
                            class="d-table__cell --detail ai-concepts-activity__rank-value"
                          >{{concept.value}}</td>
                        </tr>
                      {{/each}}
                    </tbody>
                  </table>
                </:content>
              </AdminConfigAreaCard>
            {{/if}}
          </div>
        </div>
      </DConditionalLoadingSpinner>
    </div>
  </template>
}
