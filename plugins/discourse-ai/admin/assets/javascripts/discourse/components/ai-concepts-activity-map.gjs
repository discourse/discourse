import Component from "@glimmer/component";
import { cached, tracked } from "@glimmer/tracking";
import { concat } from "@ember/helper";
import { action } from "@ember/object";
import didInsert from "@ember/render-modifiers/modifiers/did-insert";
import didUpdate from "@ember/render-modifiers/modifiers/did-update";
import { trustHTML } from "@ember/template";
import AdminConfigAreaCard from "discourse/admin/components/admin-config-area-card";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { number } from "discourse/lib/formatter";
import getURL from "discourse/lib/get-url";
import DButton from "discourse/ui-kit/d-button";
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

const ZOOM_STEP = 1.25;
const MIN_ZOOM = 0.5;
const LABEL_PX = 12;
const CHAR_WIDTH = 0.56; // average glyph width as a share of the font size
const MIN_LABEL_CHARS = 4;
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
  @tracked selectedId = null;
  @tracked details = null;
  @tracked participants = [];
  @tracked participantsCount = 0;
  @tracked participantRows = INITIAL_PARTICIPANT_ROWS;
  @tracked participantColumns = 6;
  @tracked loadingParticipants = false;
  @tracked loadingTopTopics = false;
  @tracked zoom = 1;
  @tracked canvasSize = { width: 0, height: 0 };
  @tracked pan = { x: 0, y: 0 };

  dragStart = null;
  pointers = new Map();
  pinchDistance = null;
  detailsGeneration = 0;
  justPanned = false;

  willDestroy() {
    super.willDestroy(...arguments);
    this.teardownCanvas?.();
  }

  get conceptsById() {
    return new Map((this.data?.concepts || []).map((c) => [c.id, c]));
  }

  // Positions only depend on the data and metric, so panning, zooming and
  // selecting don't lay the map out again.
  @cached
  get baseLayout() {
    if (!this.data) {
      return null;
    }
    return buildActivityLayout(
      this.data.concepts,
      this.data.neighbors,
      this.metric,
      this.canvasAspect
    );
  }

  @cached
  get layout() {
    const layout = this.baseLayout;
    if (!layout) {
      return null;
    }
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
          ring,
        };
      }),
      // Neighbour links still shape the layout, but are only drawn for the
      // selected concept.
      links: layout.links
        .filter(
          (link) => selected && (link.a === selected || link.b === selected)
        )
        .map((link) => {
          const a = positions.get(link.a);
          const b = positions.get(link.b);
          const mx = (a.x + b.x) / 2;
          const my = (a.y + b.y) / 2 - Math.hypot(b.x - a.x, b.y - a.y) * 0.15;
          return {
            ...link,
            d: `M${a.x},${a.y} Q${mx},${my} ${b.x},${b.y}`,
            active: true,
          };
        }),
    };
  }

  // Lay the map out to the canvas shape (tall on phones, wide on desktop),
  // rounded so small resizes don't trigger a new layout.
  get canvasAspect() {
    const { width, height } = this.canvasSize;
    if (!width || !height) {
      return 1.6;
    }
    return Math.min(3, Math.max(0.5, Math.round((width / height) * 4) / 4));
  }

  // Screen pixels per SVG unit (the viewBox is scaled to fit, keeping its
  // aspect ratio).
  get pixelsPerUnit() {
    const bounds = this.baseLayout?.bounds;
    const { width, height } = this.canvasSize;
    if (!bounds?.width || !width) {
      return 1;
    }
    return Math.min(
      width / (bounds.width / this.zoom),
      height / (bounds.height / this.zoom)
    );
  }

  // Labels keep a constant on-screen size: zooming in reveals more of a name
  // and zooming out hides names that no longer fit.
  get labels() {
    const layout = this.layout;
    if (!layout) {
      return [];
    }
    const scale = this.pixelsPerUnit;
    const parentIds = new Set(layout.nodes.map((n) => n.parent_id));
    return layout.nodes.flatMap((node) => {
      const label = this.labelFor(node, scale, parentIds.has(node.id));
      return label
        ? [{ ...label, transform: node.transform, state: node.state }]
        : [];
    });
  }

  get viewBox() {
    const bounds = this.baseLayout?.bounds;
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
      filterUrl: getURL(
        `/filter?q=${encodeURIComponent(`concept:${concept.slug || concept.name}`)}`
      ),
    };
  }

  get data() {
    return Array.isArray(this.args.data?.concepts) ? this.args.data : null;
  }

  get metric() {
    return this.args.metric || "views";
  }

  get filterParams() {
    return this.args.filterParams || {};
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

  labelFor(node, scale, isParent) {
    const px = isParent ? LABEL_PX + 1 : LABEL_PX;
    const selected = node.id === this.selectedId;
    // Room on screen: inside the inner ring for leaves (a little spill is
    // fine with the halo), a bit wider than the circle for parent titles.
    const room = (isParent ? 2.4 * node.r : 2.2 * (node.r - node.ring)) * scale;
    const fit = Math.floor(room / (px * CHAR_WIDTH));
    if (!selected && fit < MIN_LABEL_CHARS) {
      return null;
    }
    const name = node.name;
    const text =
      selected || name.length <= fit ? name : `${name.slice(0, fit - 1)}…`;
    const size = px / scale;
    return {
      text,
      y: isParent ? -node.r - 6 / scale : size / 3,
      style: trustHTML(
        `font-size: ${size.toFixed(3)}px; stroke-width: ${(3 / scale).toFixed(3)}px`
      ),
      className: isParent
        ? "--parent"
        : selected
          ? "--leaf --selected"
          : "--leaf",
    };
  }

  hasChildren(id) {
    return this.data.concepts.some((c) => c.parent_id === id);
  }

  // The report refetches data when its filters change.
  @action
  dataChanged() {
    this.resetView();
    if (this.selectedId && !this.conceptsById.has(this.selectedId)) {
      this.selectedId = null;
    }
    this.loadTopTopics();
  }

  @action
  select(id, event) {
    event?.stopPropagation();
    // Releasing a pan over a donut fires a click; that isn't a selection.
    if (event?.type === "click" && this.justPanned) {
      this.justPanned = false;
      return;
    }
    this.selectedId = id;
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

    const generation = this.detailsGeneration;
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
      if (generation === this.detailsGeneration) {
        this.participants = [...this.participants, ...result.participants];
      }
    } catch (e) {
      popupAjaxError(e);
    } finally {
      if (generation === this.detailsGeneration) {
        this.loadingParticipants = false;
      }
    }
  }

  @action
  selectWithKeyboard(id, event) {
    if (event.key === "Enter" || event.key === " ") {
      event.preventDefault();
      this.select(id, event);
    }
  }

  // Each selection (or data change) starts a new generation; responses from
  // an older one are dropped, even when the same concept is selected again.
  async loadTopTopics() {
    const generation = ++this.detailsGeneration;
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
      if (generation === this.detailsGeneration) {
        this.details = result;
        this.participants = result.participants;
        this.participantsCount = result.participants_count;
      }
    } catch (e) {
      popupAjaxError(e);
    } finally {
      if (generation === this.detailsGeneration) {
        this.loadingTopTopics = false;
      }
    }
  }

  @action
  measureCanvas(entries) {
    const { width, height } = entries[0].contentRect;
    this.canvasSize = { width, height };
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
      pointercancel: this.endDrag,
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
    if (!(event.ctrlKey || event.metaKey) || !this.baseLayout?.bounds.width) {
      return;
    }
    event.preventDefault();

    const pixels = event.deltaMode === 1 ? event.deltaY * 16 : event.deltaY;
    const zoom = this.zoom * Math.exp(-pixels * 0.002);

    this.zoomAt(event.currentTarget, event.clientX, event.clientY, zoom);
  }

  // Zooms to `zoom` keeping the point under (clientX, clientY) still: with
  // uniform scaling, newViewX = pointX - (pointX - viewX) / factor.
  zoomAt(svg, clientX, clientY, zoom) {
    zoom = Math.min(MAX_ZOOM, Math.max(MIN_ZOOM, zoom));
    if (zoom === this.zoom || !this.baseLayout?.bounds.width) {
      return;
    }
    const point = new DOMPoint(clientX, clientY).matrixTransform(
      svg.getScreenCTM().inverse()
    );
    const [viewX, viewY] = this.viewBox.split(" ").map(Number);
    const factor = zoom / this.zoom;
    const { x, y, width, height } = this.baseLayout.bounds;
    const newViewX = point.x - (point.x - viewX) / factor;
    const newViewY = point.y - (point.y - viewY) / factor;

    this.zoom = zoom;
    this.pan = {
      x: x + (width - width / zoom) / 2 - newViewX,
      y: y + (height - height / zoom) / 2 - newViewY,
    };
  }

  @action
  startDrag(event) {
    this.pointers.set(event.pointerId, { x: event.clientX, y: event.clientY });
    if (this.pointers.size === 2) {
      // Two fingers: pinch to zoom instead of panning.
      this.dragStart = null;
      this.pinchDistance = this.pointerDistance();
      return;
    }
    this.justPanned = false;
    this.dragStart = { x: event.clientX, y: event.clientY, pan: this.pan };
  }

  pointerDistance() {
    const [a, b] = [...this.pointers.values()];
    return Math.hypot(a.x - b.x, a.y - b.y);
  }

  @action
  drag(event) {
    if (this.pointers.has(event.pointerId)) {
      this.pointers.set(event.pointerId, {
        x: event.clientX,
        y: event.clientY,
      });
    }
    if (this.pointers.size === 2 && this.pinchDistance) {
      const [a, b] = [...this.pointers.values()];
      const distance = this.pointerDistance();
      this.zoomAt(
        event.currentTarget,
        (a.x + b.x) / 2,
        (a.y + b.y) / 2,
        this.zoom * (distance / this.pinchDistance)
      );
      this.pinchDistance = distance;
      this.justPanned = true;
      return;
    }
    if (!this.dragStart) {
      return;
    }
    const svg = event.currentTarget;
    const scale = this.baseLayout.bounds.width / this.zoom / svg.clientWidth;
    this.pan = {
      x: this.dragStart.pan.x + (event.clientX - this.dragStart.x) * scale,
      y: this.dragStart.pan.y + (event.clientY - this.dragStart.y) * scale,
    };
  }

  @action
  endDrag(event) {
    this.pointers.delete(event.pointerId);
    if (this.pointers.size < 2) {
      this.pinchDistance = null;
    }
    const start = this.dragStart;
    this.dragStart = null;
    this.justPanned =
      !!start &&
      event.type === "pointerup" &&
      Math.hypot(event.clientX - start.x, event.clientY - start.y) > 3;
    // A click on the empty canvas (not a drag, and not just leaving it) clears the selection.
    const clicked =
      start &&
      event.type === "pointerup" &&
      Math.hypot(event.clientX - start.x, event.clientY - start.y) <= 3;
    if (clicked && event.target.tagName === "svg") {
      this.select(null);
    }
  }

  <template>
    <div
      class="ai-concepts-activity {{if @compact '--compact'}}"
      {{didUpdate this.dataChanged @data}}
    >
      <div class="ai-concepts-activity__body">
        <div class="ai-concepts-activity__canvas">
          {{#if this.layout.nodes.length}}
            <svg
              class="ai-concepts-activity__svg"
              viewBox={{this.viewBox}}
              {{didInsert this.setupCanvas}}
              {{dOnResize this.measureCanvas}}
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
                  aria-pressed={{if (eq node.state "selected") "true" "false"}}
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
                {{#each this.labels as |label|}}
                  <text
                    class="ai-concepts-activity__label
                      {{label.className}}
                      {{if (eq label.state 'dimmed') '--dimmed'}}"
                    style={{label.style}}
                    transform={{label.transform}}
                    y={{label.y}}
                  >{{label.text}}</text>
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

        {{#unless @compact}}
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
                  <div class="ai-concepts-activity__details-grid">
                    <div class="ai-concepts-activity__details-col">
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
                          @label={{i18n
                            "discourse_ai.concepts.activity.topics"
                          }}
                          @value={{this.selected.topic_count}}
                        />
                      </DStatTiles>
                      <div class="ai-concepts-activity__sentiment-bar">
                        {{#each this.selected.sentimentBar as |part|}}
                          <span
                            class="--{{part.key}}"
                            style={{part.style}}
                          ></span>
                        {{/each}}
                      </div>

                      {{#if this.selected.children.length}}
                        <h4>{{i18n
                            "discourse_ai.concepts.activity.children"
                          }}</h4>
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
                        <h4>{{i18n
                            "discourse_ai.concepts.activity.neighbors"
                          }}</h4>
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

                      <DButton
                        class="btn-default ai-concepts-activity__filter-link"
                        @href={{this.selected.filterUrl}}
                        @icon="filter"
                        @label="discourse_ai.concepts.activity.open_filter"
                      />
                    </div>

                    <div class="ai-concepts-activity__details-col">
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

                    </div>

                    <div class="ai-concepts-activity__details-col">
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
                              <DUserAvatar
                                @size="large"
                                @user={{participant}}
                              />
                              <span
                                class="ai-concepts-activity__participant-badge"
                              >{{dIcon
                                  participant.badge.icon
                                }}{{participant.badge.count}}</span>
                            </li>
                          {{/each}}
                          {{#if this.participantGrid.more}}
                            <li
                              class="ai-concepts-activity__participant --more"
                            >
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

                    </div>
                  </div>
                </:content>
              </AdminConfigAreaCard>
            {{else}}
              <AdminConfigAreaCard
                class="ai-concepts-activity__ranking"
                @heading="discourse_ai.concepts.activity.ranking"
              >
                <:content>
                  <ol class="ai-concepts-activity__rank-list">
                    {{#each this.ranking as |concept|}}
                      <li data-concept-id={{concept.id}}>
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
                        <span
                          class="ai-concepts-activity__rank-value"
                        >{{concept.value}}</span>
                      </li>
                    {{/each}}
                  </ol>
                </:content>
              </AdminConfigAreaCard>
            {{/if}}
          </div>
        {{/unless}}
      </div>
    </div>
  </template>
}
