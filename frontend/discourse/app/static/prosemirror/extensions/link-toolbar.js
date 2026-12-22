import { trackedObject } from "@ember/reactive/collections";
import { NodeSelection, TextSelection } from "prosemirror-state";
import ToolbarButtons from "discourse/components/composer/toolbar-buttons";
import UpsertHyperlink from "discourse/components/modal/upsert-hyperlink";
import { updatePosition } from "discourse/float-kit/lib/update-position";
import { ToolbarBase } from "discourse/lib/composer/toolbar";
import { rovingButtonBar } from "discourse/lib/roving-button-bar";
import { clipboardCopy } from "discourse/lib/utilities";
import { i18n } from "discourse-i18n";
import { isTopLevel } from "discourse-markdown-it/features/onebox";
import {
  isPastOneboxLimit,
  oneboxPluginKey,
  oneboxTypeAtPos,
} from "./onebox.js";

const AUTO_LINKS = ["autolink", "linkify"];
const MENU_OFFSET = 12;
const STRIP_PROTOCOLS = /^(mailto:|https:\/\/)/;

class LinkToolbar extends ToolbarBase {
  constructor(opts = {}) {
    super(opts);

    this.addButton({
      id: "link-edit",
      icon: "pen",
      title: "composer.link_toolbar.edit",
      className: "composer-link-toolbar__edit",
      action: opts.editLink,
    });

    this.addButton({
      id: "link-copy",
      icon: "copy",
      title: "composer.link_toolbar.copy",
      className: "composer-link-toolbar__copy",
      action: opts.copyLink,
    });

    this.addButton({
      id: "link-unlink",
      icon: "link-slash",
      title: "composer.link_toolbar.remove",
      className: "composer-link-toolbar__unlink",
      condition: opts.canUnlink,
      action: opts.unlinkText,
    });

    this.addButton({
      id: "link-show-preview",
      icon: "expand",
      title: "composer.link_toolbar.load_preview",
      className: "composer-link-toolbar__show-preview",
      condition: opts.canShowPreview,
      action: opts.showPreview,
    });

    this.addSeparator({
      condition: () =>
        opts.canVisit() || opts.canUnlink() || opts.canShowPreview(),
    });

    this.addButton({
      id: "link-visit",
      get icon() {
        return opts.canVisit() ? "up-right-from-square" : null;
      },
      title: "composer.link_toolbar.visit",
      className: "composer-link-toolbar__visit",
      condition: () => opts.canVisit() || opts.canUnlink(),
      get href() {
        return opts.canVisit() ? opts.getHref() : null;
      },
      get translatedLabel() {
        if (opts.canUnlink()) {
          const label = opts.getHref();

          // strip base url from label
          const origin = window.location.origin;
          if (label.startsWith(origin)) {
            return label.replace(origin, "");
          }

          // strip protocol from label if mailto or https
          return label.replace(STRIP_PROTOCOLS, "");
        }
      },
      get disabled() {
        return !opts.canVisit();
      },
    });
  }
}

class LinkToolbarPluginView {
  #menuInstance;
  #toolbarReplaced = false;
  #linkToolbar;
  #linkState;
  #calculatingCoords = false;

  #view;

  #utils;
  #getContext;

  constructor({ utils, getContext }) {
    this.#utils = utils;
    this.#getContext = getContext;
  }

  /**
   * ProseMirror view update handler
   *
   * @param {import("prosemirror-view").EditorView} view
   */
  update(view) {
    this.#view = view;

    const markRange =
      !(view.state.selection instanceof NodeSelection) &&
      this.#utils.getMarkRange(
        view.state.selection.$head,
        view.state.schema.marks.link
      );

    if (markRange) {
      this.#updateLinkState(markRange);
      this.#displayToolbar();
      return;
    }

    // Don't tear down while a toolbar button is focused.
    if (!this.#menuInstance?.content?.contains(document.activeElement)) {
      this.#resetToolbar();
    }
  }

  /**
   * ProseMirror view destroy handler
   */
  destroy() {
    this.#menuInstance?.destroy();
    this.#menuInstance = null;
    this.#linkToolbar = null;
  }

  #resetToolbar() {
    this.#menuInstance?.destroy();
    this.#menuInstance = null;

    if (this.#toolbarReplaced) {
      this.#getContext().replaceToolbar?.(null, this.#linkToolbar);
      this.#toolbarReplaced = false;
    }
  }

  #updateLinkState(markRange) {
    const node = this.#view.state.doc.nodeAt(markRange.from);
    const attrs = {
      ...markRange.mark.attrs,
      range: markRange,
      plainText:
        node.isText &&
        node.marks.length === 1 &&
        node.nodeSize === markRange.to - markRange.from,
      head: this.#view.state.selection.head,
    };

    if (!this.#linkToolbar) {
      this.#linkState = trackedObject(attrs);

      this.#linkToolbar = new LinkToolbar({
        editLink: () => this.#openLinkEditor(),
        copyLink: () => this.#copyLink(),
        unlinkText: () => this.#unlinkText(),
        showPreview: () => this.#showPreview(),
        canVisit: () => this.#canVisit(),
        getHref: () => this.#linkState.href,
        canUnlink: () => this.#canUnlink(),
        canShowPreview: () => this.#canShowPreview(),
      });

      this.#linkToolbar.rovingButtonBar = this.#rovingButtonBar.bind(this);
    } else {
      Object.assign(this.#linkState, attrs);
    }
  }

  #rovingButtonBar(event) {
    if (event.key === "Tab") {
      event.preventDefault();
      this.#view.focus();
      return false;
    }
    return rovingButtonBar(event);
  }

  #displayToolbar() {
    if (this.#getContext().capabilities.viewport.sm) {
      this.#showFloatingToolbar();
    } else {
      this.#getContext().replaceToolbar?.(this.#linkToolbar);
      this.#toolbarReplaced = true;
    }
  }

  #openLinkEditor() {
    const { range } = this.#linkState;
    const tempTr = this.#view.state.tr.removeMark(
      range.from,
      range.to,
      this.#view.state.schema.marks.link
    );

    const currentLinkText = this.#utils.convertToMarkdown(
      this.#view.state.schema.topNodeType.create(
        null,
        this.#view.state.schema.nodes.paragraph.create(
          null,
          tempTr.doc.slice(range.from, range.to).content
        )
      )
    );

    this.#getContext().modal.show(UpsertHyperlink, {
      model: {
        editing: true,
        linkText: currentLinkText,
        linkUrl: this.#linkState.href,
        toolbarEvent: {
          addText: (text) => this.#replaceText(text),
          selected: { value: this.#linkState.href },
        },
      },
    });
  }

  #replaceText(text) {
    const { content } = this.#utils.convertFromMarkdown(text);
    const { range } = this.#linkState;

    if (content.firstChild?.content.size > 0) {
      const { state, dispatch } = this.#view;
      const tr = state.tr.replaceWith(
        range.from,
        range.to,
        content.firstChild.content
      );

      const newPos = Math.min(
        this.#view.state.selection.from,
        range.from + content.firstChild.content.size
      );
      const resolvedPos = tr.doc.resolve(newPos);
      tr.setSelection(new TextSelection(resolvedPos, resolvedPos));
      dispatch(tr);
      this.#view.focus();
    }
  }

  async #copyLink() {
    await clipboardCopy(this.#linkState.href);
    this.#getContext().toasts.success({
      duration: "short",
      data: {
        message: i18n("composer.link_toolbar.link_copied"),
      },
    });
  }

  #unlinkText() {
    const range = this.#view.state.selection.empty
      ? this.#linkState.range
      : this.#view.state.selection;

    if (range) {
      const { state, dispatch } = this.#view;
      dispatch(
        state.tr.removeMark(range.from, range.to, state.schema.marks.link)
      );
      this.#view.focus();
    }
  }

  #canVisit() {
    return !!this.#utils.getLinkify().matchAtStart(this.#linkState.href);
  }

  #canUnlink() {
    return !AUTO_LINKS.includes(this.#linkState.markup);
  }

  #canShowPreview() {
    if (
      !this.#linkState.plainText ||
      !AUTO_LINKS.includes(this.#linkState.markup) ||
      !this.#utils.getLinkify().matchAtStart(this.#linkState.href)
    ) {
      return false;
    }

    // Top-level URLs (e.g. google.com) can only be full-oneboxed, not inline.
    // Hide "show preview" when the link is inline and top-level.
    const { range } = this.#linkState;
    if (
      range &&
      isTopLevel(this.#linkState.href) &&
      oneboxTypeAtPos(this.#view.state.doc, range.from) === "inline"
    ) {
      return false;
    }

    return true;
  }

  #showPreview() {
    const { range } = this.#linkState;
    if (!range) {
      return;
    }

    const { siteSettings, toasts } = this.#getContext();
    if (
      isPastOneboxLimit(
        this.#view.state.doc,
        range.from,
        siteSettings.max_oneboxes_per_post
      )
    ) {
      toasts.default({
        duration: "short",
        data: { message: i18n("composer.link_toolbar.preview_limit_reached") },
      });
      return;
    }

    this.#resetToolbar();

    const { state, dispatch } = this.#view;
    const tr = state.tr;

    // Change markup to linkify so the onebox plugin recognizes it
    tr.addMark(
      range.from,
      range.to,
      state.schema.marks.link.create({
        href: this.#linkState.href,
        markup: "linkify",
      })
    );

    // Tell the onebox plugin to pick up this URL immediately,
    // bypassing the selection proximity check
    tr.setMeta(oneboxPluginKey, { forceOneboxUrl: this.#linkState.href });

    dispatch(tr);
    this.#view.focus();
  }

  #showFloatingToolbar() {
    const element = this.#view.domAtPos(this.#linkState.head).node;
    const trigger =
      element.nodeType === Node.TEXT_NODE ? element.parentElement : element;

    trigger.getBoundingClientRect = () => this.#getTriggerClientRect();

    if (this.#menuInstance?.expanded) {
      this.#menuInstance.trigger = trigger;
      updatePosition(
        this.#menuInstance.trigger,
        this.#menuInstance.content,
        {}
      );
      return;
    }

    this.#menuInstance?.destroy();
    this.#getContext()
      .menu.show(trigger, {
        portalOutletElement: this.#view.dom.parentElement,
        identifier: "composer-link-toolbar",
        component: ToolbarButtons,
        placement: "bottom",
        padding: 0,
        hide: true,
        boundary: this.#view.dom.parentElement,
        fallbackPlacements: [
          "bottom-end",
          "bottom-start",
          "top",
          "top-end",
          "top-start",
        ],
        closeOnClickOutside: false,
        onClose: () => this.#view.focus(),
        data: this.#linkToolbar,
      })
      .then((instance) => {
        this.#menuInstance = instance;
      });
  }

  #getTriggerClientRect() {
    const { docView } = this.#view;
    const { head } = this.#linkState;
    const { doc } = this.#view.state;

    if (this.#calculatingCoords || !docView || head > doc.content.size) {
      return { left: 0, top: 0, width: 0, height: 0 };
    }

    this.#calculatingCoords = true;
    try {
      const { left, top } = this.#view.coordsAtPos(head);
      return { left, top: top + MENU_OFFSET, width: 0, height: 0 };
    } finally {
      this.#calculatingCoords = false;
    }
  }
}

/** @type {RichEditorExtension} */
const extension = {
  plugins: ({ pmState: { Plugin }, utils, getContext }) => {
    return new Plugin({
      props: {
        handleKeyDown(view, event) {
          if (event.key !== "Tab" || event.shiftKey) {
            return false;
          }

          const range = utils.getMarkRange(
            view.state.selection.$head,
            view.state.schema.marks.link
          );
          if (!range) {
            return false;
          }

          const activeMenu = document.querySelector(
            '[data-identifier="composer-link-toolbar"]'
          );
          if (!activeMenu) {
            return false;
          }

          event.preventDefault();

          const focusable = activeMenu.querySelector(
            'button, a, [tabindex]:not([tabindex="-1"]), .select-kit'
          );

          if (focusable) {
            focusable.focus();
            return true;
          }

          return false;
        },
      },

      view() {
        return new LinkToolbarPluginView({
          utils,
          getContext,
        });
      },
    });
  },
};

export default extension;
