import { setBlockType, toggleMark } from "prosemirror-commands";
import { GapCursor } from "prosemirror-gapcursor";
import { highlightPlugin } from "prosemirror-highlightjs";
import { schema as markdownSchema } from "prosemirror-markdown";
import { Fragment, Slice } from "prosemirror-model";
import {
  NodeSelection,
  Plugin,
  PluginKey,
  Selection,
  TextSelection,
} from "prosemirror-state";
import { ReplaceAroundStep } from "prosemirror-transform";
import PreviewNodeView, {
  previewNodeViewFor,
} from "discourse/components/composer/preview-node-view";
import { ensureHighlightJs } from "discourse/lib/highlight-syntax";
import { createAiBadge } from "../lib/ai-badge.js";
import BlockBoundarySelection from "../lib/block-boundary-selection.js";
import GlimmerNodeView from "../lib/glimmer-node-view.js";
import { getCodeFenceInfo } from "../lib/markdown-it.js";
import { atBlockStart } from "../lib/plugin-utils.js";

const INDENT = "  ";

const PLAIN_TEXT_LANGS = ["auto", "text", "pre", "plain"];

const previewKey = new PluginKey("code-block-preview");

function buildPreviewRegistry(extensions) {
  const previews = new Map();

  for (const { codeBlockPreviews } of extensions) {
    for (const [name, component] of Object.entries(codeBlockPreviews ?? {})) {
      const language = name.toLowerCase();

      if (previews.has(language) && previews.get(language) !== component) {
        // eslint-disable-next-line no-console
        console.warn(
          `Multiple code block previews registered for "${language}"; the last registration wins`
        );
      }

      previews.set(language, component);
    }
  }

  return previews;
}

function previewRegistry(state) {
  return previewKey.getState(state)?.previews;
}

function paramsLanguage(params) {
  // Preview names can contain punctuation the highlighting parser rejects.
  const language =
    getCodeFenceInfo(params)?.tag ?? params?.trim().match(/^\S+/)?.[0];
  return language?.toLowerCase();
}

function previewComponentForParams(params, previews) {
  return previews?.get(paramsLanguage(params));
}

function isAiGenerated(params) {
  return getCodeFenceInfo(params)?.attributes.ai === "true";
}

function syncAiBadge(dom, params, badge) {
  if (isAiGenerated(params)) {
    if (!badge) {
      dom.setAttribute("data-code-ai", "true");
      badge = createAiBadge();
      dom.prepend(badge);
    }
    return badge;
  }

  if (badge) {
    dom.removeAttribute("data-code-ai");
    badge.remove();
  }
}

function selectedCodeLines(state) {
  const { selection } = state;
  if (
    !(selection instanceof TextSelection) ||
    selection.empty ||
    selection.$from.parent !== selection.$to.parent ||
    !selection.$from.parent.type.spec.code
  ) {
    return;
  }

  const codeBlock = selection.$from.parent;
  const blockStart = selection.$from.start();
  const from = selection.from - blockStart;
  const to = selection.to - blockStart;
  const text = codeBlock.textContent;
  const firstLineStart = text.lastIndexOf("\n", from - 1) + 1;
  const effectiveTo = text[to - 1] === "\n" ? to - 1 : to;
  const lineStarts = [firstLineStart];

  let nextLineStart = text.indexOf("\n", firstLineStart) + 1;
  while (nextLineStart > 0 && nextLineStart <= effectiveTo) {
    lineStarts.push(nextLineStart);
    nextLineStart = text.indexOf("\n", nextLineStart) + 1;
  }

  return { blockStart, lineStarts, text };
}

function indentCodeBlock(outdent = false) {
  return (state, dispatch) => {
    const selectedLines = selectedCodeLines(state);
    if (!selectedLines) {
      return false;
    }

    if (!dispatch) {
      return true;
    }

    const { blockStart, lineStarts, text } = selectedLines;
    const tr = state.tr;

    for (const lineStart of lineStarts.reverse()) {
      const pos = blockStart + lineStart;
      if (outdent) {
        const line = text.slice(lineStart);
        const spaces = line.startsWith(INDENT)
          ? INDENT.length
          : Number(line.startsWith(" "));
        if (spaces) {
          tr.delete(pos, pos + spaces);
        }
      } else {
        tr.insertText(INDENT, pos);
      }
    }

    if (tr.docChanged) {
      tr.setSelection(state.selection.map(tr.doc, tr.mapping));
      dispatch(tr.scrollIntoView());
    }

    return true;
  };
}

class CodeBlockWithLangSelectorNodeView {
  #aiBadge;
  #select;

  #changeLanguage = (event) => {
    const pos = this.getPos();

    if (pos === undefined) {
      return;
    }

    const { params } = this.node.attrs;
    const options =
      getCodeFenceInfo(params)?.options ?? params.trim().replace(/^\S+\s*/, "");
    const language =
      event.target.value ||
      (options && !isAiGenerated(` ${options}`) ? "auto" : "");
    const tr = this.view.state.tr.setNodeMarkup(pos, null, {
      params: options ? `${language} ${options}` : language,
    });

    if (previewComponentForParams(language, previewRegistry(this.view.state))) {
      tr.setMeta(previewKey, { openSourceFor: tr.doc.nodeAt(pos) });
      if (this.view.state.selection.$head.parent !== this.node) {
        tr.setSelection(TextSelection.create(tr.doc, pos + 1));
      }
    }

    this.view.dispatch(tr);
  };

  constructor(node, view, getPos, highlightJsPath) {
    this.node = node;
    this.view = view;
    this.getPos = getPos;

    const code = document.createElement("code");
    const pre = document.createElement("pre");
    pre.appendChild(code);

    this.dom = pre;
    this.contentDOM = code;

    this.#aiBadge = syncAiBadge(this.dom, node.attrs.params, this.#aiBadge);
    // Plain code may not get a node view update when highlighting loads.
    ensureHighlightJs(highlightJsPath).then((hljs) => {
      if (this.getPos() !== undefined) {
        this.#appendSelect(hljs);
      }
    });
  }

  update(node) {
    if (node.type !== this.node.type) {
      return false;
    }

    const markupChanged = !this.node.sameMarkup(node);
    this.node = node;
    if (markupChanged) {
      this.#aiBadge = syncAiBadge(this.dom, node.attrs.params, this.#aiBadge);
      this.#updateLanguage();
    }
    return true;
  }

  destroy() {
    this.#select?.removeEventListener("change", this.#changeLanguage);
  }

  ignoreMutation(mutation) {
    return (
      mutation.type !== "selection" &&
      !this.contentDOM.contains(mutation.target)
    );
  }

  #appendSelect(hljs) {
    const select = document.createElement("select");
    select.contentEditable = false;
    select.addEventListener("change", this.#changeLanguage);
    select.classList.add("code-language-select");

    const languages = [
      ...new Set([
        ...hljs.listLanguages(),
        ...(previewRegistry(this.view.state)?.keys() ?? []),
      ]),
    ].sort((a, b) => a.localeCompare(b));

    select.appendChild(document.createElement("option"));

    languages.forEach((lang) => {
      const option = document.createElement("option");
      option.textContent = lang;
      select.appendChild(option);
    });

    this.#select = select;
    this.#updateLanguage();
    this.dom.appendChild(select);
  }

  #updateLanguage() {
    if (!this.#select) {
      return;
    }

    const { params } = this.node.attrs;
    const language = previewComponentForParams(
      params,
      previewRegistry(this.view.state)
    )
      ? paramsLanguage(params)
      : (getCodeFenceInfo(params)?.tag ?? params);
    this.#select.firstChild.textContent = "";
    this.#select.value = language;
    if (this.#select.selectedIndex === -1) {
      this.#select.firstChild.textContent = language;
      this.#select.selectedIndex = 0;
    }
  }
}

function previewCodeBlockView(pluginParams) {
  return (node, view, getPos) => {
    const previews = previewRegistry(view.state);
    const nodeView = new GlimmerNodeView({
      node,
      view,
      getPos,
      pluginParams,
      component: PreviewNodeView,
      name: "code-block-preview",
      hasContent: true,
      options: {
        get preview() {
          return previewComponentForParams(
            nodeView.node.firstChild.attrs.params,
            previews
          );
        },
        previewNode: (wrapper) => wrapper.firstChild,
        startWithSource:
          textSelectionEndpoints(view.state.selection).some(
            ($pos) => $pos.parent === node.firstChild
          ) ||
          previewKey.getState(view.state)?.openSourceFor === node.firstChild,
      },
    });
    const update = nodeView.update.bind(nodeView);
    let badge = syncAiBadge(nodeView.dom, node.firstChild.attrs.params);
    nodeView.dom.dataset.language = paramsLanguage(
      node.firstChild.attrs.params
    );
    nodeView.update = (updatedNode) => {
      if (updatedNode.type !== node.type) {
        return false;
      }

      nodeView.dom.dataset.language = paramsLanguage(
        updatedNode.firstChild.attrs.params
      );
      badge = syncAiBadge(
        nodeView.dom,
        updatedNode.firstChild.attrs.params,
        badge
      );
      return update(updatedNode);
    };
    return nodeView;
  };
}

function textSelectionEndpoints(selection) {
  if (!(selection instanceof TextSelection)) {
    return [];
  }
  return selection.empty
    ? [selection.$head]
    : [selection.$anchor, selection.$head];
}

function previewBoundary(view, $pos, direction) {
  const wrapper = view.state.schema.nodes.preview_code_block;
  for (let depth = $pos.depth; depth > 0; depth--) {
    if ($pos.node(depth).type === wrapper) {
      const before = $pos.before(depth);
      if (!previewNodeViewFor(view.nodeDOM(before))?.showingSource) {
        return view.state.doc.resolve(
          direction < 0 ? before : $pos.after(depth)
        );
      }
      break;
    }
  }
  return $pos;
}

function previewRange(view, $anchor, $head) {
  if ($anchor.pos === $head.pos) {
    return null;
  }

  const direction = $anchor.pos < $head.pos ? 1 : -1;
  const anchor = previewBoundary(view, $anchor, -direction);
  const head = previewBoundary(view, $head, direction);
  const [$from, $to] = direction < 0 ? [head, anchor] : [anchor, head];
  const wrapper = view.state.schema.nodes.preview_code_block;

  if ($from.nodeAfter?.type !== wrapper && $to.nodeBefore?.type !== wrapper) {
    return null;
  }

  const selection = TextSelection.between(anchor, head);
  if (selection.from <= $from.pos && selection.to >= $to.pos) {
    return selection;
  }
  return BlockBoundarySelection.between(anchor, head);
}

/**
 * @param {import("prosemirror-model").Node} doc
 * @param {number} pos
 */
export function selectionAfterPreview(doc, pos) {
  const $after = doc.resolve(pos);
  return GapCursor.valid($after)
    ? new GapCursor($after)
    : (Selection.findFrom($after, 1) ?? Selection.near($after));
}

function previewPlugin({ extensions }) {
  const previews = buildPreviewRegistry(extensions);

  return new Plugin({
    key: previewKey,
    state: {
      init: () => ({ previews }),
      apply(tr, value) {
        const meta = tr.getMeta(previewKey);
        return meta ? { previews, openSourceFor: meta.openSourceFor } : value;
      },
    },
    view: () => ({
      update(view) {
        for (const $pos of textSelectionEndpoints(view.state.selection)) {
          if (
            $pos.depth > 1 &&
            $pos.node(-1).type === view.state.schema.nodes.preview_code_block
          ) {
            // Undo can restore a selection in source that is currently hidden.
            previewNodeViewFor(
              view.nodeDOM($pos.before($pos.depth - 1))
            )?.revealSource();
          }
        }
      },
    }),
    props: {
      createSelectionBetween: previewRange,
      handleKeyDown(view, event) {
        const currentRange = view.state.selection;
        if (
          !(currentRange instanceof BlockBoundarySelection) ||
          !event.shiftKey ||
          event.altKey ||
          event.ctrlKey ||
          event.metaKey
        ) {
          return false;
        }

        const movement = {
          ArrowLeft: ["left", "character"],
          ArrowRight: ["right", "character"],
          ArrowUp: ["backward", "line"],
          ArrowDown: ["forward", "line"],
        }[event.key];
        const selection = view.dom.ownerDocument.getSelection();
        if (!movement || !selection?.modify) {
          return false;
        }

        // Let the browser move the focus along the rendered text, including RTL.
        selection.modify("extend", ...movement);
        if (view.dom.contains(selection.focusNode)) {
          // The browser may move a non-text anchor into the neighboring
          // paragraph when it extends the selection. Keep the model's anchor.
          const $head = view.state.doc.resolve(
            view.posAtDOM(selection.focusNode, selection.focusOffset)
          );
          const range =
            previewRange(view, currentRange.$anchor, $head) ??
            TextSelection.between(currentRange.$anchor, $head);
          view.dispatch(view.state.tr.setSelection(range).scrollIntoView());
        }
        return true;
      },
    },
    appendTransaction(transactions, _oldState, state) {
      if (
        !transactions.some((tr) => tr.docChanged) ||
        (!previews.size &&
          !transactions.some((tr) =>
            ["paste", "drop"].includes(tr.getMeta("uiEvent"))
          ))
      ) {
        return null;
      }

      const { code_block: codeBlock, preview_code_block: wrapper } =
        state.schema.nodes;
      const tr = state.tr;
      const changes = [];
      state.doc.descendants((node, pos, parent, index) => {
        if (node.type === wrapper) {
          if (
            !previewComponentForParams(node.firstChild.attrs.params, previews)
          ) {
            changes.push(unwrapCodeBlockPreview(node, pos));
          }
          return false;
        }

        if (node.type === codeBlock) {
          if (
            previewComponentForParams(node.attrs.params, previews) &&
            parent.canReplaceWith(index, index + 1, wrapper)
          ) {
            changes.push(
              new ReplaceAroundStep(
                pos,
                pos + node.nodeSize,
                pos,
                pos + node.nodeSize,
                new Slice(Fragment.from(wrapper.create()), 0, 0),
                1,
                true
              )
            );
          }
          return false;
        }

        return !node.isTextblock;
      });

      // Wrap rather than replace the child so selections and history map
      // through code fences as they gain or lose a preview.
      for (const step of changes.reverse()) {
        tr.step(step);
      }

      const { $cursor } = tr.selection;
      if (
        tr.docChanged &&
        $cursor?.depth > 1 &&
        $cursor.node(-1).type === wrapper &&
        $cursor.parent.content.size &&
        $cursor.parent !== previewKey.getState(state)?.openSourceFor
      ) {
        tr.setSelection(
          selectionAfterPreview(tr.doc, $cursor.after($cursor.depth - 1))
        );
      } else if (
        transactions.some((transaction) => transaction.getMeta("paste")) &&
        tr.selection instanceof NodeSelection &&
        tr.selection.node.type === wrapper
      ) {
        tr.setSelection(selectionAfterPreview(tr.doc, tr.selection.to));
      }
      return tr.docChanged || tr.selectionSet ? tr : null;
    },
  });
}

function unwrapCodeBlockPreview(node, pos) {
  const end = pos + node.nodeSize;
  return new ReplaceAroundStep(
    pos,
    end,
    pos + 1,
    end - 1,
    Slice.empty,
    0,
    true
  );
}

export function unsetPreviewCodeBlock(state, dispatch) {
  if (dispatch) {
    const { $from } = state.selection;
    const tr = state.tr.step(
      unwrapCodeBlockPreview($from.node(-1), $from.before(-1))
    );
    dispatch(
      tr
        .setBlockType(
          tr.selection.from,
          tr.selection.to,
          state.schema.nodes.paragraph
        )
        .scrollIntoView()
    );
  }
  return true;
}

function selectAdjacentPreview(state, dispatch, direction) {
  const { $cursor } = state.selection;
  const wrapper = state.schema.nodes.preview_code_block;
  if (!$cursor || !wrapper) {
    return false;
  }

  for (let depth = $cursor.depth - 1; depth >= 0; depth--) {
    if ($cursor.node(depth + 1).type.spec.isolating) {
      return false;
    }

    const before = direction < 0;
    const pos = before ? $cursor.before(depth + 1) : $cursor.after(depth + 1);
    const $boundary = state.doc.resolve(pos);
    let neighbor = before ? $boundary.nodeBefore : $boundary.nodeAfter;
    if (!neighbor) {
      continue;
    }

    let targetPos = before ? pos - neighbor.nodeSize : pos;
    while (neighbor.type !== wrapper) {
      if (neighbor.isTextblock || neighbor.type.spec.isolating) {
        return false;
      }
      const child = before ? neighbor.lastChild : neighbor.firstChild;
      if (!child) {
        return false;
      }
      targetPos += before ? neighbor.nodeSize - child.nodeSize - 1 : 1;
      neighbor = child;
    }

    dispatch?.(
      state.tr
        .setSelection(NodeSelection.create(state.doc, targetPos))
        .scrollIntoView()
    );
    return true;
  }
  return false;
}

export function selectPreviousCodeBlockPreview(state, dispatch, view) {
  return (
    !!atBlockStart(state, view) && selectAdjacentPreview(state, dispatch, -1)
  );
}

export function selectNextCodeBlockPreview(state, dispatch, view) {
  const { $cursor } = state.selection;
  return (
    !!$cursor &&
    (view
      ? view.endOfTextblock("forward", state)
      : $cursor.parentOffset === $cursor.parent.content.size) &&
    selectAdjacentPreview(state, dispatch, 1)
  );
}

function arrowSelectsPreview(direction) {
  return (state, dispatch, view) => {
    const { $cursor } = state.selection;
    if (!$cursor?.depth || !view) {
      return false;
    }

    if (direction === "up" || direction === "down") {
      const next = direction === "up" ? -1 : 1;
      if (!view.endOfTextblock(direction, state)) {
        const cursor = view.coordsAtPos($cursor.pos);
        const edge = view.coordsAtPos(
          next < 0 ? $cursor.start() : $cursor.end(),
          -next
        );
        if (cursor.bottom <= edge.top || cursor.top >= edge.bottom) {
          return false;
        }
      }
      return selectAdjacentPreview(state, dispatch, next);
    }

    const { parentOffset, parent } = $cursor;
    if (parentOffset !== 0 && parentOffset !== parent.content.size) {
      return false;
    }
    if (parent.content.size && view.endOfTextblock(direction, state)) {
      return selectAdjacentPreview(
        state,
        dispatch,
        parentOffset === 0 ? -1 : 1
      );
    }
    const block = view.nodeDOM($cursor.before());
    const rtl =
      getComputedStyle(block instanceof Element ? block : view.dom)
        .direction === "rtl";
    const next = (direction === "left") === rtl ? 1 : -1;
    const edge = next < 0 ? 0 : parent.content.size;
    if (parentOffset === edge) {
      return selectAdjacentPreview(state, dispatch, next);
    }
    return false;
  };
}

export function exitPreviewCodeBlock(state, dispatch) {
  const { $head, $anchor } = state.selection;
  const { paragraph, preview_code_block: wrapper } = state.schema.nodes;
  if (
    !paragraph ||
    $head.depth < 2 ||
    !$head.sameParent($anchor) ||
    $head.node(-1).type !== wrapper ||
    !$head
      .node(-2)
      .canReplaceWith($head.indexAfter(-2), $head.indexAfter(-2), paragraph)
  ) {
    return false;
  }

  if (dispatch) {
    const after = $head.after(-1);
    const tr = state.tr.insert(after, paragraph.create());
    dispatch(
      tr.setSelection(TextSelection.create(tr.doc, after + 1)).scrollIntoView()
    );
  }
  return true;
}

function convertCodeBlockToParagraphs(schema) {
  return (editorState, dispatch) => {
    const { selection } = editorState;
    const nodeSelected = selection instanceof NodeSelection;
    const wrapper = schema.nodes.preview_code_block;
    const { $from } = selection;
    const enclosingPreview = $from.depth > 1 && $from.node(-1).type === wrapper;
    const codeBlock = nodeSelected ? selection.node : $from.parent;
    const codeText = codeBlock.textContent;

    // Split by \n\n to create multiple paragraphs
    const paragraphs = codeText
      .split("\n\n")
      .filter((text) => text.trim() !== "");

    if (dispatch) {
      const depth = $from.depth - Number(enclosingPreview);
      const startPos = nodeSelected ? selection.from : $from.before(depth);
      const endPos = nodeSelected ? selection.to : $from.after(depth);

      // Create paragraph nodes
      const paragraphNodes = paragraphs.length
        ? paragraphs.map((text) =>
            schema.nodes.paragraph.create(null, schema.text(text))
          )
        : [schema.nodes.paragraph.create()];

      const tr = editorState.tr.replaceWith(startPos, endPos, paragraphNodes);

      // Select all the resulting paragraphs for easy back-and-forth toggling
      const newEndPos =
        startPos +
        paragraphNodes.reduce((size, node) => size + node.nodeSize, 0);
      tr.setSelection(TextSelection.create(tr.doc, startPos, newEndPos));

      dispatch(tr);
    }
    return true;
  };
}

function isBlockLevelSelection(selection) {
  // Check if we have multiple paragraphs selected or document-level selection
  const hasMultipleBlocks =
    selection.$from.parent !== selection.$to.parent ||
    selection.$from.parent.type.name === "doc";

  // Check if selection encompasses entire block including block boundaries
  const isFullBlockSelection =
    selection.$from.parent === selection.$to.parent &&
    selection.from === selection.$from.start() - 1 &&
    selection.to === selection.$to.end() + 1;

  return hasMultipleBlocks || isFullBlockSelection;
}

const LANGUAGE_CLASS = /^lang(?:uage)?-(.+)$/;

function codeBlockLanguage(...elements) {
  for (const element of elements) {
    for (const className of element.classList) {
      const language = className.match(LANGUAGE_CLASS)?.[1];
      // `auto` is a request to autodetect, not a language
      if (language && language !== "auto") {
        return language;
      }
    }
  }
}

export function normalizeCodeBlocks(doc) {
  let changed = false;

  for (const code of doc.querySelectorAll("pre > code")) {
    const pre = code.parentElement;

    if (!pre.hasAttribute("data-params")) {
      const language = codeBlockLanguage(code, pre, pre.parentElement);
      if (language) {
        pre.setAttribute("data-params", language);
        changed = true;
      }
    }

    const lines = [...code.childNodes];
    if (
      !lines.length ||
      !lines.every(
        (line) => line.nodeName === "DIV" && line.lastChild?.nodeName === "BR"
      )
    ) {
      continue;
    }

    // The final break ends the last line; keeping it would add a blank one.
    lines.at(-1).lastChild.remove();

    // Each line already has an explicit break; block wrappers would split the code block.
    for (const line of lines) {
      line.replaceWith(...line.childNodes);
    }
    changed = true;
  }

  return changed;
}

function convertSelectionToCodeBlock(schema) {
  return (editorState, dispatch) => {
    const { from, to } = editorState.selection;
    // Extract plain text with proper block separators
    const textContent =
      editorState.doc.textBetween(
        from,
        to,
        "\n\n",
        (node) => node.type.spec.leafText?.(node) ?? "\n"
      ) || "code";

    const codeBlock = schema.nodes.code_block.create(
      {},
      schema.text(textContent)
    );

    if (dispatch) {
      const tr = editorState.tr.replaceWith(from, to, codeBlock);
      // Select the entire internal content of the newly created code block
      const codeBlockStart = from + 1;
      const codeBlockEnd = codeBlockStart + codeBlock.content.size;
      tr.setSelection(
        TextSelection.create(tr.doc, codeBlockStart, codeBlockEnd)
      );
      dispatch(tr);
    }
    return true;
  };
}

/** @type {RichEditorExtension} */
const extension = {
  markdownItRules: ["fence"],
  nodeSpec: {
    code_block: {
      createGapCursor: true,
      ...markdownSchema.nodes.code_block.spec,
      parseDOM: [
        {
          tag: "pre",
          preserveWhitespace: "full",
          getAttrs(dom) {
            let params = dom.getAttribute("data-params") || "";
            if (
              dom.getAttribute("data-code-ai") === "true" &&
              !isAiGenerated(params)
            ) {
              params = params.trim();
              params += /\s/.test(params) ? ",ai" : " ai";
            }
            return { params };
          },
        },
      ],
      toDOM(node) {
        const spec = markdownSchema.nodes.code_block.spec.toDOM(node);
        if (isAiGenerated(node.attrs.params)) {
          spec[1]["data-code-ai"] = "true";
        }
        return spec;
      },
    },
    preview_code_block: {
      group: "block",
      content: "code_block",
      atom: true,
      defining: true,
      isolating: true,
      isPreviewBlock: () => true,
      toDOM: () => ["div", 0],
    },
  },
  serializeNode: {
    preview_code_block(state, node) {
      state.render(node.firstChild, node, 0);
    },
  },
  nodeViews: {
    code_block:
      ({ getContext }) =>
      (node, view, getPos) =>
        new CodeBlockWithLangSelectorNodeView(
          node,
          view,
          getPos,
          getContext().session.highlightJsPath
        ),
    preview_code_block: previewCodeBlockView,
  },
  transformParsedHTML: normalizeCodeBlocks,
  keymap: () => ({
    Tab: indentCodeBlock(),
    "Shift-Tab": indentCodeBlock(true),
    ArrowLeft: arrowSelectsPreview("left"),
    ArrowRight: arrowSelectsPreview("right"),
    ArrowUp: arrowSelectsPreview("up"),
    ArrowDown: arrowSelectsPreview("down"),
  }),
  commands: ({ schema }) => ({
    formatCode() {
      return (state, dispatch) => {
        const { selection } = state;

        const selectedNode =
          selection instanceof NodeSelection
            ? selection.node
            : selection.$from.parent;

        if (
          selectedNode.type === schema.nodes.code_block ||
          selectedNode.type === schema.nodes.preview_code_block
        ) {
          return convertCodeBlockToParagraphs(schema)(state, dispatch);
        }

        // Case 2: Empty selection
        if (selection.empty) {
          const isEmptyBlock = selection.$from.parent.content.size === 0;
          const command = isEmptyBlock
            ? setBlockType(schema.nodes.code_block)
            : toggleMark(schema.marks.code);
          return command(state, dispatch);
        }

        // Case 3: Block selection or a selection containing a line break
        if (
          isBlockLevelSelection(selection) ||
          state.doc
            .textBetween(selection.from, selection.to, "\n", (node) =>
              node.type === schema.nodes.hard_break ? "\n" : ""
            )
            .includes("\n")
        ) {
          return convertSelectionToCodeBlock(schema)(state, dispatch);
        }

        // Case 4: Inline text selection - toggle code mark
        return toggleMark(schema.marks.code)(state, dispatch);
      };
    },
  }),
  plugins: [
    previewPlugin,
    () =>
      new Plugin({
        props: {
          transformPastedHTML(html) {
            const doc = new DOMParser().parseFromString(html, "text/html");
            return normalizeCodeBlocks(doc) ? doc.body.innerHTML : html;
          },
        },
      }),
    async ({ getContext }) => {
      const { session, siteSettings } = getContext();

      // Autodetection can hang the browser (https://github.com/b-kelly/prosemirror-highlightjs/issues/21)
      const { default_code_lang } = siteSettings;
      const defaultCodeLang =
        !default_code_lang || PLAIN_TEXT_LANGS.includes(default_code_lang)
          ? "text"
          : default_code_lang;

      return highlightPlugin(
        await ensureHighlightJs(session.highlightJsPath),
        ["code_block", "html_block", "preview_source"],
        (node) =>
          node.type.name === "code_block"
            ? (getCodeFenceInfo(node.attrs.params)?.tag ?? node.attrs.params) ||
              defaultCodeLang
            : node.attrs.params || "text"
      );
    },
  ],
};

export default extension;
