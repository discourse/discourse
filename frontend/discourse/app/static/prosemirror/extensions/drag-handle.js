import { cancel } from "@ember/runloop";
import { closeHistory } from "prosemirror-history";
import { NodeSelection, Selection, TextSelection } from "prosemirror-state";
import NodeMenu from "discourse/components/composer/node-menu";
import { nodeActionsFor } from "discourse/lib/composer/rich-editor-extensions";
import { iconElement } from "discourse/lib/icon-library";
import discourseLater from "discourse/lib/later";
import { registerPointerDrag } from "discourse/ui-kit/modifiers/d-pointer-drag";
import { i18n } from "discourse-i18n";
import dragAutoscroll from "../lib/drag-autoscroll.js";

const MENU_IDENTIFIER = "composer-node-menu";

const DESKTOP_HANDLE_OFFSET_REM = 0.5;
const DESKTOP_HANDLE_GAP = 4;
const DRAG_THRESHOLD = 4;
const RETARGET_DELAY = 40;
const SCROLL_SETTLE_DELAY = 100;
const TOUCH_HANDLE_GAP = 6;

let handleSequence = 0;

// macOS has neither a ContextMenu key nor F-keys that reach the page by
// default, so Alt+Enter carries the same meaning there. An iPad keyboard
// reports neither Command nor Control, so the composer submits on Alt+Enter
// and this cannot have it.
function opensMenu(event, { isIpadOS }) {
  return (
    event.key === "ContextMenu" ||
    (event.key === "F10" && event.shiftKey) ||
    (event.key === "Enter" &&
      event.altKey &&
      !event.ctrlKey &&
      !event.metaKey &&
      !isIpadOS)
  );
}

/**
 * A grip beside the block under the pointer, for dragging that block elsewhere
 * or opening the actions registered for it.
 *
 * The handle lives outside the editable element, so it captures the pointer and
 * moves the selected block directly when the pointer is released.
 *
 * It stays beside the last block the pointer rested on rather than coming and
 * going with every movement: it changes block only once the pointer has settled
 * on another, steps aside while the document is being typed into or scrolled,
 * and follows the indentation of nested items.
 */
class DragHandleView {
  #view;
  #pluginParams;
  #touchFirst;
  #focusObserver;
  #shortcuts;
  #previousAriaKeyShortcuts;
  #pointerTarget = null;
  #pendingTarget = null;
  #retargetTimer = null;
  #pointerAt = null;
  #quiet = false;
  #quietAt = null;
  #scrolling = false;
  #scrollTimer = null;
  #applying = false;
  #placedDom = null;
  #caretTarget = null;
  #target = null;
  #preview;
  #previousSelection;
  #menu = null;
  #openingMenu = false;
  #dragOffsetY = null;
  #dragTarget = null;
  #dragAutoscroll = null;
  #lastDragEvent = null;
  #dropIndicator;
  #dragEndedAt = null;
  #cleanupPointerDrag;
  #destroyed = false;

  // Also what leaving the editor does: a block the pointer only passed over on
  // its way out is not one it rested on.
  #cancelRetarget = () => {
    if (this.#retargetTimer) {
      cancel(this.#retargetTimer);
      this.#retargetTimer = null;
    }
    this.#pendingTarget = null;
  };

  // Touch has no pointer to move, so tapping into the editor is what brings the
  // handle back after an edit.
  #onFocus = () => {
    if (this.#touchFirst) {
      this.#cancelRetarget();
      this.#pointerTarget = null;
      this.syncCaret();
    } else {
      this.#render();
    }
  };

  #releaseFocus = (event) => {
    if (event.relatedTarget === this.handle) {
      return;
    }

    this.#render();
  };

  #track = (event) => {
    if (
      event.pointerType === "touch" ||
      event.target.closest(".ProseMirror") !== this.#view.dom ||
      !this.#view.editable ||
      this.#menu?.expanded
    ) {
      return;
    }

    const at = { x: event.clientX, y: event.clientY };
    if (this.#quiet) {
      // Content shifting under a pointer at rest is reported as a move too.
      if (at.x === this.#quietAt?.x && at.y === this.#quietAt?.y) {
        return;
      }
      this.#quiet = false;
      this.#pointerTarget = null;
    }
    this.#pointerAt = at;

    if (this.#pointerInTargetCorridor(event)) {
      this.#cancelRetarget();
      return;
    }

    let candidate = this.#blockAt(event);
    // Crossing a child on the way back to the grip should not narrow an
    // explicit selection. Clicking into the text restores item targeting.
    if (
      candidate &&
      this.#view.state.selection instanceof NodeSelection &&
      this.#caretTarget?.dom.contains(candidate.dom)
    ) {
      candidate = this.#caretTarget;
    }
    if (!candidate || candidate.dom === this.#pointerTarget?.dom) {
      this.#cancelRetarget();
      return;
    }
    if (this.#retargetTimer && candidate.dom === this.#pendingTarget?.dom) {
      return;
    }

    this.#cancelRetarget();
    this.#pendingTarget = candidate;
    this.#retargetTimer = discourseLater(() => {
      this.#retargetTimer = null;
      this.#pointerTarget = this.#pendingTarget;
      this.#pendingTarget = null;
      this.#render();
    }, RETARGET_DELAY);
  };

  #onViewportChange = () => {
    if (this.#dragTarget && this.#lastDragEvent) {
      this.#placeDraggedHandle(this.#lastDragEvent);
      this.#showDropIndicator(this.#lastDragEvent);
      return;
    }

    // Chasing a scrolling block would trail it by a frame, so the handle steps
    // aside and comes back once the scroll has settled.
    this.#cancelRetarget();
    this.#hideDropIndicator();
    this.#scrolling = true;
    if (this.#scrollTimer) {
      cancel(this.#scrollTimer);
    }
    this.#scrollTimer = discourseLater(() => {
      this.#scrollTimer = null;
      this.#scrolling = false;
      this.#render();
    }, SCROLL_SETTLE_DELAY);
    this.#render();
  };

  #render = () => {
    if (
      this.#destroyed ||
      this.#dragTarget ||
      this.#openingMenu ||
      this.#menu?.expanded
    ) {
      return;
    }

    const target =
      this.#view.editable && !this.#quiet && !this.#scrolling
        ? this.#resolve(
            this.#pointerTarget ??
              (this.#touchFirst || this.handle.matches(":focus")
                ? this.#caretTarget
                : null)
          )
        : null;

    this.#target = target;

    if (!target) {
      this.#hideHandle();
      return;
    }

    this.handle.tabIndex = this.#touchFirst ? 0 : -1;
    this.handle.setAttribute("aria-hidden", "false");
    this.#place(target);
  };

  #cancelOnEscape = (event) => {
    if (event.key === "Escape") {
      event.preventDefault();
      event.stopPropagation();
      this.#finishDrag();
    }
  };

  #onDragStart = (event) => {
    if (!this.#view.editable || !this.#target) {
      return false;
    }

    this.#dragEndedAt = null;
    this.#cancelRetarget();
    const bounds = this.handle.getBoundingClientRect();
    this.#dragTarget = this.#target;
    this.#dragOffsetY = event.clientY - bounds.top;
  };

  #onDrag = (event) => {
    if (this.#dragOffsetY === null || !this.#dragTarget) {
      return;
    }

    if (!this.handle.classList.contains("is-dragging")) {
      const source = this.#select(this.#dragTarget);
      if (!source) {
        this.#finishDrag();
        return;
      }
      this.#preview = document.createElement("div");
      this.#preview.className = "composer-drag-handle__preview";
      this.#preview.setAttribute("aria-hidden", "true");
      this.#preview.dir = "auto";
      this.#preview.textContent =
        source.node
          .textBetween(
            0,
            source.node.content.size,
            " ",
            (leaf) => leaf.attrs.alt || ""
          )
          .trim()
          .slice(0, 160) || i18n("composer.node.preview");
      this.handle.after(this.#preview);
      window.addEventListener("keydown", this.#cancelOnEscape, true);
      this.#view.dom.classList.add("is-dragging-block");
      this.handle.classList.add("is-dragging", "--visible");
      this.#dragAutoscroll = dragAutoscroll(this.#view.dom, "Y", () => {
        if (this.#lastDragEvent) {
          this.#placeDraggedHandle(this.#lastDragEvent);
          this.#showDropIndicator(this.#lastDragEvent);
        }
      });
    }

    this.#lastDragEvent = event;
    this.#placeDraggedHandle(event);
    this.#showDropIndicator(event);
    this.#dragAutoscroll?.update(event);
  };

  #onDragEnd = (event, info) => {
    try {
      if (info.moved) {
        this.#moveTo(this.#dropAt(event));
        this.#dragEndedAt = event.timeStamp;
      }
    } finally {
      this.#finishDrag();
    }
  };

  #onDragCancel = () => {
    this.#finishDrag();
  };

  #onClick = async (event) => {
    if (
      event.detail > 0 &&
      this.#dragEndedAt !== null &&
      event.timeStamp - this.#dragEndedAt < 500
    ) {
      this.#dragEndedAt = null;
      return;
    }

    this.#dragEndedAt = null;
    await this.openMenu();
  };

  constructor(view, pluginParams) {
    this.#view = view;
    this.#pluginParams = pluginParams;

    const { capabilities } = this.#pluginParams.getContext();
    this.#touchFirst = capabilities.touchFirst;
    this.#shortcuts = capabilities.isIpadOS
      ? ["Shift+F10"]
      : ["Alt+Enter", "Shift+F10"];
    this.#previousAriaKeyShortcuts = view.dom.getAttribute("aria-keyshortcuts");

    const editorShortcuts = new Set(
      (this.#previousAriaKeyShortcuts ?? "").split(/\s+/).filter(Boolean)
    );
    this.#shortcuts.forEach((shortcut) => editorShortcuts.add(shortcut));
    view.dom.setAttribute("aria-keyshortcuts", [...editorShortcuts].join(" "));

    this.handle = document.createElement("button");
    this.handle.type = "button";
    this.handle.className = "composer-drag-handle";
    this.handle.tabIndex = -1;
    this.handle.setAttribute("aria-label", i18n("composer.node.handle"));
    this.handle.setAttribute("aria-keyshortcuts", this.#shortcuts.join(" "));
    this.handle.setAttribute("aria-expanded", "false");
    this.handle.setAttribute("aria-hidden", "true");
    this.handle.id = `${MENU_IDENTIFIER}-trigger-${++handleSequence}`;
    this.handle.classList.toggle("--touch", this.#touchFirst);
    this.handle.appendChild(iconElement("grip-vertical"));

    if (this.#touchFirst) {
      view.dom.classList.add("has-touch-drag-handle");
      if (capabilities.isIOS) {
        // focusOffScreen temporarily translates the editor out of its
        // scrollport. Reposition when it returns, even without a second tap.
        this.#focusObserver = new MutationObserver(this.#render);
        this.#focusObserver.observe(view.dom, { attributeFilter: ["style"] });
      }
      // A tap at the current caret fires neither focus nor a selection change.
      view.dom.addEventListener("click", this.#onFocus);
    }

    this.#dropIndicator = document.createElement("div");
    this.#dropIndicator.className = "composer-drag-handle__drop-indicator";
    this.#dropIndicator.setAttribute("aria-hidden", "true");

    this.handle.addEventListener("click", this.#onClick);
    this.#cleanupPointerDrag = registerPointerDrag(this.handle, () => ({
      onDragStart: this.#onDragStart,
      onDrag: this.#onDrag,
      onDragEnd: this.#onDragEnd,
      onDragCancel: this.#onDragCancel,
      threshold: DRAG_THRESHOLD,
    }));

    // One level above the scrollport: that clips horizontally, and the handle
    // floats past the editor's edge. Positioned within whatever contains it
    // rather than the viewport, so a transformed ancestor cannot displace it.
    const host =
      view.dom.parentElement?.parentElement ?? view.dom.parentElement;
    host?.append(this.handle, this.#dropIndicator);
    view.dom.addEventListener("pointermove", this.#track);
    view.dom.addEventListener("pointerleave", this.#cancelRetarget);
    view.dom.addEventListener("blur", this.#releaseFocus);
    view.dom.addEventListener("focus", this.#onFocus);
    this.handle.addEventListener("blur", this.#render);
    this.handle.addEventListener("pointerenter", this.#cancelRetarget);
    window.addEventListener("scroll", this.#onViewportChange, {
      capture: true,
      passive: true,
    });
    window.addEventListener("resize", this.#onViewportChange, {
      passive: true,
    });
  }

  async openMenu({ fromCaret = false } = {}) {
    if (this.#destroyed || !this.#view.editable || this.#openingMenu) {
      return;
    }

    this.#openingMenu = true;

    try {
      if (fromCaret || !this.#target) {
        this.#target = this.#resolve(this.#caretTarget);
        if (this.#target) {
          this.#place(this.#target);
        }
      }

      const target = this.#select();
      if (!target) {
        return;
      }

      const menuDoc = this.#view.state.doc;
      const items = nodeActionsFor(
        target.node.type.name,
        {
          node: target.node,
          pos: target.pos,
          view: this.#view,
          pluginParams: this.#pluginParams,
        },
        this.#pluginParams.extensions
      );

      if (!items.length) {
        this.#view.focus();
        return;
      }

      const parents = this.#parentActions(target);
      if (parents.length) {
        items.unshift(...parents, { divider: true });
      }

      const context = this.#pluginParams.getContext();
      let closed = false;
      const rtl = getComputedStyle(this.#view.dom).direction === "rtl";
      const menu = await context.menu.show(this.handle, {
        identifier: MENU_IDENTIFIER,
        component: NodeMenu,
        placement: rtl ? "right-start" : "left-start",
        fallbackPlacements: [
          "bottom-start",
          "top-start",
          rtl ? "left-start" : "right-start",
        ],
        constrainHeightToViewport: true,
        crossAxisShift: false,
        contentRole: "none",
        modalForMobile: true,
        autofocus: true,
        trapTab: true,
        // The command or onClose returns focus to the editor. Focusing the
        // handle in between would dismiss the keyboard a second time.
        focusTarget: () => null,
        onClose: () => {
          closed = true;
          if (!this.#destroyed) {
            this.handle.setAttribute("aria-expanded", "false");
            this.#menu = null;
            this.#endSelection();
            this.#view.focus();
            this.#render();
          }
        },
        data: {
          className: MENU_IDENTIFIER,
          showActiveIcon: true,
          items,
          run: (item) => {
            if (
              this.#destroyed ||
              !this.#view.editable ||
              this.#view.state.doc !== menuDoc
            ) {
              this.#menu?.close();
              return;
            }
            // Undo must restore the writer's selection, not the menu highlight.
            this.#endSelection();
            this.#menu?.close();
            this.#applying = true;
            try {
              if (item.action?.() === false) {
                return;
              }
            } finally {
              this.#applying = false;
            }
            if (this.#pointerTarget && this.#view.state.doc !== menuDoc) {
              this.#pointerTarget = this.#caretTarget;
            }
            if (item.announcement) {
              context.a11y.announce(item.announcement);
            }
          },
        },
      });

      if (
        this.#destroyed ||
        closed ||
        this.#view.state.doc !== menuDoc ||
        !this.#view.editable
      ) {
        menu?.destroy?.();
        return;
      }

      this.#menu = menu;

      this.handle.setAttribute(
        "aria-expanded",
        this.#menu?.expanded ? "true" : "false"
      );
    } finally {
      this.#openingMenu = false;
      if (!this.#menu?.expanded) {
        this.#endSelection();
      }
      if (!this.#destroyed) {
        this.#render();
      }
    }
  }

  /** The current block used by touch placement and keyboard commands. */
  syncCaret({ docChanged = false } = {}) {
    if (!this.#view.editable && this.#dragTarget) {
      this.#finishDrag();
    }
    if (!this.#view.editable || (docChanged && !this.#applying)) {
      // An open menu's items carry the positions the document had when it
      // opened, and an edit from elsewhere moves them: closing is the honest
      // answer. The handle itself stays out of the way of whoever is typing,
      // until the pointer moves again.
      if (this.#menu?.expanded) {
        this.#menu.close();
      }
      this.#cancelRetarget();
      this.#quiet = true;
      this.#quietAt = this.#pointerAt;
    } else if (!docChanged && this.#touchFirst) {
      // As does placing the caret.
      this.#quiet = false;
    }

    const { selection } = this.#view.state;
    if (!this.#view.editable) {
      this.#caretTarget = null;
    } else if (selection instanceof NodeSelection) {
      this.#caretTarget = this.#resolveAt(selection.from);
    } else {
      this.#caretTarget =
        selection.$from.depth !== 0
          ? this.#resolveBlockAt(selection.$from)
          : null;
    }
    this.#render();
  }

  destroy() {
    this.#destroyed = true;
    this.#cancelRetarget();
    if (this.#scrollTimer) {
      cancel(this.#scrollTimer);
    }
    this.#finishDrag();
    this.#cleanupPointerDrag();
    this.#focusObserver?.disconnect();
    this.#view.dom.classList.remove("has-touch-drag-handle");
    this.#view.dom.removeEventListener("click", this.#onFocus);
    this.#menu?.destroy?.();
    this.handle.remove();
    this.#dropIndicator.remove();
    this.handle.removeEventListener("click", this.#onClick);
    this.#view.dom.removeEventListener("pointermove", this.#track);
    this.#view.dom.removeEventListener("pointerleave", this.#cancelRetarget);
    this.#view.dom.removeEventListener("blur", this.#releaseFocus);
    this.#view.dom.removeEventListener("focus", this.#onFocus);
    this.handle.removeEventListener("blur", this.#render);
    this.handle.removeEventListener("pointerenter", this.#cancelRetarget);
    window.removeEventListener("scroll", this.#onViewportChange, true);
    window.removeEventListener("resize", this.#onViewportChange);
    if (this.#previousAriaKeyShortcuts === null) {
      this.#view.dom.removeAttribute("aria-keyshortcuts");
    } else {
      this.#view.dom.setAttribute(
        "aria-keyshortcuts",
        this.#previousAriaKeyShortcuts
      );
    }
  }

  #finishDrag() {
    window.removeEventListener("keydown", this.#cancelOnEscape, true);
    this.#preview?.remove();
    this.#preview = null;
    this.#dragAutoscroll?.stop();
    this.#dragAutoscroll = null;
    this.#lastDragEvent = null;
    this.#dragOffsetY = null;
    this.#dragTarget = null;
    this.#hideDropIndicator();
    this.#view.dom.classList.remove("is-dragging-block");
    this.handle.classList.remove("is-dragging");
    this.#endSelection();
    this.#render();
  }

  /** The root block or deepest list item under the pointer. */
  #blockAt(event) {
    const found = this.#view.posAtCoords({
      left: event.clientX,
      top: event.clientY,
    });
    if (found) {
      const { doc } = this.#view.state;
      const $pos = doc.resolve(Math.min(found.pos, doc.content.size));
      if ($pos.depth !== 0) {
        const target = this.#resolveBlockAt($pos);
        if (target) {
          // A caret hit test may snap to the next line even while the
          // pointer is still inside the bottom edge of a nested item.
          if (this.#dragTarget) {
            const bounds = target.dom.getBoundingClientRect();
            if (event.clientY < bounds.top || event.clientY > bounds.bottom) {
              return this.#nearestBlockAt(event.clientX, event.clientY);
            }
          }
          return target;
        }
      }
    }

    return this.#nearestBlockAt(event.clientX, event.clientY);
  }

  #dropAt(event) {
    if (!this.#dragTarget || !this.#view.editable) {
      return null;
    }
    const editor = this.#view.dom.getBoundingClientRect();
    const viewport = this.#visibleEditorBounds(editor);
    const gutter = this.#desktopHandleOffset();
    if (
      event.clientX < editor.left - gutter ||
      event.clientX > editor.right + gutter ||
      event.clientY < viewport.top ||
      event.clientY > viewport.bottom
    ) {
      return null;
    }
    const source = this.#resolve(this.#dragTarget);
    let target = this.#blockAt(event);
    if (!source || !target) {
      return null;
    }
    if (
      target.pos >= source.pos &&
      target.pos < source.pos + source.node.nodeSize
    ) {
      return null;
    }

    // Where the block cannot go beside what the pointer is over, it goes
    // beside whatever contains that: a heading held over a list item lands
    // before or after the list.
    for (; target; target = this.#enclosing(target)) {
      const drop = this.#dropBeside(source, target, event);
      if (drop !== null) {
        return drop && drop.top >= viewport.top && drop.top <= viewport.bottom
          ? drop
          : null;
      }
    }

    return null;
  }

  /**
   * A drop before or after `target`: `null` when the block has no place there,
   * `false` when the place is the one it already has.
   */
  #dropBeside(source, target, event) {
    // An item holding a list of its own is as tall as all of it, so the side is
    // read off its own line. Below the middle of that line is among its items,
    // as the first of them, rather than after the last.
    const firstNested = this.#firstNestedItem(target);
    const row = (
      firstNested ? target.dom.firstElementChild : target.dom
    ).getBoundingClientRect();
    const after = event.clientY >= row.top + row.height / 2;

    return after && firstNested
      ? this.#dropAtEdge(source, firstNested, false)
      : this.#dropAtEdge(source, target, after);
  }

  #dropAtEdge(source, target, after) {
    const { doc } = this.#view.state;
    const $target = doc.resolve(target.pos);
    const bounds = target.dom.getBoundingClientRect();
    const index = $target.index() + (after ? 1 : 0);
    const content = this.#fitted(source.node, $target.parent, index);
    if (!content) {
      return null;
    }

    const insertPos = target.pos + (after ? target.node.nodeSize : 0);
    if (
      content.firstChild === source.node &&
      doc.resolve(source.pos).parent === $target.parent &&
      (insertPos === source.pos ||
        insertPos === source.pos + source.node.nodeSize)
    ) {
      return false;
    }

    return {
      insertPos,
      content,
      left: bounds.left,
      top: after ? bounds.bottom : bounds.top,
      width: bounds.width,
    };
  }

  /** The first item of the list a list item holds, if it holds one. */
  #firstNestedItem(target) {
    const { schema } = this.#view.state;
    if (
      target.node.type !== schema.nodes.list_item ||
      !(target.dom.firstElementChild instanceof HTMLElement)
    ) {
      return null;
    }

    let nested = null;
    target.node.forEach((child, offset, index) => {
      if (
        !nested &&
        index > 0 &&
        (child.type === schema.nodes.bullet_list ||
          child.type === schema.nodes.ordered_list)
      ) {
        nested = this.#resolveAt(target.pos + 1 + offset + 1);
      }
    });

    return nested;
  }

  /**
   * What to insert for `node` at `index` of `parent`, or null when nothing
   * fits. A block takes the shape of where it lands: a list item leaving its
   * list becomes what it held, and a paragraph entering a list becomes an item.
   */
  #fitted(node, parent, index) {
    const { Fragment } = this.#pluginParams.pmModel;
    const { list_item: listItem, paragraph } = this.#view.state.schema.nodes;
    const fits = (content) => parent.canReplace(index, index, content);

    const asIs = Fragment.from(node);
    if (fits(asIs)) {
      return asIs;
    }
    if (node.type === listItem && fits(node.content)) {
      return node.content;
    }
    if (node.type === paragraph && listItem) {
      const item = Fragment.from(listItem.create(null, node));
      if (fits(item)) {
        return item;
      }
    }

    return null;
  }

  #enclosing(target) {
    const $pos = this.#view.state.doc.resolve(target.pos);

    return $pos.depth > 0 ? this.#resolveAt($pos.before($pos.depth)) : null;
  }

  #parentActions(target) {
    const view = this.#view;
    const { nodes } = view.state.schema;
    const actions = [];
    let hasList =
      target.node.type === nodes.bullet_list ||
      target.node.type === nodes.ordered_list;
    let hasOuterList = false;
    let hasQuote = false;

    for (
      let parent = this.#enclosing(target);
      parent;
      parent = this.#enclosing(parent)
    ) {
      const { node, pos } = parent;
      let icon, label, name;
      if (node.type === nodes.bullet_list || node.type === nodes.ordered_list) {
        if (hasOuterList) {
          continue;
        }
        name = hasList ? "outer-list" : "list";
        label = i18n(
          hasList
            ? "composer.node.select_outer_list"
            : "composer.node.select_list"
        );
        icon = node.type === nodes.bullet_list ? "list-ul" : "list-ol";
        hasOuterList = hasList;
        hasList = true;
      } else if (
        !hasQuote &&
        (node.type === nodes.quote || node.type === nodes.blockquote)
      ) {
        name = "quote";
        label = i18n("composer.node.select_quote");
        icon = "quote-right";
        hasQuote = true;
      } else {
        continue;
      }

      actions.push({
        icon,
        label,
        className: `composer-node-menu__select-${name}`,
        action: () => {
          this.#cancelRetarget();
          this.#pointerTarget = this.#touchFirst ? null : this.#resolveAt(pos);
          const { state } = view;
          view.dispatch(
            state.tr
              .setSelection(NodeSelection.create(state.doc, pos))
              .scrollIntoView()
          );
          view.focus();
        },
      });
    }
    return actions;
  }

  #hideDropIndicator() {
    this.#dropIndicator.classList.remove("--visible");
  }

  #hideHandle() {
    this.handle.classList.remove("--visible");
    this.handle.tabIndex = -1;
    this.handle.setAttribute("aria-hidden", "true");
  }

  /**
   * Viewport coordinates rebased onto the handle's containing block, which is
   * what its `position: absolute` offsets are read against.
   */
  #toHost({ top, left }) {
    const origin = this.#hostOrigin();

    return { top: top - origin.top, left: left - origin.left };
  }

  /** The viewport position of the containing block's padding box. */
  #hostOrigin() {
    const host = this.handle.offsetParent;
    if (!host) {
      return { top: 0, left: 0 };
    }

    const bounds = host.getBoundingClientRect();

    return {
      top: bounds.top + host.clientTop,
      left: bounds.left + host.clientLeft,
    };
  }

  #place(target) {
    const anchor = this.#anchorOf(target);
    const block = anchor.getBoundingClientRect();
    const editor = this.#view.dom.getBoundingClientRect();
    const direction = getComputedStyle(this.#view.dom).direction;

    // Aligned to the block's first line rather than its middle, so a tall block
    // does not park the handle halfway down the page.
    const style = getComputedStyle(anchor);
    const line =
      parseFloat(style.lineHeight) ||
      parseFloat(style.fontSize) * 1.2 ||
      block.height;

    const viewport = this.#visibleEditorBounds(editor);
    const center = block.top + line / 2;
    const height = this.handle.offsetHeight;
    let top = block.top + Math.max(line - height, 0) / 2;
    if (block.top < viewport.top && block.bottom >= viewport.top + height) {
      // A tall block's first line may have scrolled out of reach.
      top = viewport.top;
    } else if (
      this.#touchFirst &&
      center >= viewport.top &&
      center <= viewport.bottom
    ) {
      top = Math.max(
        viewport.top,
        Math.min(center - height / 2, viewport.bottom - height)
      );
    }
    if (top < viewport.top || top + height > viewport.bottom) {
      this.#hideHandle();
      return;
    }

    const left = this.#touchFirst
      ? direction === "rtl"
        ? editor.left + TOUCH_HANDLE_GAP
        : editor.right - this.handle.offsetWidth - TOUCH_HANDLE_GAP
      : this.#desktopHandleLeft({ anchor, direction, editor });

    // It glides from one block to the next, but appears in place and follows
    // its own block without lagging behind it.
    this.handle.classList.toggle(
      "--gliding",
      this.handle.classList.contains("--visible") &&
        this.#placedDom !== null &&
        this.#placedDom !== anchor
    );
    this.#placedDom = anchor;

    const local = this.#toHost({ top, left });
    this.handle.style.top = `${local.top}px`;
    this.handle.style.left = `${local.left}px`;
    this.handle.classList.add("--visible");
  }

  /** The element whose first line the handle lines up with. */
  #anchorOf(target) {
    const { schema } = this.#view.state;
    const isList =
      target.node.type === schema.nodes.bullet_list ||
      target.node.type === schema.nodes.ordered_list;
    const firstItem = isList
      ? Array.from(target.dom.children).find((child) => child.matches("li"))
      : null;

    return firstItem instanceof HTMLElement ? firstItem : target.dom;
  }

  #pointerInTargetCorridor(event) {
    if (!this.#pointerTarget || !this.handle.matches(".--visible")) {
      return false;
    }

    const anchor = this.#anchorOf(this.#pointerTarget);
    const block = anchor.getBoundingClientRect();
    const style = getComputedStyle(anchor);
    const line =
      parseFloat(style.lineHeight) ||
      parseFloat(style.fontSize) * 1.2 ||
      block.height;
    // Back into viewport coordinates, which is what the event carries.
    const origin = this.#hostOrigin();
    const handleLeft = parseFloat(this.handle.style.left) + origin.left;
    const handleTop = parseFloat(this.handle.style.top) + origin.top;
    const contentEdge =
      getComputedStyle(this.#view.dom).direction === "rtl"
        ? block.right
        : block.left;

    return (
      event.clientX >= Math.min(handleLeft, contentEdge) &&
      event.clientX <=
        Math.max(handleLeft + this.handle.offsetWidth, contentEdge) &&
      event.clientY >= Math.min(handleTop, block.top) &&
      event.clientY <=
        Math.max(handleTop + this.handle.offsetHeight, block.top + line)
    );
  }

  #visibleEditorBounds(editor) {
    const scrollport = this.#view.dom.parentElement;
    if (!scrollport) {
      return editor;
    }

    const bounds = scrollport.getBoundingClientRect();
    const top = bounds.top + scrollport.clientTop;

    return {
      top,
      bottom: top + (scrollport.clientHeight || bounds.height),
    };
  }

  #placeDraggedHandle(event) {
    const editor = this.#view.dom.getBoundingClientRect();
    const viewport = this.#visibleEditorBounds(editor);
    const top = Math.max(
      viewport.top,
      Math.min(
        event.clientY - this.#dragOffsetY,
        viewport.bottom - this.handle.offsetHeight
      )
    );
    const preview = this.#preview;
    const gap = this.#touchFirst ? 48 : 16;
    const left = Math.max(
      editor.left,
      Math.min(event.clientX + 12, editor.right - preview.offsetWidth)
    );
    const above = event.clientY - gap - preview.offsetHeight;
    const previewTop = Math.max(
      viewport.top,
      Math.min(
        above >= viewport.top ? above : event.clientY + gap,
        viewport.bottom - preview.offsetHeight
      )
    );
    const origin = this.#hostOrigin();
    this.handle.style.top = `${top - origin.top}px`;
    preview.style.left = `${left - origin.left}px`;
    preview.style.top = `${previewTop - origin.top}px`;
  }

  /**
   * Just before the block at its own depth, so the handle shows which level it
   * holds, and never further out than the gutter along the editor's edge.
   */
  #desktopHandleLeft({ anchor, direction, editor }) {
    const offset = this.#desktopHandleOffset();
    // a list item's marker hangs in its list's padding, outside its own box
    const edge = (
      anchor.matches("li") ? anchor.parentElement : anchor
    ).getBoundingClientRect();

    return direction === "rtl"
      ? Math.min(
          editor.right - this.handle.offsetWidth + offset,
          edge.right + DESKTOP_HANDLE_GAP
        )
      : Math.max(
          editor.left - offset,
          edge.left - this.handle.offsetWidth - DESKTOP_HANDLE_GAP
        );
  }

  #desktopHandleOffset() {
    const rootFontSize = parseFloat(
      getComputedStyle(document.documentElement).fontSize
    );
    return (rootFontSize || 16) * DESKTOP_HANDLE_OFFSET_REM;
  }

  #moveTo(dropTarget) {
    const source = this.#resolve(this.#dragTarget);
    if (!source || !dropTarget) {
      return;
    }

    this.#endSelection();
    const tr = this.#view.state.tr.deleteRange(
      source.pos,
      source.pos + source.node.nodeSize
    );
    if (!tr.steps.length) {
      return;
    }

    const insertPos = tr.mapping.map(dropTarget.insertPos);
    const $insert = tr.doc.resolve(insertPos);
    if (
      !$insert.parent.canReplace(
        $insert.index(),
        $insert.index(),
        dropTarget.content
      )
    ) {
      return;
    }

    tr.insert(insertPos, dropTarget.content);
    this.#applying = true;
    try {
      commitBlock(this.#view, tr, source, insertPos);
    } finally {
      this.#applying = false;
    }
    this.#pointerTarget = this.#resolveAt(insertPos);
    this.#pluginParams.getContext().a11y.announce(i18n("composer.node.moved"));
  }

  #showDropIndicator(event) {
    const dropTarget = this.#dropAt(event);
    this.#preview.classList.toggle("--inactive", !dropTarget);
    if (!dropTarget) {
      this.#hideDropIndicator();
      return;
    }

    const local = this.#toHost(dropTarget);
    this.#dropIndicator.style.left = `${local.left}px`;
    this.#dropIndicator.style.top = `${local.top}px`;
    this.#dropIndicator.style.width = `${dropTarget.width}px`;
    this.#dropIndicator.classList.add("--visible");
  }

  #nearestBlockAt(x, y) {
    const editorBounds = this.#view.dom.getBoundingClientRect();
    if (y < editorBounds.top || y > editorBounds.bottom) {
      return null;
    }

    let closest = null;
    let closestDistance = Infinity;
    let closestDepth = -1;
    const { doc, schema } = this.#view.state;

    doc.descendants((node, pos, parent) => {
      if (parent !== doc && node.type !== schema.nodes.list_item) {
        return;
      }

      const dom = this.#view.nodeDOM(pos);
      if (!(dom instanceof HTMLElement)) {
        return;
      }

      const bounds = dom.getBoundingClientRect();
      const verticalDistance =
        y < bounds.top
          ? bounds.top - y
          : y > bounds.bottom
            ? y - bounds.bottom
            : 0;
      const horizontalDistance =
        x < bounds.left
          ? bounds.left - x
          : x > bounds.right
            ? x - bounds.right
            : 0;
      const distance = Math.hypot(horizontalDistance, verticalDistance);
      const depth = doc.resolve(pos).depth + 1;
      if (
        distance < closestDistance ||
        (distance === closestDistance && depth > closestDepth)
      ) {
        closest = { node, pos, dom };
        closestDistance = distance;
        closestDepth = depth;
      }
    });

    return closest;
  }

  #resolveBlockAt($pos) {
    for (let depth = $pos.depth; depth > 0; depth--) {
      const target = this.#resolveAt($pos.before(depth));
      if (
        target &&
        (target.node.type === this.#view.state.schema.nodes.list_item ||
          target.node.type === this.#view.state.schema.nodes.blockquote ||
          target.node.type === this.#view.state.schema.nodes.quote ||
          depth === 1)
      ) {
        return target;
      }
    }

    return null;
  }

  #resolveAt(pos) {
    const node = this.#view.state.doc.nodeAt(pos);
    const dom = this.#view.nodeDOM(pos);

    return node && dom instanceof HTMLElement ? { node, pos, dom } : null;
  }

  /**
   * A target read against the document as it is now.
   *
   * A target's position is only true of the document it was read from, and the
   * document moves on without the pointer: a resolving onebox or a finished
   * upload rewrites it, as does typing anywhere above the block. The element is
   * the stable half, so the position is taken from it again at every use.
   */
  #resolve(target) {
    if (!target) {
      return null;
    }

    const pos = this.#posOf(target.dom);
    const node = pos === null ? null : this.#view.state.doc.nodeAt(pos);

    return node ? { node, pos, dom: target.dom } : null;
  }

  /** The position before an element's node, or null once it leaves the doc. */
  #posOf(dom) {
    const parent = dom?.parentNode;
    if (!dom.isConnected || !parent || !this.#view.dom.contains(dom)) {
      return null;
    }

    const index = Array.prototype.indexOf.call(parent.childNodes, dom);
    const pos = this.#view.posAtDOM(parent, index);

    return pos < 0 ? null : pos;
  }

  #select(target = this.#target) {
    const resolved = this.#view.editable ? this.#resolve(target) : null;
    if (!resolved) {
      return null;
    }

    const { state, dispatch } = this.#view;
    const selection = NodeSelection.create(state.doc, resolved.pos);
    this.#previousSelection = { state, selection };
    this.#view.dom.classList.add("has-block-actions");
    dispatch(state.tr.setSelection(selection));
    return resolved;
  }

  #endSelection() {
    const previous = this.#previousSelection;
    if (!previous) {
      return;
    }
    this.#previousSelection = null;
    this.#view.dom.classList.remove("has-block-actions");
    const { state } = this.#view;
    // A click elsewhere or an intervening edit owns the new selection.
    if (
      !this.#destroyed &&
      state.doc === previous.state.doc &&
      state.selection.eq(previous.selection)
    ) {
      this.#view.dispatch(
        state.tr
          .setSelection(previous.state.selection)
          .setStoredMarks(previous.state.storedMarks)
      );
    }
  }
}

// Block edits are a single undo step, independent of typing on either side.
function commitBlock(view, tr, source, destination) {
  if (destination !== undefined) {
    const { selection } = view.state;
    const block = tr.doc.nodeAt(destination);
    const first = Selection.findFrom(tr.doc.resolve(destination), 1, true);
    if (first && first.from < destination + block.nodeSize) {
      // Keep the caret's offset when the same block moves. A drop into or
      // out of a list can change its shape, so fall back to its first line.
      const followsCaret =
        block === source.node &&
        selection instanceof TextSelection &&
        selection.head > source.pos &&
        selection.head < source.pos + source.node.nodeSize;
      const caret = followsCaret
        ? destination + selection.head - source.pos
        : first.$from.end();
      tr.setSelection(TextSelection.create(tr.doc, caret));
    } else {
      tr.setSelection(NodeSelection.create(tr.doc, destination));
    }
  }
  view.dispatch(closeHistory(tr.scrollIntoView()));
  view.dispatch(closeHistory(view.state.tr));
  view.focus();
}

function sharedNodeActions(params) {
  const { node, pos, view } = params;
  const $pos = view.state.doc.resolve(pos);
  const index = $pos.index();
  const actions = [];
  const isItem = node.type === view.state.schema.nodes.list_item;

  // A nested list or quote cannot displace a required opening paragraph.
  if (
    index > 0 &&
    $pos.parent.canReplaceWith(index - 1, index - 1, node.type)
  ) {
    actions.push({
      icon: "arrow-up",
      label: i18n(
        isItem ? "composer.node.move_up_item" : "composer.node.move_up"
      ),
      className: "composer-node-menu__move-up",
      announcement: i18n("composer.node.moved_up"),
      action: () => moveBlock(params, -1),
    });
  }
  if (index < $pos.parent.childCount - 1) {
    actions.push({
      icon: "arrow-down",
      label: i18n(
        isItem ? "composer.node.move_down_item" : "composer.node.move_down"
      ),
      className: "composer-node-menu__move-down",
      announcement: i18n("composer.node.moved_down"),
      action: () => moveBlock(params, 1),
    });
  }

  // A node whose attributes have to be unique in a post cannot be offered as a
  // copy: the copy would be rejected on save.
  if (node.type.spec.duplicable !== false) {
    actions.push({
      icon: "copy",
      label: i18n(
        isItem ? "composer.node.duplicate_item" : "composer.node.duplicate"
      ),
      className: "composer-node-menu__duplicate",
      announcement: i18n("composer.node.duplicated"),
      action: () => {
        if (view.editable) {
          const copy = pos + node.nodeSize;
          commitBlock(view, view.state.tr.insert(copy, node), params, copy);
        }
      },
    });
  }

  actions.push(
    { divider: true },
    {
      icon: "trash-can",
      label: i18n(
        isItem ? "composer.node.delete_item" : "composer.node.delete"
      ),
      className: "composer-node-menu__delete",
      announcement: i18n("composer.node.deleted"),
      dangerous: true,
      action: () => {
        if (view.editable) {
          commitBlock(
            view,
            view.state.tr.deleteRange(pos, pos + node.nodeSize)
          );
        }
      },
    }
  );

  return actions;
}

function moveBlock({ node, pos, view }, direction) {
  if (!view.editable) {
    return;
  }

  const { doc } = view.state;
  const $pos = doc.resolve(pos);
  const index = $pos.index();
  const sibling = $pos.parent.maybeChild(index + direction);
  if (!sibling) {
    return;
  }

  const nextPos =
    direction < 0 ? pos - sibling.nodeSize : pos + sibling.nodeSize;
  const tr = view.state.tr
    .delete(pos, pos + node.nodeSize)
    .insert(nextPos, node);
  commitBlock(view, tr, { node, pos }, nextPos);
}

/** @type {import("discourse/lib/composer/rich-editor-extensions").RichEditorExtension} */
const extension = {
  // Actions every block gets. Node-specific ones come from the node's own
  // extension, so a plugin can contribute to the blocks it introduces.
  nodeActions: {
    "*": (params) => sharedNodeActions(params),
  },

  plugins(pluginParams) {
    const {
      pmState: { Plugin, PluginKey },
    } = pluginParams;

    const handles = new WeakMap();

    return new Plugin({
      key: new PluginKey("dragHandle"),

      props: {
        // The same gesture the platform uses for "open the menu for what is
        // focused". This extension registers last, so a node with a menu of its
        // own — a table cell, say — answers first and this never fires there.
        handleKeyDown: (view, event) => {
          const handle = handles.get(view);
          const { capabilities } = pluginParams.getContext();
          if (!view.editable || !opensMenu(event, capabilities) || !handle) {
            return false;
          }

          // ProseMirror only calls preventDefault for a handled key, and the
          // composer's own submit shortcuts read the bubbled event.
          event.preventDefault();
          event.stopPropagation();
          handle.openMenu({ fromCaret: true });
          return true;
        },
      },

      view: (view) => {
        // A node view can reuse the outer plugins to edit its own content.
        // Its document is a fragment of the post and has no block gutter.
        if (view.state.doc.type !== view.state.schema.topNodeType) {
          return {};
        }

        const handle = new DragHandleView(view, pluginParams);
        handles.set(view, handle);

        return {
          update: (updatedView, previousState) =>
            handle.syncCaret({
              docChanged: previousState.doc !== updatedView.state.doc,
            }),
          destroy: () => {
            handle.destroy();
            handles.delete(view);
          },
        };
      },
    });
  },
};

export default extension;
