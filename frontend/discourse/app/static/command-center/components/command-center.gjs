import Component from "@glimmer/component";
import { cached, tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { getOwner } from "@ember/owner";
import { cancel, next } from "@ember/runloop";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import { emojiReplacementRegex } from "pretty-text/emoji";
import categoryColorVariable from "discourse/helpers/category-color-variable";
import discourseDebounce from "discourse/lib/debounce";
import discourseLater from "discourse/lib/later";
import { emojiUnescape } from "discourse/lib/text";
import { manuallyTrack } from "discourse/lib/tracked-tools";
import { escapeExpression } from "discourse/lib/utilities";
import {
  buildContext,
  executeItem,
  filterStaleAsyncItems,
  getAsyncItems,
  getSubMenuItems,
  getSyncItems,
  groupItems,
  preloadProviders,
  recordSelection,
} from "discourse/static/command-center/engine";
import {
  highlightSegments,
  scoreCommandItem,
} from "discourse/static/command-center/fuzzy-match";
import { hasAdminFeatureIndex } from "discourse/static/command-center/providers/admin-provider";
import { sanitizeHexColor } from "discourse/static/command-center/url-utils";
import DButton from "discourse/ui-kit/d-button";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DShortcut from "discourse/ui-kit/d-shortcut";
import dCategoryLink from "discourse/ui-kit/helpers/d-category-link";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dDiscourseTags from "discourse/ui-kit/helpers/d-discourse-tags";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import dReplaceEmoji from "discourse/ui-kit/helpers/d-replace-emoji";
import dAutoFocus from "discourse/ui-kit/modifiers/d-auto-focus";
import { i18n } from "discourse-i18n";

const ASYNC_DEBOUNCE_DELAY = 100;
const ANON_ASYNC_DEBOUNCE_DELAY = 400;
const ORDER_LOCK_DELAY = 200;
const EMOJI_IMG_TAG_REGEX = /(<img\b[^>]*>)/g;
const EMOJI_SHORTCODE_PREFIX_REGEX = /^:[^\s:]+(?::t\d)?:/;
const EMOJI_EMOTICON_PREFIX_REGEX = /^:[^\s:]+/;

let emojiUnicodePrefixRegex;

function getEmojiUnicodePrefixRegex() {
  emojiUnicodePrefixRegex ??= new RegExp(`^(?:${emojiReplacementRegex})`);
  return emojiUnicodePrefixRegex;
}

function matchEmojiSourceLength(escapedFull, pos) {
  const slice = escapedFull.slice(pos);
  const match =
    slice.match(getEmojiUnicodePrefixRegex()) ||
    slice.match(EMOJI_SHORTCODE_PREFIX_REGEX) ||
    slice.match(EMOJI_EMOTICON_PREFIX_REGEX);
  return match ? match[0].length : 0;
}

function splitShortcutSequence(shortcut) {
  return shortcut ? shortcut.split(/\s+/).filter(Boolean) : [];
}

function prefixColorStyle(prefixColor) {
  const safeColor = sanitizeHexColor(prefixColor);
  return safeColor ? trustHTML(`color: ${safeColor}`) : undefined;
}

function formatEmojiCode(value) {
  return `:${value}:`;
}

function hasSubmenu(item) {
  return Boolean(
    item?.children?.length || typeof item?.getChildren === "function"
  );
}

function hasPanel(item) {
  return Boolean(item?.panel?.component);
}

function hasDrilldown(item) {
  return hasSubmenu(item) || hasPanel(item);
}

function formatBadgeCount(count) {
  return count > 99 ? "99+" : String(count);
}

function squareSwatchStyle(colors) {
  const rawColors = Array.isArray(colors) ? colors : [colors];
  const safeColors = rawColors
    .map((color) => sanitizeHexColor(color))
    .filter(Boolean)
    .slice(0, 2);

  if (!safeColors.length) {
    return undefined;
  }

  if (safeColors.length === 1) {
    return trustHTML(`background-color: ${safeColors[0]}`);
  }

  return trustHTML(
    `background: linear-gradient(90deg, ${safeColors[0]} 50%, ${safeColors[1]} 50%)`
  );
}

function buildTopicMeta(item, taggingEnabled) {
  const topic = item?.topic;
  if (!topic) {
    return null;
  }

  const categoryBadge = topic.category
    ? dCategoryLink(topic.category, { link: false })
    : null;
  const hasCategory = Boolean(categoryBadge?.toString());

  let tagsList = null;
  if (taggingEnabled) {
    if (typeof topic.get === "function") {
      tagsList = dDiscourseTags(topic, { tagName: "span" });
    } else if (topic.tags?.length) {
      tagsList = dDiscourseTags(null, { tags: topic.tags, tagName: "span" });
    }
  }
  const hasTags = Boolean(tagsList?.toString());

  if (!hasCategory && !hasTags) {
    return null;
  }

  return {
    category: hasCategory ? categoryBadge : null,
    tags: hasTags ? tagsList : null,
  };
}

function renderHighlightedEmojiLabel(labelSegments) {
  if (!labelSegments?.length) {
    return null;
  }

  const escapedParts = labelSegments.map((segment) => ({
    text: escapeExpression(segment.text || ""),
    match: Boolean(segment.match),
  }));
  const escapedFull = escapedParts.map((part) => part.text).join("");
  const emojiFull = emojiUnescape(escapedFull);

  if (!emojiFull || emojiFull === escapedFull) {
    return null;
  }

  if (!escapedParts.some((part) => part.match)) {
    return trustHTML(emojiFull);
  }

  const isMatch = new Uint8Array(escapedFull.length);
  let cursor = 0;
  for (const part of escapedParts) {
    if (part.match) {
      isMatch.fill(1, cursor, cursor + part.text.length);
    }
    cursor += part.text.length;
  }

  const tokens = emojiFull.split(EMOJI_IMG_TAG_REGEX);
  let pos = 0;
  let html = "";

  for (let i = 0; i < tokens.length; i++) {
    const token = tokens[i];
    if (!token) {
      continue;
    }

    if (i % 2 === 1) {
      let spanStart = pos;
      let spanLength = matchEmojiSourceLength(escapedFull, spanStart);

      while (
        spanLength > 0 &&
        emojiUnescape(escapedFull.slice(spanStart, spanStart + spanLength)) ===
          ""
      ) {
        spanStart += spanLength;
        spanLength = matchEmojiSourceLength(escapedFull, spanStart);
      }

      let nextPos;
      if (spanLength > 0) {
        nextPos = spanStart + spanLength;
      } else {
        let nextPlain = "";
        for (let j = i + 1; j < tokens.length; j += 2) {
          if (tokens[j]) {
            nextPlain = tokens[j];
            break;
          }
        }
        nextPos = nextPlain
          ? escapedFull.indexOf(nextPlain, spanStart + 1)
          : escapedFull.length;
        if (nextPos === -1) {
          nextPos = escapedFull.length;
        }
      }

      let highlighted = false;
      for (let k = spanStart; k < nextPos; k++) {
        if (isMatch[k]) {
          highlighted = true;
          break;
        }
      }

      html += highlighted
        ? `<mark class="command-center__highlight">${token}</mark>`
        : token;

      pos = nextPos;
      continue;
    }

    const found = escapedFull.indexOf(token, pos);
    if (found === -1) {
      html += token;
      continue;
    }

    let runStart = 0;
    while (runStart < token.length) {
      const matched = isMatch[found + runStart] === 1;
      let runEnd = runStart + 1;
      while (
        runEnd < token.length &&
        (isMatch[found + runEnd] === 1) === matched
      ) {
        runEnd++;
      }

      const slice = token.slice(runStart, runEnd);
      html += matched
        ? `<mark class="command-center__highlight">${slice}</mark>`
        : slice;
      runStart = runEnd;
    }

    pos = found + token.length;
  }

  return trustHTML(html);
}

const CommandCenterItemBody = <template>
  <span
    class="command-center__item-icon"
    style={{prefixColorStyle @item.prefixColor}}
  >
    {{#if (eq @item.prefixType "image")}}
      <img
        alt=""
        class={{dConcatClass
          "command-center__item-image"
          (if @item.prefixActive "is-active")
        }}
        src={{@item.prefixValue}}
      />
    {{else if (eq @item.prefixType "text")}}
      <span class="command-center__item-text">{{@item.prefixValue}}</span>
    {{else if (eq @item.prefixType "emoji")}}
      <span class="command-center__item-emoji">{{dReplaceEmoji
          (formatEmojiCode @item.prefixValue)
        }}</span>
    {{else if (eq @item.prefixType "icon")}}
      {{dIcon (or @item.prefixValue @item.icon "arrow-right")}}
    {{else if (eq @item.prefixType "square")}}
      <span
        class="command-center__item-swatch"
        style={{squareSwatchStyle @item.prefixValue}}
      ></span>
    {{else if @item.color}}
      <span
        class="command-center__item-swatch"
        style={{categoryColorVariable @item.color}}
      ></span>
    {{else}}
      {{dIcon (or @item.icon "arrow-right")}}
    {{/if}}
    {{#if @item.prefixBadge}}
      {{dIcon @item.prefixBadge class="command-center__item-badge"}}
    {{/if}}
  </span>
  <span class="command-center__item-body">
    <span class="command-center__item-label">
      {{~#let
        (renderHighlightedEmojiLabel @item.labelSegments)
        as |emojiLabel|
      ~}}
        {{~#if emojiLabel~}}
          {{~emojiLabel~}}
        {{~else~}}
          {{~#each @item.labelSegments as |segment|~}}
            {{~#if segment.match~}}
              <mark class="command-center__highlight">{{segment.text}}</mark>
            {{~else~}}
              {{segment.text}}
            {{~/if~}}
          {{~/each~}}
        {{~/if~}}
      {{~/let~}}
    </span>
    {{#let (buildTopicMeta @item @taggingEnabled) as |topicMeta|}}
      {{#if topicMeta}}
        <span class="command-center__item-topic-meta">
          {{#if topicMeta.category}}
            {{topicMeta.category}}
          {{/if}}
          {{#if topicMeta.tags}}
            {{topicMeta.tags}}
          {{/if}}
        </span>
      {{/if}}
    {{/let}}
    {{#if @item.subtitle}}
      <span class="command-center__item-subtitle">
        {{@item.subtitle}}
      </span>
    {{/if}}
  </span>
  <span class="command-center__item-meta">
    {{#if @item.badgeCount}}
      <span
        class={{dConcatClass
          "command-center__item-badge-count"
          (if @item.badgeHighlight "--highlight")
        }}
      >
        {{formatBadgeCount @item.badgeCount}}
      </span>
    {{/if}}
    {{#if @item.active}}
      {{dIcon "check" class="command-center__item-active"}}
    {{/if}}
    {{#if @item.shortcut}}
      <span class="command-center__item-shortcut">
        {{#each (splitShortcutSequence @item.shortcut) as |part|}}
          <DShortcut @keys={{part}} />
        {{/each}}
      </span>
    {{/if}}
    {{#if (hasDrilldown @item)}}
      {{dIcon "chevron-right" class="command-center__item-arrow"}}
    {{/if}}
  </span>
</template>;

export default class CommandCenter extends Component {
  @service a11y;
  @service keyValueStore;
  @service site;
  @service siteSettings;

  @tracked query = this.args.initialQuery ?? "";
  @tracked scope = this.args.initialScope ?? null;
  @tracked activePanel = null;
  @tracked subMenuStack = [];
  @tracked activeIndex = 0;
  @tracked asyncItems = [];
  @tracked subMenuItems = [];
  @tracked isLoading = false;
  @tracked adminFeatureIndexLoaded = false;

  context;
  #asyncItemsByProvider = new Map();
  #lastPointerPosition = null;
  #lockedLayout = null;
  #orderLocked = false;
  #orderLockTimer = null;
  #pendingSlowUpdates = [];
  #searchAbortController = null;
  #searchTimer = null;
  #selectedItemId = null;

  constructor() {
    super(...arguments);
    this.context = buildContext(getOwner(this), {
      composerToolbarEvent: this.args.composerToolbarEvent,
    });
    this.args.registerBeforeClose?.(() => this.#handleEscapeBeforeClose());

    if (!this.activeSubMenu) {
      preloadProviders(this.context).then(() => {
        if (!this.isDestroying && hasAdminFeatureIndex(this.context)) {
          this.adminFeatureIndexLoaded = true;
        }
      });
    }

    if (this.scope === "admin" || this.query.trim()) {
      this.#runAsyncSearch();
    }
  }

  willDestroy() {
    super.willDestroy(...arguments);
    this.args.registerBeforeClose?.(null);
    this.#cancelAsyncSearch();
  }

  get activeSubMenu() {
    return this.subMenuStack[this.subMenuStack.length - 1] || null;
  }

  get placeholderText() {
    if (this.activePanel) {
      return (
        this.activePanel.placeholder ||
        i18n("command_center.placeholder_submenu", {
          title: this.activePanel.label,
        })
      );
    }

    if (this.activeSubMenu) {
      return (
        this.activeSubMenu.placeholder ||
        i18n("command_center.placeholder_submenu", {
          title: this.activeSubMenu.label,
        })
      );
    }

    if (this.scope) {
      return i18n(`command_center.placeholder_${this.scope}`);
    }

    return i18n("command_center.placeholder");
  }

  get scopeLabel() {
    if (!this.scope) {
      return null;
    }

    return i18n(`command_center.scopes.${this.scope}`);
  }

  get isDynamicSubMenu() {
    return typeof this.activeSubMenu?.getChildren === "function";
  }

  @cached
  get syncItems() {
    if (this.activeSubMenu) {
      if (this.isDynamicSubMenu) {
        return [];
      }

      const trimmed = this.query.trim();
      const children = this.activeSubMenu.children || [];

      if (!trimmed) {
        return children.map((child) => ({
          ...child,
          group: child.group || "actions",
          labelSegments: [{ text: child.label || "", match: false }],
        }));
      }

      const matched = [];
      for (const child of children) {
        const match = scoreCommandItem(child, trimmed);
        if (!match) {
          continue;
        }
        matched.push({
          ...child,
          group: child.group || "actions",
          score: match.score,
          labelSegments: highlightSegments(child.label, match.labelRanges),
        });
      }

      matched.sort((a, b) => b.score - a.score);
      return matched;
    }

    // The admin pages come from a session cache the index lands in while open.
    manuallyTrack(this.adminFeatureIndexLoaded);
    return getSyncItems({
      query: this.query,
      scope: this.scope,
      context: this.context,
    });
  }

  @cached
  get displayData() {
    const combined = this.activeSubMenu
      ? this.isDynamicSubMenu
        ? this.subMenuItems
        : this.syncItems
      : [...this.syncItems, ...this.asyncItems];

    const groups = groupItems(combined, {
      isAdmin: this.context.isAdmin,
      lockedLayout: this.activeSubMenu ? null : this.#lockedLayout,
    });
    const flatItems = [];
    let flatIndex = 0;

    const indexedGroups = groups.map((group) => ({
      ...group,
      items: group.items.map((item) => {
        const entry = { ...item, flatIndex };
        flatItems.push(entry);
        flatIndex++;
        return entry;
      }),
    }));

    return { groups: indexedGroups, flatItems };
  }

  @cached
  get groupedResults() {
    return this.displayData.groups;
  }

  @cached
  get flatItems() {
    return this.displayData.flatItems;
  }

  get clampedActiveIndex() {
    return this.flatItems.length
      ? Math.min(this.activeIndex, this.flatItems.length - 1)
      : 0;
  }

  get activeItem() {
    return this.flatItems[this.clampedActiveIndex] || null;
  }

  get activeOptionId() {
    if (this.activePanel) {
      return undefined;
    }

    return this.activeItem
      ? `command-center-option-${this.activeItem.flatIndex}`
      : undefined;
  }

  get hasResults() {
    return this.flatItems.length > 0;
  }

  get emptyMessage() {
    const trimmed = this.query.trim();
    const searchTerm = this.activeSubMenu
      ? trimmed
      : trimmed.replace(/^[>#@]\s*/, "");

    if (searchTerm) {
      return i18n("command_center.no_results", { query: trimmed });
    }
    if (!this.activeSubMenu && trimmed.startsWith(">")) {
      return i18n("command_center.placeholder_commands");
    }
    if (!this.activeSubMenu && trimmed.startsWith("#")) {
      return i18n("command_center.placeholder_entities");
    }
    if (!this.activeSubMenu && trimmed.startsWith("@")) {
      return i18n("command_center.placeholder_users");
    }
    if (this.activeSubMenu?.placeholder) {
      return this.activeSubMenu.placeholder;
    }
    return i18n("command_center.no_items");
  }

  get showAnonCta() {
    return !this.context?.currentUser && !this.site.isReadOnly;
  }

  get canSignUp() {
    return (
      !this.site.isReadOnly &&
      !this.siteSettings.invite_only &&
      this.siteSettings.allow_new_registrations &&
      !this.siteSettings.enable_discourse_connect
    );
  }

  get anonCtaMessage() {
    return i18n(
      this.canSignUp
        ? "command_center.anon_signup_cta"
        : "command_center.anon_login_cta"
    );
  }

  @action
  onInput(event) {
    this.query = event.target.value;
    if (this.activePanel) {
      return;
    }

    this.activeIndex = 0;
    this.#selectedItemId = null;
    this.#resetOrderLock();

    if (this.activeSubMenu) {
      if (this.isDynamicSubMenu) {
        this.subMenuItems = [];
        this.#scheduleSubMenuSearch();
      } else {
        this.#announceResults();
      }
      return;
    }

    if (!this.query.trim() && this.scope !== "admin") {
      this.#asyncItemsByProvider.clear();
      this.asyncItems = [];
      this.#cancelAsyncSearch();
      return;
    }

    for (const [providerId, items] of this.#asyncItemsByProvider.entries()) {
      const retained = filterStaleAsyncItems(items, {
        query: this.query,
        scope: this.scope,
        context: this.context,
      });

      if (retained.length > 0) {
        this.#asyncItemsByProvider.set(providerId, retained);
      } else {
        this.#asyncItemsByProvider.delete(providerId);
      }
    }
    this.asyncItems = this.#flattenAsyncItems();

    this.#scheduleAsyncSearch();
  }

  @action
  onKeyDown(event) {
    if (event.isComposing || event.keyCode === 229) {
      return;
    }

    if (this.activePanel) {
      if (event.key === "Enter") {
        event.preventDefault();
        event.stopPropagation();
        const trimmed = this.query.trim();
        if (trimmed) {
          this.activePanel = {
            ...this.activePanel,
            query: trimmed,
            submitCount: (this.activePanel.submitCount || 0) + 1,
          };
        }
        return;
      }

      if (event.key === "Backspace" && this.query === "") {
        event.preventDefault();
        this.closePanel();
        return;
      }

      if (event.key === "Escape") {
        event.preventDefault();
        event.stopPropagation();
        this.closePanel();
      }
      return;
    }

    const items = this.flatItems;

    if (event.key === "ArrowDown") {
      event.preventDefault();
      event.stopPropagation();
      if (!this.activeSubMenu && this.query.trim()) {
        this.#lockOrder({ userInitiated: true });
      }
      if (items.length > 0) {
        this.activeIndex = (this.clampedActiveIndex + 1) % items.length;
        this.#selectedItemId = items[this.activeIndex]?.id || null;
        this.#scrollActiveItemIntoView();
      }
      return;
    }

    if (event.key === "ArrowUp") {
      event.preventDefault();
      event.stopPropagation();
      if (!this.activeSubMenu && this.query.trim()) {
        this.#lockOrder({ userInitiated: true });
      }
      if (items.length > 0) {
        this.activeIndex =
          (this.clampedActiveIndex - 1 + items.length) % items.length;
        this.#selectedItemId = items[this.activeIndex]?.id || null;
        this.#scrollActiveItemIntoView();
      }
      return;
    }

    if (event.key === "Enter") {
      event.preventDefault();
      event.stopPropagation();
      if (this.activeItem) {
        this.onSelectItem(this.activeItem, event);
      }
      return;
    }

    if (
      event.key === "ArrowRight" &&
      this.query === "" &&
      hasSubmenu(this.activeItem)
    ) {
      event.preventDefault();
      event.stopPropagation();
      this.onSelectItem(this.activeItem, event);
      return;
    }

    if (
      event.key === "ArrowLeft" &&
      this.query === "" &&
      this.subMenuStack.length > 0
    ) {
      event.preventDefault();
      event.stopPropagation();
      this.popSubMenu();
      return;
    }

    if (event.key === "Backspace" && this.query === "") {
      if (this.subMenuStack.length > 0) {
        event.preventDefault();
        this.popSubMenu();
      } else if (this.scope) {
        event.preventDefault();
        this.clearScope();
      }
      return;
    }

    if (event.key === "Escape") {
      event.preventDefault();
      event.stopPropagation();
      if (this.subMenuStack.length > 0) {
        this.popSubMenu();
      } else {
        this.args.closeModal?.();
      }
    }
  }

  @action
  onSelectItem(item, event) {
    if (!item) {
      return;
    }

    if (hasPanel(item)) {
      event?.preventDefault?.();
      this.#cancelAsyncSearch();
      const panelQuery = item.panel.query ?? this.query.trim();
      this.activePanel = {
        id: item.id,
        label: item.panel.label || item.label,
        component: item.panel.component,
        query: panelQuery,
        placeholder: item.panel.placeholder || null,
        previousQuery: this.query,
        submitCount: 0,
      };
      this.query = panelQuery;
      this.#focusInput();
      return;
    }

    if (hasSubmenu(item)) {
      event?.preventDefault?.();
      this.subMenuStack = [
        ...this.subMenuStack,
        {
          id: item.id,
          label: item.label,
          children: item.children || null,
          getChildren: item.getChildren || null,
          placeholder: item.submenuPlaceholder || null,
        },
      ];
      this.clearQuery();
      return;
    }

    const newTab = Boolean(
      item.url && (event?.metaKey || event?.ctrlKey) && event.type === "keydown"
    );

    if (
      event?.type === "click" &&
      item.url &&
      (event.metaKey || event.ctrlKey || event.shiftKey || event.button === 1)
    ) {
      recordSelection(item, this.keyValueStore, this.context?.currentUser);
      this.args.closeModal?.();
      return;
    }

    event?.preventDefault?.();
    executeItem(item, {
      owner: getOwner(this),
      context: this.context,
      newTab,
      onClose: this.args.closeModal,
    });
  }

  @action
  onPointerEnter(event) {
    if (
      event.pointerType === "touch" ||
      !Number.isFinite(event.clientX) ||
      !Number.isFinite(event.clientY)
    ) {
      return;
    }

    this.#lastPointerPosition = { x: event.clientX, y: event.clientY };
  }

  @action
  onPointerLeave(event) {
    if (event.pointerType === "touch") {
      return;
    }

    this.#lastPointerPosition = null;
  }

  @action
  onPointerMove(event) {
    if (
      event.pointerType === "touch" ||
      !Number.isFinite(event.clientX) ||
      !Number.isFinite(event.clientY)
    ) {
      return;
    }

    const last = this.#lastPointerPosition;
    if (!last) {
      this.#lastPointerPosition = { x: event.clientX, y: event.clientY };
      return;
    }

    if (
      Math.abs(event.clientX - last.x) < 1 &&
      Math.abs(event.clientY - last.y) < 1
    ) {
      return;
    }

    this.#lastPointerPosition = { x: event.clientX, y: event.clientY };

    const target =
      event.target instanceof Element
        ? event.target
        : event.target?.parentElement;
    if (!target?.closest(".command-center__results")) {
      return;
    }

    if (!this.activeSubMenu && this.query.trim()) {
      this.#lockOrder({ userInitiated: true });
    }

    const itemElement = target.closest(
      ".command-center__item[data-flat-index]"
    );
    if (!itemElement) {
      return;
    }

    const index = Number(itemElement.dataset.flatIndex);
    if (
      !Number.isInteger(index) ||
      index < 0 ||
      index >= this.flatItems.length
    ) {
      return;
    }

    const itemId = this.flatItems[index]?.id || null;
    if (this.activeIndex !== index || this.#selectedItemId !== itemId) {
      this.activeIndex = index;
      this.#selectedItemId = itemId;
    }
  }

  @action
  clearScope() {
    this.scope = null;
    this.#asyncItemsByProvider.clear();
    this.asyncItems = [];
    this.activeIndex = 0;
    this.#selectedItemId = null;
    this.#resetOrderLock();

    if (this.query.trim()) {
      this.#scheduleAsyncSearch();
    } else {
      this.#cancelAsyncSearch();
    }

    this.#focusInput();
  }

  @action
  closePanel() {
    if (!this.activePanel) {
      return;
    }

    const previousQuery = this.activePanel.previousQuery ?? "";
    this.activePanel = null;
    this.query = previousQuery;
    this.activeIndex = 0;
    this.#selectedItemId = null;
    this.#resetOrderLock();

    if (
      !this.asyncItems.length &&
      (this.query.trim() || this.scope === "admin")
    ) {
      this.#runAsyncSearch();
    }

    this.#focusInput();
  }

  @action
  popSubMenu() {
    this.subMenuStack = this.subMenuStack.slice(0, -1);
    this.clearQuery();
  }

  @action
  clearQuery() {
    if (this.activePanel) {
      this.query = "";
      this.#focusInput();
      return;
    }

    this.query = "";
    this.#asyncItemsByProvider.clear();
    this.asyncItems = [];
    this.subMenuItems = [];
    this.activeIndex = 0;
    this.#selectedItemId = null;
    this.#cancelAsyncSearch();
    this.#resetOrderLock();

    if (this.isDynamicSubMenu) {
      this.#runSubMenuSearch();
    } else if (this.scope === "admin" && !this.activeSubMenu) {
      this.#runAsyncSearch();
    }

    this.#focusInput();
  }

  @action
  showCreateAccount() {
    this.args.closeModal?.();
    getOwner(this).lookup("route:application")?.send("showCreateAccount");
  }

  @action
  showLogin() {
    this.args.closeModal?.();
    getOwner(this).lookup("route:application")?.send("showLogin");
  }

  #scheduleAsyncSearch() {
    this.#cancelAsyncSearch();
    this.isLoading = true;
    const delay = this.context?.currentUser
      ? ASYNC_DEBOUNCE_DELAY
      : ANON_ASYNC_DEBOUNCE_DELAY;
    this.#searchTimer = discourseDebounce(this, this.#runAsyncSearch, delay);
  }

  async #runAsyncSearch() {
    if (this.isDestroying) {
      return;
    }

    this.#searchAbortController?.abort();
    const controller = new AbortController();
    this.#searchAbortController = controller;
    this.#pendingSlowUpdates = [];
    this.isLoading = true;

    if (this.query.trim()) {
      this.#scheduleOrderLock();
    }

    let pendingFastIds = null;
    let lastMatchingProviderIds = null;

    const applyUpdate = ({ providerId, items, isSlow }) => {
      if (isSlow && this.flatItems.length > 0) {
        this.#lockOrder({ flushPendingSlow: false });
      }

      this.#asyncItemsByProvider.set(providerId, items);
      this.asyncItems = this.#flattenAsyncItems();

      if (this.#orderLocked) {
        this.#lockedLayout = this.#captureLockedLayout();
      }

      this.#preserveSelection();
    };

    try {
      await getAsyncItems({
        query: this.query,
        scope: this.scope,
        context: this.context,
        signal: controller.signal,
        onProviderUpdate: ({
          providerId,
          items,
          isSlow,
          matchingProviderIds,
          fastProviderIds,
        }) => {
          if (controller.signal.aborted || this.isDestroying) {
            return;
          }

          lastMatchingProviderIds = matchingProviderIds;
          if (!pendingFastIds) {
            pendingFastIds = new Set(fastProviderIds);
          }

          if (!isSlow) {
            pendingFastIds.delete(providerId);
          }

          if (isSlow && pendingFastIds.size > 0 && !this.#orderLocked) {
            this.#pendingSlowUpdates.push({ providerId, items, isSlow });
            return;
          }

          applyUpdate({ providerId, items, isSlow });

          if (
            pendingFastIds.size === 0 &&
            this.#pendingSlowUpdates.length > 0
          ) {
            const updates = this.#pendingSlowUpdates.splice(0);
            for (const update of updates) {
              applyUpdate(update);
            }
          }
        },
      });

      if (controller.signal.aborted || this.isDestroying) {
        return;
      }

      if (this.#pendingSlowUpdates.length > 0) {
        const updates = this.#pendingSlowUpdates.splice(0);
        for (const update of updates) {
          applyUpdate(update);
        }
      }

      if (lastMatchingProviderIds) {
        const activeIds = new Set(lastMatchingProviderIds);
        let removedStale = false;
        for (const providerId of this.#asyncItemsByProvider.keys()) {
          if (!activeIds.has(providerId)) {
            this.#asyncItemsByProvider.delete(providerId);
            removedStale = true;
          }
        }
        if (removedStale) {
          this.asyncItems = this.#flattenAsyncItems();
          if (this.#orderLocked) {
            this.#lockedLayout = this.#captureLockedLayout();
          }
          this.#preserveSelection();
        }
      }

      this.#cancelOrderLockTimer();

      if (this.#searchAbortController === controller) {
        this.isLoading = false;
      }
      this.#announceResults();
    } finally {
      if (this.#searchAbortController === controller) {
        this.isLoading = false;
      }
    }
  }

  #scheduleSubMenuSearch() {
    this.#cancelAsyncSearch();
    this.isLoading = true;
    this.#searchTimer = discourseDebounce(
      this,
      this.#runSubMenuSearch,
      ASYNC_DEBOUNCE_DELAY
    );
  }

  async #runSubMenuSearch() {
    const subMenu = this.activeSubMenu;
    if (this.isDestroying || !this.isDynamicSubMenu) {
      return;
    }

    this.#searchAbortController?.abort();
    const controller = new AbortController();
    this.#searchAbortController = controller;
    this.isLoading = true;

    try {
      const items = await getSubMenuItems(subMenu, {
        query: this.query,
        context: this.context,
        signal: controller.signal,
      });

      if (
        controller.signal.aborted ||
        this.isDestroying ||
        this.activeSubMenu !== subMenu
      ) {
        return;
      }

      this.subMenuItems = items;
      this.#preserveSelection();
      this.#announceResults();
    } finally {
      if (this.#searchAbortController === controller) {
        this.isLoading = false;
      }
    }
  }

  #captureLockedLayout({ includeLowPriority = false } = {}) {
    const previouslyLocked = new Set(this.#lockedLayout?.groupOrder || []);
    const groups = this.groupedResults;
    const groupOrder = [];
    const itemOrderByGroup = new Map();

    for (const group of groups) {
      if (group.key === "search") {
        continue;
      }

      const isLowPriority =
        group.items.length > 0 &&
        group.items.every((item) => Boolean(item.lowPriority));
      if (
        isLowPriority &&
        !includeLowPriority &&
        !previouslyLocked.has(group.key)
      ) {
        continue;
      }

      groupOrder.push(group.key);
      const itemMap = new Map();
      group.items.forEach((item, index) => {
        itemMap.set(item.id, index);
      });
      itemOrderByGroup.set(group.key, itemMap);
    }

    return { groupOrder, itemOrderByGroup };
  }

  #cancelOrderLockTimer() {
    if (this.#orderLockTimer) {
      cancel(this.#orderLockTimer);
      this.#orderLockTimer = null;
    }
  }

  #flattenAsyncItems() {
    const items = [];
    for (const providerItems of this.#asyncItemsByProvider.values()) {
      items.push(...providerItems);
    }
    return items;
  }

  #lockOrder({ flushPendingSlow = true, userInitiated = false } = {}) {
    this.#cancelOrderLockTimer();

    const needsLockCapture =
      !this.#orderLocked ||
      (userInitiated &&
        this.groupedResults.some(
          (group) =>
            group.key !== "search" &&
            !this.#lockedLayout?.groupOrder.includes(group.key)
        ));

    if (needsLockCapture && this.flatItems.length > 0) {
      const layout = this.#captureLockedLayout({
        includeLowPriority: userInitiated,
      });

      if (layout.groupOrder.length > 0) {
        this.#orderLocked = true;
        this.#lockedLayout = layout;

        if (!this.#selectedItemId && this.activeItem?.id) {
          this.#selectedItemId = this.activeItem.id;
        }
      }
    }

    if (flushPendingSlow && this.#pendingSlowUpdates.length > 0) {
      const updates = this.#pendingSlowUpdates.splice(0);
      for (const update of updates) {
        if (!this.#orderLocked && this.flatItems.length > 0) {
          const layout = this.#captureLockedLayout();
          if (layout.groupOrder.length > 0) {
            this.#orderLocked = true;
            this.#lockedLayout = layout;
          }
        }
        this.#asyncItemsByProvider.set(update.providerId, update.items);
      }
      this.asyncItems = this.#flattenAsyncItems();
      if (this.#orderLocked) {
        this.#lockedLayout = this.#captureLockedLayout();
      }
      this.#preserveSelection();
    }
  }

  #preserveSelection() {
    if (this.#selectedItemId) {
      const preservedIndex = this.flatItems.findIndex(
        (item) => item.id === this.#selectedItemId
      );
      if (preservedIndex !== -1) {
        this.activeIndex = preservedIndex;
      } else {
        this.activeIndex = 0;
        this.#selectedItemId = null;
      }
    } else {
      this.activeIndex = 0;
    }
  }

  #resetOrderLock() {
    this.#cancelOrderLockTimer();
    this.#orderLocked = false;
    this.#lockedLayout = null;
  }

  #scheduleOrderLock() {
    this.#cancelOrderLockTimer();
    this.#orderLockTimer = discourseLater(
      this,
      this.#lockOrder,
      ORDER_LOCK_DELAY
    );
  }

  #handleEscapeBeforeClose() {
    if (this.activePanel) {
      this.closePanel();
      return false;
    }

    if (this.subMenuStack.length > 0) {
      this.popSubMenu();
      return false;
    }

    return true;
  }

  #cancelAsyncSearch() {
    this.#cancelOrderLockTimer();
    this.#pendingSlowUpdates = [];
    if (this.#searchTimer) {
      cancel(this.#searchTimer);
      this.#searchTimer = null;
    }
    this.#searchAbortController?.abort();
    this.#searchAbortController = null;
    this.isLoading = false;
  }

  #announceResults() {
    if (!this.query.trim()) {
      return;
    }

    const count = this.flatItems.length;
    if (count > 0) {
      this.a11y.announce(
        i18n("command_center.results_count", { count }),
        "polite"
      );
    } else if (!this.isLoading) {
      this.a11y.announce(this.emptyMessage, "polite");
    }
  }

  #scrollActiveItemIntoView() {
    next(() => {
      if (this.isDestroying) {
        return;
      }

      const id = this.activeOptionId;
      if (id) {
        document.getElementById(id)?.scrollIntoView?.({ block: "nearest" });
      }
    });
  }

  #focusInput() {
    next(() => {
      if (this.isDestroying) {
        return;
      }

      document.querySelector(".command-center__input")?.focus();
    });
  }

  <template>
    <div
      class="command-center"
      ...attributes
      {{on "pointerenter" this.onPointerEnter}}
      {{on "pointerleave" this.onPointerLeave}}
      {{on "pointermove" this.onPointerMove}}
    >
      <div class="command-center__input-row">
        <div class="command-center__input-group">
          {{dIcon "magnifying-glass" class="command-center__input-icon"}}

          {{#if this.activePanel}}
            <span class="command-center__scope">
              <DButton
                class="btn-transparent command-center__scope-back"
                @action={{this.closePanel}}
                @icon="chevron-left"
                @title="command_center.back_to_parent"
              />
              <span class="command-center__scope-label">
                {{dReplaceEmoji this.activePanel.label}}
              </span>
            </span>
          {{else if this.activeSubMenu}}
            <span class="command-center__scope">
              <DButton
                class="btn-transparent command-center__scope-back"
                @action={{this.popSubMenu}}
                @icon="chevron-left"
                @title="command_center.back_to_parent"
              />
              <span class="command-center__scope-label">
                {{dReplaceEmoji this.activeSubMenu.label}}
              </span>
            </span>
          {{else if this.scopeLabel}}
            <span class="command-center__scope">
              <span class="command-center__scope-label">
                {{this.scopeLabel}}
              </span>
              <DButton
                class="btn-transparent command-center__scope-clear"
                @action={{this.clearScope}}
                @icon="xmark"
                @title="command_center.clear_scope"
              />
            </span>
          {{/if}}

          <input
            aria-activedescendant={{this.activeOptionId}}
            aria-autocomplete="list"
            aria-controls={{unless this.activePanel "command-center-listbox"}}
            aria-expanded={{if this.activePanel "false" "true"}}
            aria-label={{this.placeholderText}}
            class="command-center__input"
            placeholder={{this.placeholderText}}
            role="combobox"
            type="text"
            value={{this.query}}
            {{dAutoFocus}}
            {{on "input" this.onInput}}
            {{on "keydown" this.onKeyDown}}
          />

          {{#if this.query}}
            <DButton
              class="btn-transparent command-center__clear"
              @action={{this.clearQuery}}
              @icon="xmark"
              @title="command_center.clear_input"
            />
          {{/if}}
        </div>

        {{#if @closeModal}}
          <DButton
            class="btn-transparent command-center__close"
            @action={{@closeModal}}
            @label="cancel"
          />
        {{/if}}
      </div>

      {{#if this.activePanel}}
        <div class="command-center__panel">
          <this.activePanel.component
            @closeModal={{@closeModal}}
            @context={{this.context}}
            @onBack={{this.closePanel}}
            @query={{this.activePanel.query}}
            @submitCount={{this.activePanel.submitCount}}
          />
        </div>
      {{else}}
        <div
          aria-label={{i18n "command_center.modal_title"}}
          class="command-center__results"
          id="command-center-listbox"
          role="listbox"
        >
          {{#if (and this.isLoading (not this.hasResults))}}
            <DConditionalLoadingSpinner @condition={{true}} />
          {{else if this.hasResults}}
            {{#each this.groupedResults key="key" as |group|}}
              <div
                aria-label={{group.label}}
                class="command-center__group"
                data-group={{group.key}}
                role="group"
              >
                <div class="command-center__group-label">{{group.label}}</div>
                {{! eslint-disable ember/template-require-context-role }}
                {{#each group.items key="id" as |item|}}
                  {{#if item.url}}
                    <a
                      aria-selected={{if
                        (eq item.flatIndex this.clampedActiveIndex)
                        "true"
                        "false"
                      }}
                      class={{dConcatClass
                        "command-center__item"
                        (if
                          (eq item.flatIndex this.clampedActiveIndex)
                          "is-selected"
                        )
                      }}
                      data-command-id={{item.id}}
                      data-flat-index={{item.flatIndex}}
                      href={{item.url}}
                      id="command-center-option-{{item.flatIndex}}"
                      role="option"
                      tabindex="-1"
                      {{on "click" (fn this.onSelectItem item)}}
                    >
                      <CommandCenterItemBody
                        @item={{item}}
                        @taggingEnabled={{this.siteSettings.tagging_enabled}}
                      />
                    </a>
                  {{else}}
                    <button
                      aria-selected={{if
                        (eq item.flatIndex this.clampedActiveIndex)
                        "true"
                        "false"
                      }}
                      class={{dConcatClass
                        "command-center__item"
                        (if
                          (eq item.flatIndex this.clampedActiveIndex)
                          "is-selected"
                        )
                      }}
                      data-command-id={{item.id}}
                      data-flat-index={{item.flatIndex}}
                      id="command-center-option-{{item.flatIndex}}"
                      role="option"
                      tabindex="-1"
                      type="button"
                      {{on "click" (fn this.onSelectItem item)}}
                    >
                      <CommandCenterItemBody
                        @item={{item}}
                        @taggingEnabled={{this.siteSettings.tagging_enabled}}
                      />
                    </button>
                  {{/if}}
                {{/each}}
                {{! eslint-enable ember/template-require-context-role }}
              </div>
            {{/each}}
          {{else}}
            <p class="command-center__empty">{{this.emptyMessage}}</p>
          {{/if}}
        </div>
      {{/if}}

      {{#if this.showAnonCta}}
        <div class="command-center__anon-cta">
          <p class="command-center__anon-cta-text">{{this.anonCtaMessage}}</p>
          <div class="command-center__anon-cta-actions">
            {{#if this.canSignUp}}
              <DButton
                class="btn-primary btn-small command-center__anon-signup"
                @action={{this.showCreateAccount}}
                @label="sign_up"
              />
              <DButton
                class="btn-flat btn-small command-center__anon-login"
                @action={{this.showLogin}}
                @label="log_in"
              />
            {{else}}
              <DButton
                class="btn-primary btn-small command-center__anon-login"
                @action={{this.showLogin}}
                @label="log_in"
              />
            {{/if}}
          </div>
        </div>
      {{/if}}
    </div>
  </template>
}
