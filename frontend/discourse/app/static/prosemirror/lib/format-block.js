import { closeHistory } from "prosemirror-history";
import { TextSelection } from "prosemirror-state";

// The handle can target a different block from the caret. Keep a selection
// inside the target, or move into the clicked item even when styling its list.
export default function formatBlock(target, type, attrs, block = target) {
  const { view, pos, node } = target;
  const { state } = view;
  if (
    !view.editable ||
    state.doc.nodeAt(pos) !== node ||
    block.node.hasMarkup(type, attrs)
  ) {
    return false;
  }

  const tr = state.tr.setNodeMarkup(block.pos, type, attrs);
  const { from, to } = state.selection;
  if (from <= pos || to >= pos + node.nodeSize) {
    tr.setSelection(TextSelection.near(tr.doc.resolve(pos + 1)));
  }
  view.dispatch(closeHistory(tr.scrollIntoView()));
  view.dispatch(closeHistory(view.state.tr));
  view.focus();
}
