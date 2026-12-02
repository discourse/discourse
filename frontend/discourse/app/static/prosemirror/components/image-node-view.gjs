import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { on } from "@ember/modifier";
import { action } from "@ember/object";
import didInsert from "@ember/render-modifiers/modifiers/did-insert";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import { NodeSelection } from "prosemirror-state";
import ToolbarButtons from "discourse/components/composer/toolbar-buttons";
import { ToolbarBase } from "discourse/lib/composer/toolbar";
import { openLightbox } from "discourse/lib/lightbox";
import { applyValueTransformer } from "discourse/lib/transformer";
import icon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";
import ImageAltTextInput from "./image-alt-text-input.gjs";

const PLACEHOLDER_CLASSES = ["upload-placeholder", "--image"];

const MIN_SCALE = 25;
const MAX_SCALE = 100;
const SCALE_STEP = 25;

const MENU_PADDING = 8;

const GRID_ADD_DIRECTION_END = -1;
const GRID_ADD_DIRECTION_START = 1;

export class ImageToolbar extends ToolbarBase {
  constructor(opts = {}) {
    super(opts);

    const isInGrid = opts.isInGrid?.();

    if (!isInGrid) {
      this.addButton({
        id: "image-scale-down",
        icon: "magnifying-glass-minus",
        title: "composer.image_toolbar.zoom_out",
        className: "composer-image-toolbar__zoom-out",
        get disabled() {
          return !opts.canScaleDown();
        },
        action: opts.scaleDown,
        tabindex: 0,
      });

      this.addButton({
        id: "image-scale-up",
        icon: "magnifying-glass-plus",
        title: "composer.image_toolbar.zoom_in",
        className: "composer-image-toolbar__zoom-in",
        get disabled() {
          return !opts.canScaleUp();
        },
        action: opts.scaleUp,
        tabindex: 0,
      });
    }

    this.addButton({
      id: "image-remove",
      icon: "trash-can",
      title: "composer.image_toolbar.remove",
      className: "composer-image-toolbar__trash",
      action: opts.removeImage,
      tabindex: 0,
    });

    if (isInGrid) {
      this.addButton({
        id: "image-move-outside-grid",
        icon: "table-cells-minus",
        title: "composer.image_toolbar.move_outside_grid",
        className: "composer-image-toolbar__move-outside-grid",
        action: opts.moveOutsideGrid,
        tabindex: 0,
      });
    } else if (opts.addToGrid) {
      this.addButton({
        id: "image-add-to-grid",
        icon: "table-cells-plus",
        title: "composer.image_toolbar.add_to_grid",
        className: "composer-image-toolbar__add-to-grid",
        action: opts.addToGrid,
        tabindex: 0,
      });
    }
  }
}

export default class ImageNodeView extends Component {
  @service("app-events") appEvents;
  @service menu;
  @service siteSettings;

  @tracked imageToolbar;
  @tracked menuInstance;
  @tracked altMenuInstance;
  @tracked imageLoaded = false;
  @tracked uploadProgress = 0;
  #progressEvent;

  constructor() {
    super(...arguments);

    if (this.isPlaceholder) {
      const fileId = this.args.node.attrs.title;
      this.args.dom.classList.add(...PLACEHOLDER_CLASSES);
      this.args.dom.dataset.uploadId = fileId;
      this.#progressEvent = `composer:upload-progress:${fileId}`;
      this.appEvents.on(this.#progressEvent, this, this.onUploadProgress);
    }

    this.args.onSetup?.(this);
  }

  willDestroy() {
    super.willDestroy(...arguments);
    if (this.#progressEvent) {
      this.appEvents.off(this.#progressEvent, this, this.onUploadProgress);
    }
    this.closeMenus();
  }

  get isPlaceholder() {
    return !!this.args.node.attrs.placeholder;
  }

  get maxDimensions() {
    if (!this.imageLoaded) {
      return null;
    }

    const widthRatio =
      this.siteSettings.max_image_width / this.image.naturalWidth;
    const heightRatio =
      this.siteSettings.max_image_height / this.image.naturalHeight;

    const ratio = Math.min(widthRatio, heightRatio);

    return {
      width: Math.floor(this.image.naturalWidth * ratio),
      height: Math.floor(this.image.naturalHeight * ratio),
    };
  }

  get imageStyle() {
    const width = this.args.node.attrs.width ?? this.maxDimensions?.width;
    if (!width) {
      return null;
    }

    const scale = (this.args.node.attrs.scale ?? 100) / 100;

    return trustHTML(`width: ${width * scale}px`);
  }

  get isInGrid() {
    const pos = this.args.getPos();
    const $pos = this.args.view.state.doc.resolve(pos);

    for (let depth = $pos.depth; depth >= 0; depth--) {
      if ($pos.node(depth).type.name === "grid") {
        return true;
      }
    }

    return false;
  }

  get altInputHasFocus() {
    return !!this.altMenuInstance?.content?.contains(document.activeElement);
  }

  get #openDescriptions() {
    if (
      !this.args.view.editable ||
      !this.args.pluginParams.getContext().composerImageDescriptions
    ) {
      return null;
    }

    const opener = applyValueTransformer(
      "composer-image-descriptions-opener",
      null
    );

    return (
      opener &&
      (() => {
        const imageNode = this.args.node;
        opener({
          alt: imageNode.attrs.alt ?? "",
          image: this.image,
          onSaveAlt: (altText) =>
            this.#saveAltTextFromModal(imageNode, altText),
        });
      })
    );
  }

  update(node) {
    if (this.#progressEvent && !node.attrs.placeholder) {
      this.args.dom.classList.remove(...PLACEHOLDER_CLASSES);
      delete this.args.dom.dataset.uploadId;
      this.appEvents.off(this.#progressEvent, this, this.onUploadProgress);
      this.#progressEvent = null;
    }
  }

  stopEvent(event) {
    if (["dragover", "dragend", "drop", "dragleave"].includes(event.type)) {
      return false;
    }

    return (
      this.menuInstance?.content?.contains(event.target) ||
      this.altMenuInstance?.content?.contains(event.target)
    );
  }

  @action
  async showToolbar() {
    if (this.menuInstance) {
      return;
    }

    this.imageToolbar ??= new ImageToolbar({
      scaleDown: this.scaleDown.bind(this),
      scaleUp: this.scaleUp.bind(this),
      removeImage: this.removeImage.bind(this),
      moveOutsideGrid: this.moveOutsideGrid.bind(this),
      // not every editor has grids
      addToGrid:
        this.args.view.state.schema.nodes.grid && this.addToGrid.bind(this),
      canScaleDown: () => {
        const scale = this.args.node.attrs.scale ?? 100;
        return scale > MIN_SCALE;
      },
      canScaleUp: () => {
        const scale = this.args.node.attrs.scale ?? 100;
        return scale < MAX_SCALE;
      },
      isAltTextMenuOpen: () => this.altMenuInstance?.expanded,
      isInGrid: () => this.isInGrid,
    });

    this.menuInstance = this.menu.newInstance(this.args.dom, {
      identifier: "composer-image-toolbar",
      component: ToolbarButtons,
      placement: "top-start",
      fallbackPlacements: ["top-start"],
      padding: MENU_PADDING,
      data: this.imageToolbar,
      portalOutletElement: this.args.dom,
      closeOnClickOutside: false,
      closeOnEscape: false,
      closeOnScroll: false,
      trapTab: false,
      offset({ rects }) {
        return {
          mainAxis: -MENU_PADDING - rects.floating.height,
          crossAxis: MENU_PADDING,
        };
      },
      limitShift: {
        offset: ({ rects }) => {
          const inputHeight = this.altMenuInstance?.content?.offsetHeight || 0;

          return {
            crossAxis: Math.min(
              rects.floating.height + 2 * MENU_PADDING + inputHeight,
              rects.reference.height - MENU_PADDING
            ),
          };
        },
      },
    });

    const instance = this.menuInstance;
    await instance.show();

    if (this.menuInstance !== instance) {
      await instance.close();
    }
  }

  @action
  removeImage() {
    const pos = this.args.getPos();
    this.args.view.dispatch(this.args.view.state.tr.delete(pos, pos + 1));
  }

  @action
  async showAltText() {
    if (this.altMenuInstance) {
      return;
    }

    this.altMenuInstance = this.menu.newInstance(this.args.dom, {
      identifier: "composer-image-alt-text",
      component: ImageAltTextInput,
      placement: "bottom-start",
      fallbackPlacements: ["bottom-start"],
      padding: MENU_PADDING,
      data: {
        alt: this.args.node.attrs.alt,
        getAlt: () => this.args.node.attrs.alt,
        onSave: this.saveAltText,
        onClose: () => this.args.view.focus(),
        openDescriptions: this.#openDescriptions,
        view: this.args.view,
      },
      portalOutletElement: this.args.dom,
      closeOnClickOutside: false,
      closeOnEscape: false,
      closeOnScroll: false,
      trapTab: false,
      offset: ({ rects }) => ({
        mainAxis: -MENU_PADDING - rects.floating.height,
        crossAxis: MENU_PADDING,
      }),
      limitShift: {
        offset: ({ rects }) => {
          const toolbarHeight = this.menuInstance?.content?.offsetHeight || 0;
          return {
            crossAxis: toolbarHeight + 2 * MENU_PADDING + rects.floating.height,
          };
        },
      },
    });

    const instance = this.altMenuInstance;
    await instance.show();

    if (this.altMenuInstance !== instance) {
      await instance.close();
    }
  }

  @action
  saveAltText(altText, forceFocus) {
    const pos = this.args.getPos();
    const tr = this.args.view.state.tr;
    const newAttrs = {
      ...this.args.node.attrs,
      alt: altText || null,
    };

    tr.setNodeMarkup(pos, null, newAttrs);
    tr.setSelection(NodeSelection.create(tr.doc, pos));
    this.args.view.dispatch(tr);

    if (forceFocus) {
      this.args.view.focus();
    }
  }

  @action
  setupImage(element) {
    this.image = element;
  }

  @action
  scaleDown() {
    const currentScale = this.args.node.attrs.scale ?? 100;
    const newScale = Math.max(MIN_SCALE, currentScale - SCALE_STEP);
    this.scaleImage(newScale);
  }

  @action
  scaleUp() {
    const currentScale = this.args.node.attrs.scale ?? 100;
    const newScale = Math.min(MAX_SCALE, currentScale + SCALE_STEP);
    this.scaleImage(newScale);
  }

  @action
  scaleImage(scale) {
    const pos = this.args.getPos();
    const tr = this.args.view.state.tr;

    if (!this.args.node.attrs.width || !this.args.node.attrs.height) {
      const dimensions = this.maxDimensions;
      if (dimensions) {
        tr.setNodeAttribute(pos, "width", dimensions.width);
        tr.setNodeAttribute(pos, "height", dimensions.height);
      }
    }

    tr.setNodeAttribute(pos, "scale", scale);
    tr.setSelection(NodeSelection.create(tr.doc, pos));
    this.args.view.dispatch(tr);
  }

  selectNode() {
    this.image.classList.add("ProseMirror-selectednode");

    if (!this.isPlaceholder) {
      this.showToolbar();
      this.showAltText();
    }
  }

  deselectNode() {
    this.image.classList.remove("ProseMirror-selectednode");

    if (!this.isPlaceholder) {
      this.closeMenus();
    }
  }

  closeMenus() {
    this.menuInstance?.close();
    this.menuInstance = null;
    this.altMenuInstance?.close();
    this.altMenuInstance = null;
  }

  @action
  addToGrid() {
    const pos = this.args.getPos();
    const view = this.args.view;
    const { state } = view;
    const imageNode = this.args.node;

    const existingGrid = this.#findNearbyGrid(pos);

    if (existingGrid) {
      this.#addToExistingGrid(existingGrid, pos, imageNode, state, view);
    } else {
      const $pos = state.doc.resolve(pos);

      this.#createNewGrid(
        pos,
        imageNode,
        this.#isImageOnlyChildInParagraph($pos),
        state,
        view
      );
    }
  }

  @action
  moveOutsideGrid() {
    if (!this.isInGrid) {
      return;
    }

    const pos = this.args.getPos();
    const view = this.args.view;
    const { state } = view;
    const { tr } = state;
    const imageNode = this.args.node;

    const $pos = state.doc.resolve(pos);
    let gridDepth = null;
    let gridPos = null;

    for (let depth = $pos.depth; depth >= 0; depth--) {
      if ($pos.node(depth).type.name === "grid") {
        gridDepth = depth;
        gridPos = $pos.start(depth);
        break;
      }
    }

    if (gridDepth === null) {
      return;
    }

    const gridNode = $pos.node(gridDepth);

    const willGridBeEmpty =
      gridNode.childCount === 1 &&
      gridNode.firstChild.type.name === "paragraph" &&
      gridNode.firstChild.content.size === 1 &&
      gridNode.firstChild.firstChild.type.name === "image";

    const gridEndPos = gridPos + gridNode.nodeSize - 1;
    const paragraphWithImage = state.schema.nodes.paragraph.create(
      null,
      imageNode
    );

    if (willGridBeEmpty) {
      tr.replaceWith(
        gridPos - 1,
        gridPos + gridNode.nodeSize,
        paragraphWithImage
      );
      tr.setSelection(NodeSelection.create(tr.doc, gridPos)).scrollIntoView();
    } else {
      tr.delete(pos - 1, pos + 1);

      const adjustedGridEndPos = tr.mapping.map(gridEndPos);
      tr.insert(adjustedGridEndPos, paragraphWithImage);

      const newImagePos = adjustedGridEndPos + 1; // Insert position + paragraph boundary
      tr.setSelection(
        NodeSelection.create(tr.doc, newImagePos)
      ).scrollIntoView();
    }

    view.dispatch(tr);
  }

  onUploadProgress(percentage) {
    this.uploadProgress = percentage;
  }

  @action
  cancelUpload(event) {
    event.preventDefault();
    event.stopPropagation();
    this.appEvents.trigger("composer:cancel-upload", {
      fileId: this.args.node.attrs.title,
    });
  }

  @action
  updateImageLoaded() {
    this.imageLoaded = true;
    this.#setDimensionsForScale();
  }

  @action
  handleImageMouseDown(event) {
    // keep the alt input focused so handleImageClick treats this click as
    // a dismissal — ProseMirror also ignores default-prevented events
    if (event.button === 0 && this.altInputHasFocus) {
      event.preventDefault();
    }
  }

  @action
  async handleImageClick(event) {
    if (this.altInputHasFocus) {
      event.preventDefault();
      this.args.view.focus();
      return;
    }

    if (this.image.classList.contains("ProseMirror-selectednode")) {
      event?.preventDefault();
      event?.stopPropagation();

      // image nodes also hold videos and audio; only rendered images belong in the gallery
      const { view } = this.args;
      const slides = [];
      view.state.doc.descendants((node, pos) => {
        if (node.type.name !== "image") {
          return;
        }

        const element = view.nodeDOM(pos)?.querySelector(":scope > img");
        if (element) {
          slides.push({ src: node.attrs.src, element });
        }
      });

      await openLightbox(slides, {
        index: slides.findIndex((slide) => slide.element === this.image),
      });

      const pos = this.args.getPos();
      if (pos !== null && pos >= 0) {
        const tr = this.args.view.state.tr.setSelection(
          NodeSelection.create(this.args.view.state.doc, pos)
        );
        this.args.view.dispatch(tr);
      }
    }
  }

  // Scaling before the image loads can't read its natural size, and the
  // markdown only keeps a scale alongside width and height.
  #setDimensionsForScale() {
    const { scale, width, height } = this.args.node.attrs;
    if (!scale || (width && height)) {
      return;
    }

    const pos = this.args.getPos();
    const dimensions = this.maxDimensions;
    if (pos === undefined || !dimensions) {
      return;
    }

    const tr = this.args.view.state.tr;
    tr.setNodeAttribute(pos, "width", dimensions.width);
    tr.setNodeAttribute(pos, "height", dimensions.height);
    tr.setMeta("addToHistory", false);
    this.args.view.dispatch(tr);
  }

  #addToExistingGrid(existingGrid, pos, imageNode, state, view) {
    const { node: gridNode, pos: gridPos, direction } = existingGrid;
    const tr = state.tr;

    const paragraphWithImage = state.schema.nodes.paragraph.create(
      null,
      imageNode
    );
    let insertPos;

    if (direction === GRID_ADD_DIRECTION_END) {
      // Insert at the end of the grid
      insertPos = gridPos + gridNode.nodeSize - 2;
      tr.insert(insertPos, paragraphWithImage);
      const adjustedPos = pos + paragraphWithImage.nodeSize; // Account for the insertion
      tr.delete(adjustedPos, adjustedPos + 1);

      // if empty paragraph is left at adjustedPos, remove it explicitly
      const $adjustedPos = tr.doc.resolve(adjustedPos);
      if (
        $adjustedPos.parent.type.name === "paragraph" &&
        $adjustedPos.parent.content.size === 0
      ) {
        tr.delete(adjustedPos - 1, adjustedPos);
      }

      const newImagePos = insertPos + 1; // Insert position + paragraph boundary
      tr.setSelection(
        NodeSelection.create(tr.doc, newImagePos)
      ).scrollIntoView();
    } else {
      // Insert at the beginning of the grid
      tr.insert(gridPos, paragraphWithImage);
      tr.delete(pos, pos + 1);

      let imagePos = gridPos;

      const $pos = tr.doc.resolve(pos);
      if (
        $pos.parent.type.name === "paragraph" &&
        $pos.parent.content.size === 0
      ) {
        tr.delete(pos - 1, pos);
        imagePos -= 2;
      }

      tr.setSelection(NodeSelection.create(tr.doc, imagePos)).scrollIntoView();
    }

    view.dispatch(tr);
  }

  #createNewGrid(pos, imageNode, isOnlyChildInParagraph, state, view) {
    const tr = state.tr;
    const gridNode = state.schema.nodes.grid.create(
      null,
      state.schema.nodes.paragraph.create(null, imageNode)
    );

    let gridStartPos;
    if (isOnlyChildInParagraph) {
      tr.replaceWith(pos - 1, pos + 1, gridNode);
      gridStartPos = pos - 1;
    } else {
      tr.replaceWith(pos, pos + 1, gridNode);
      gridStartPos = pos;
    }

    // Select the image inside the new grid: grid + paragraph + image
    // Structure: grid(1) > paragraph(1) > image
    const imagePos = gridStartPos + 2; // Skip grid node boundary and paragraph node boundary
    tr.setSelection(NodeSelection.create(tr.doc, imagePos)).scrollIntoView();

    view.dispatch(tr);
  }

  /**
   * Check if the image at the resolved position is the only child in its paragraph.
   * Uses position-based API for reliable detection instead of direct node comparison.
   *
   * @param {import("prosemirror-model").ResolvedPos} $pos - The resolved position of the image
   * @returns {boolean} True if the image is the only child in a paragraph
   */
  #isImageOnlyChildInParagraph($pos) {
    const parent = $pos.parent;

    // Must be in a paragraph
    if (parent.type.name !== "paragraph") {
      return false;
    }

    // Paragraph must have exactly one child
    if (parent.childCount !== 1) {
      return false;
    }

    // The single child must be an image at the current position
    const index = $pos.index();
    const childAtIndex = parent.child(index);

    return childAtIndex.type.name === "image";
  }

  #findNearbyGrid(pos) {
    const { state } = this.args.view;
    const $pos = state.doc.resolve(pos);

    // Find the block containing the image (paragraph)
    let blockDepth = $pos.depth;
    while (blockDepth > 0 && $pos.node(blockDepth).type.name !== "paragraph") {
      blockDepth--;
    }

    if (blockDepth === 0) {
      return null;
    }

    const blockPos = $pos.start(blockDepth);
    const blockNode = $pos.node(blockDepth);
    const blockParent = $pos.node(blockDepth - 1);
    const blockIndex = $pos.index(blockDepth - 1);

    // Check if left sibling is a grid
    if (blockIndex > 0) {
      const leftNode = blockParent.child(blockIndex - 1);
      if (leftNode.type.name === "grid") {
        return {
          node: leftNode,
          pos: blockPos - leftNode.nodeSize,
          direction: GRID_ADD_DIRECTION_END,
        };
      }
    }

    // Check if right sibling is a grid
    if (blockIndex < blockParent.childCount - 1) {
      const rightNode = blockParent.child(blockIndex + 1);
      if (rightNode.type.name === "grid") {
        return {
          node: rightNode,
          pos: blockPos + blockNode.nodeSize,
          direction: GRID_ADD_DIRECTION_START,
        };
      }
    }

    return null;
  }

  #saveAltTextFromModal(imageNode, altText) {
    const { view } = this.args;

    if (this.isDestroying || !view.editable) {
      return false;
    }

    const pos = this.args.getPos();
    const node = pos == null ? null : view.state.doc.nodeAt(pos);
    if (!node) {
      return false;
    }

    const isResolvedUpload =
      imageNode.attrs.originalSrc?.startsWith("upload://") &&
      node.type === imageNode.type &&
      Object.entries(imageNode.attrs).every(
        ([key, value]) => key === "src" || node.attrs[key] === value
      );

    if (node !== imageNode && !isResolvedUpload) {
      return false;
    }

    this.saveAltText(altText);
    return true;
  }

  <template>
    <img
      alt={{@node.attrs.alt}}
      data-orig-src={{@node.attrs.originalSrc}}
      data-placeholder={{@node.attrs.placeholder}}
      data-scale={{@node.attrs.scale}}
      data-thumbnail={{if (eq @node.attrs.extras "thumbnail") "true"}}
      height={{@node.attrs.height}}
      role="button"
      src={{@node.attrs.src}}
      style={{this.imageStyle}}
      title={{@node.attrs.title}}
      width={{@node.attrs.width}}
      {{didInsert this.setupImage}}
      {{on "load" this.updateImageLoaded}}
      {{! eslint-disable ember/template-no-pointer-down-event-binding }}
      {{on "mousedown" this.handleImageMouseDown}}
      {{on "click" this.handleImageClick}}
    />
    {{#if this.isPlaceholder}}
      <span class="upload-placeholder__overlay">
        <span
          class="upload-placeholder__progress"
        >{{this.uploadProgress}}%</span>
        <button
          aria-label={{i18n "cancel"}}
          class="upload-placeholder__cancel btn-transparent no-text"
          contenteditable="false"
          title={{i18n "cancel"}}
          {{on "click" this.cancelUpload}}
        >{{icon "xmark"}}</button>
      </span>
    {{/if}}
  </template>
}
