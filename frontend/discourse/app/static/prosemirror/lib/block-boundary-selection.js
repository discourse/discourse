import { Selection, TextSelection } from "prosemirror-state";

const SELECTION_TYPE = "discourse-block-boundary";

function bookmark(anchor, head) {
  return {
    map(mapping) {
      return bookmark(mapping.map(anchor), mapping.map(head));
    },

    resolve(doc) {
      return BlockBoundarySelection.between(
        doc.resolve(anchor),
        doc.resolve(head)
      );
    },
  };
}

// TextSelection requires both endpoints to be inside textblocks. A mixed
// range can instead start or end immediately outside an opaque block.
export default class BlockBoundarySelection extends Selection {
  static between($anchor, $head) {
    if ($anchor.pos === $head.pos) {
      return Selection.near($head);
    }

    if ($anchor.parent.inlineContent && $head.parent.inlineContent) {
      return new TextSelection($anchor, $head);
    }

    return new BlockBoundarySelection($anchor, $head);
  }

  static fromJSON(doc, { anchor, head }) {
    if (typeof anchor !== "number" || typeof head !== "number") {
      throw new RangeError("Invalid block boundary selection");
    }

    return this.between(doc.resolve(anchor), doc.resolve(head));
  }

  eq(other) {
    return (
      other instanceof BlockBoundarySelection &&
      this.anchor === other.anchor &&
      this.head === other.head
    );
  }

  getBookmark() {
    return bookmark(this.anchor, this.head);
  }

  map(doc, mapping) {
    return this.getBookmark().map(mapping).resolve(doc);
  }

  toJSON() {
    return { type: SELECTION_TYPE, anchor: this.anchor, head: this.head };
  }
}

Selection.jsonID(SELECTION_TYPE, BlockBoundarySelection);
