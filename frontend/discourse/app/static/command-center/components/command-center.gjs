import Component from "@glimmer/component";
import { cached, tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { getOwner } from "@ember/owner";
import { cancel, next } from "@ember/runloop";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import categoryColorVariable from "discourse/helpers/category-color-variable";
import discourseDebounce from "discourse/lib/debounce";
import { INPUT_DELAY } from "discourse/lib/environment";
import {
  buildContext,
  executeItem,
  getAsyncItems,
  getSyncItems,
  groupItems,
  recordSelection,
} from "discourse/static/command-center/engine";
import {
  highlightSegments,
  scoreCommandItem,
} from "discourse/static/command-center/fuzzy-match";
import { sanitizeHexColor } from "discourse/static/command-center/url-utils";
import DButton from "discourse/ui-kit/d-button";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DShortcut from "discourse/ui-kit/d-shortcut";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import dReplaceEmoji from "discourse/ui-kit/helpers/d-replace-emoji";
import dAutoFocus from "discourse/ui-kit/modifiers/d-auto-focus";
import { i18n } from "discourse-i18n";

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
      {{~#each @item.labelSegments as |segment|~}}
        {{~#if segment.match~}}
          <mark class="command-center__highlight">{{segment.text}}</mark>
        {{~else~}}
          {{segment.text}}
        {{~/if~}}
      {{~/each~}}
    </span>
    {{#if @item.subtitle}}
      <span class="command-center__item-subtitle">
        {{@item.subtitle}}
      </span>
    {{/if}}
  </span>
  <span class="command-center__item-meta">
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
    {{#if @item.children.length}}
      {{dIcon "chevron-right" class="command-center__item-arrow"}}
    {{/if}}
  </span>
</template>;

export default class CommandCenter extends Component {
  @service a11y;
  @service keyValueStore;

  @tracked query = this.args.initialQuery ?? "";
  @tracked scope = this.args.initialScope ?? null;
  @tracked subMenuStack = [];
  @tracked activeIndex = 0;
  @tracked asyncItems = [];
  @tracked isLoading = false;

  context;
  #searchAbortController = null;
  #searchTimer = null;
  #selectedItemId = null;

  constructor() {
    super(...arguments);
    this.context = buildContext(getOwner(this));
    this.args.registerBeforeClose?.(() => this.#handleEscapeBeforeClose());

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
    if (this.activeSubMenu) {
      return i18n("command_center.placeholder_submenu", {
        title: this.activeSubMenu.label,
      });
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

  @cached
  get syncItems() {
    if (this.activeSubMenu) {
      const trimmed = this.query.trim();
      const children = this.activeSubMenu.children || [];

      if (!trimmed) {
        return children.map((child) => ({
          ...child,
          group: "actions",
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
          group: "actions",
          score: match.score,
          labelSegments: highlightSegments(child.label, match.labelRanges),
        });
      }

      matched.sort((a, b) => b.score - a.score);
      return matched;
    }

    return getSyncItems({
      query: this.query,
      scope: this.scope,
      context: this.context,
    });
  }

  @cached
  get displayData() {
    const combined = this.activeSubMenu
      ? this.syncItems
      : [...this.syncItems, ...this.asyncItems];

    const groups = groupItems(combined, { isAdmin: this.context.isAdmin });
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
    return this.activeItem
      ? `command-center-option-${this.activeItem.flatIndex}`
      : undefined;
  }

  get hasResults() {
    return this.flatItems.length > 0;
  }

  get emptyMessage() {
    const trimmed = this.query.trim();
    if (trimmed) {
      return i18n("command_center.no_results", { query: trimmed });
    }
    return i18n("command_center.no_items");
  }

  @action
  onInput(event) {
    this.query = event.target.value;
    this.asyncItems = [];
    this.activeIndex = 0;
    this.#selectedItemId = null;

    if (this.activeSubMenu) {
      this.#announceResults();
      return;
    }

    if (!this.query.trim() && this.scope !== "admin") {
      this.#cancelAsyncSearch();
      return;
    }

    this.#scheduleAsyncSearch();
  }

  @action
  onKeyDown(event) {
    if (event.isComposing || event.keyCode === 229) {
      return;
    }

    const items = this.flatItems;

    if (event.key === "ArrowDown") {
      event.preventDefault();
      event.stopPropagation();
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

    if (item.children?.length) {
      event?.preventDefault?.();
      this.#cancelAsyncSearch();
      this.subMenuStack = [
        ...this.subMenuStack,
        { id: item.id, label: item.label, children: item.children },
      ];
      this.query = "";
      this.asyncItems = [];
      this.activeIndex = 0;
      this.#selectedItemId = null;
      this.#focusInput();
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
  onHoverItem(index) {
    this.activeIndex = index;
    this.#selectedItemId = this.flatItems[index]?.id || null;
  }

  @action
  clearScope() {
    this.scope = null;
    this.asyncItems = [];
    this.activeIndex = 0;
    this.#selectedItemId = null;

    if (this.query.trim()) {
      this.#scheduleAsyncSearch();
    } else {
      this.#cancelAsyncSearch();
    }

    this.#focusInput();
  }

  @action
  popSubMenu() {
    this.#cancelAsyncSearch();
    this.subMenuStack = this.subMenuStack.slice(0, -1);
    this.query = "";
    this.asyncItems = [];
    this.activeIndex = 0;
    this.#selectedItemId = null;

    if (this.scope === "admin" && !this.activeSubMenu) {
      this.#runAsyncSearch();
    }

    this.#focusInput();
  }

  @action
  clearQuery() {
    this.query = "";
    this.asyncItems = [];
    this.activeIndex = 0;
    this.#selectedItemId = null;
    this.#cancelAsyncSearch();

    if (this.scope === "admin" && !this.activeSubMenu) {
      this.#runAsyncSearch();
    }

    this.#focusInput();
  }

  #scheduleAsyncSearch() {
    this.#cancelAsyncSearch();
    this.isLoading = true;
    this.#searchTimer = discourseDebounce(
      this,
      this.#runAsyncSearch,
      INPUT_DELAY
    );
  }

  async #runAsyncSearch() {
    if (this.isDestroying) {
      return;
    }

    this.#searchAbortController?.abort();
    const controller = new AbortController();
    this.#searchAbortController = controller;
    this.isLoading = true;

    try {
      const results = await getAsyncItems({
        query: this.query,
        scope: this.scope,
        context: this.context,
        signal: controller.signal,
      });

      if (controller.signal.aborted || this.isDestroying) {
        return;
      }

      this.asyncItems = results;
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

  #handleEscapeBeforeClose() {
    if (this.subMenuStack.length > 0) {
      this.popSubMenu();
      return false;
    }

    return true;
  }

  #cancelAsyncSearch() {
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
    <div class="command-center" ...attributes>
      <div class="command-center__input-row">
        <div class="command-center__input-group">
          {{dIcon "magnifying-glass" class="command-center__input-icon"}}

          {{#if this.activeSubMenu}}
            <span class="command-center__scope">
              <DButton
                class="btn-transparent command-center__scope-back"
                @action={{this.popSubMenu}}
                @icon="chevron-left"
                @title="command_center.back_to_parent"
              />
              <span class="command-center__scope-label">
                {{this.activeSubMenu.label}}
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
            aria-controls="command-center-listbox"
            aria-expanded="true"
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
      </div>

      <div
        aria-label={{i18n "command_center.modal_title"}}
        class="command-center__results"
        id="command-center-listbox"
        role="listbox"
      >
        {{#if (and this.isLoading (not this.hasResults))}}
          <DConditionalLoadingSpinner @condition={{true}} />
        {{else if this.hasResults}}
          {{#each this.groupedResults as |group|}}
            <div
              aria-label={{group.label}}
              class="command-center__group"
              data-group={{group.key}}
              role="group"
            >
              <div class="command-center__group-label">{{group.label}}</div>
              {{! eslint-disable ember/template-require-context-role }}
              {{#each group.items as |item|}}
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
                    href={{item.url}}
                    id="command-center-option-{{item.flatIndex}}"
                    role="option"
                    tabindex="-1"
                    {{on "click" (fn this.onSelectItem item)}}
                    {{on "mouseenter" (fn this.onHoverItem item.flatIndex)}}
                  >
                    <CommandCenterItemBody @item={{item}} />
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
                    id="command-center-option-{{item.flatIndex}}"
                    role="option"
                    tabindex="-1"
                    type="button"
                    {{on "click" (fn this.onSelectItem item)}}
                    {{on "mouseenter" (fn this.onHoverItem item.flatIndex)}}
                  >
                    <CommandCenterItemBody @item={{item}} />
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
    </div>
  </template>
}
