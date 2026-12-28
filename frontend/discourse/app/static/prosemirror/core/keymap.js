import {
  baseKeymap,
  chainCommands,
  exitCode,
  joinTextblockBackward,
  selectParentNode,
  setBlockType,
} from "prosemirror-commands";
import { redo, undo } from "prosemirror-history";
import { undoInputRule } from "prosemirror-inputrules";
import { splitListItem } from "prosemirror-schema-list";
import { TextSelection } from "prosemirror-state";
import {
  exitPreviewCodeBlock,
  selectNextCodeBlockPreview,
  selectPreviousCodeBlockPreview,
  unsetPreviewCodeBlock,
} from "../extensions/code-block.js";
import { atBlockStart, inNode } from "../lib/plugin-utils.js";
import { cellAround } from "../lib/table/grid.js";

const BACKSPACE_UNSET_NODES = ["heading", "code_block"];

// ProseMirror's modified deletion shortcuts share the same command objects.
export const baseKeymapWithPreviewGuards = Object.fromEntries(
  Object.entries(baseKeymap).map(([key, command]) => {
    if (command === baseKeymap.Backspace) {
      return [key, chainCommands(selectPreviousCodeBlockPreview, command)];
    }
    if (command === baseKeymap.Delete) {
      return [key, chainCommands(selectNextCodeBlockPreview, command)];
    }
    return [key, command];
  })
);

const isMac =
  typeof navigator !== "undefined"
    ? /Mac|iP(hone|[oa]d)/.test(navigator.platform)
    : false;

export function buildKeymap(
  extensions,
  initialKeymap,
  params,
  includeDefault = true
) {
  const keys = { ...initialKeymap };

  for (const [key, command] of Object.entries(
    extractKeymap(extensions, params)
  )) {
    keys[key] = keys[key] ? chainCommands(command, keys[key]) : command;
  }

  function chainWithExisting(key, ...commands) {
    if (keys[key]) {
      keys[key] = chainCommands(keys[key], ...commands);
    } else {
      keys[key] = chainCommands(...commands);
    }
  }

  chainWithExisting("Mod-z", undo);
  chainWithExisting("Shift-Mod-z", redo);

  const backspaceUnset = (state, dispatch, view) => {
    const $pos = atBlockStart(state, view);
    if (BACKSPACE_UNSET_NODES.includes($pos?.parent.type.name)) {
      if ($pos.node(-1).type.name === "preview_code_block") {
        return unsetPreviewCodeBlock(state, dispatch);
      }
      return setBlockType(schema.nodes.paragraph)(state, dispatch, view);
    }
    return false;
  };

  const unsetHashtags = (state) => {
    const { $from } = state.selection;

    if ($from.parent.type.name === "paragraph") {
      $from.parent.descendants((node) => {
        if (node.type.name !== "hashtag") {
          return;
        }
        node.attrs.processed = false;
      });
    }
  };

  chainWithExisting(
    "Backspace",
    undoInputRule,
    backspaceUnset,
    unsetHashtags,
    selectPreviousCodeBlockPreview,
    joinTextblockBackward
  );

  if (!isMac) {
    chainWithExisting("Mod-y", redo);
  }

  chainWithExisting("Escape", selectParentNode);
  chainWithExisting("Mod-Enter", exitPreviewCodeBlock);

  // The above keys are always included
  if (!includeDefault) {
    return keys;
  }

  const schema = params.schema;

  const insertHardBreak = (state, dispatch) => {
    if (dispatch) {
      dispatch(
        state.tr
          .replaceSelectionWith(schema.nodes.hard_break.create())
          .scrollIntoView()
      );
    }
    return true;
  };

  chainWithExisting(
    "Shift-Enter",
    exitPreviewCodeBlock,
    exitCode,
    insertHardBreak
  );

  const doubleSpaceHardBreak = (state, dispatch) => {
    const { $from, empty } = state.selection;
    if (
      !empty ||
      $from.parent.type.spec.code ||
      inNode(state, schema.nodes.code_block)
    ) {
      return false;
    }

    if ($from.nodeBefore?.isText && $from.nodeBefore.text.endsWith("  ")) {
      if (dispatch) {
        const tr = state.tr.replaceRangeWith(
          $from.pos - 2,
          $from.pos,
          schema.nodes.hard_break.create()
        );

        dispatch(tr.scrollIntoView());
      }
      return true;
    }
    return false;
  };

  // Cells are isolating, so the default Enter chain cannot split them.
  const cellBreak = (state, dispatch) =>
    state.selection instanceof TextSelection &&
    !!cellAround(state.selection.$from) &&
    (doubleSpaceHardBreak(state, dispatch) || insertHardBreak(state, dispatch));
  keys.Enter = keys.Enter ? chainCommands(cellBreak, keys.Enter) : cellBreak;

  chainWithExisting(
    "Enter",
    doubleSpaceHardBreak,
    unsetHashtags,
    splitListItem(schema.nodes.list_item)
  );

  if (schema.nodes.horizontal_rule) {
    chainWithExisting("Mod-Shift-_", (state, dispatch) => {
      dispatch?.(
        state.tr
          .replaceSelectionWith(schema.nodes.horizontal_rule.create())
          .scrollIntoView()
      );
      return true;
    });
  }

  return keys;
}

function extractKeymap(extensions, params) {
  const keymaps = extensions
    .map(({ keymap }) => {
      return keymap instanceof Function ? keymap(params) : keymap;
    })
    .filter(Boolean);

  const combined = {};
  keymaps.forEach((keymap) => {
    Object.assign(combined, keymap);
  });

  return combined;
}
