import { Fragment, type Node, type Schema, Slice } from "prosemirror-model";
import type { Transaction } from "prosemirror-state";
import { type Mappable, replaceStep, Step } from "prosemirror-transform";

// History inverts, maps, and merges steps without retaining transaction metadata.
// A render changes the document but must stay distinguishable from a Markdown edit.
export default class OneboxRenderStep extends Step {
  static replace(
    tr: Transaction,
    from: number,
    to: number,
    content: Node | Node[]
  ) {
    const step = replaceStep(
      tr.doc,
      from,
      to,
      new Slice(Fragment.from(content), 0, 0)
    );
    if (step) {
      tr.step(new OneboxRenderStep(step));
    }
  }

  static fromJSON(
    schema: Schema,
    json: { replacement: ReturnType<Step["toJSON"]>; restoresLink: boolean }
  ) {
    return new OneboxRenderStep(
      Step.fromJSON(schema, json.replacement),
      json.restoresLink
    );
  }

  constructor(
    private readonly replacement: Step,
    readonly restoresLink = false
  ) {
    super();
  }

  apply(doc: Node) {
    return this.replacement.apply(doc);
  }

  getMap() {
    return this.replacement.getMap();
  }

  invert(doc: Node): OneboxRenderStep {
    return new OneboxRenderStep(
      this.replacement.invert(doc),
      !this.restoresLink
    );
  }

  map(mapping: Mappable): OneboxRenderStep | null {
    const mapped = this.replacement.map(mapping);
    return mapped && new OneboxRenderStep(mapped, this.restoresLink);
  }

  toJSON() {
    return {
      stepType: "discourseOneboxRender",
      replacement: this.replacement.toJSON(),
      restoresLink: this.restoresLink,
    };
  }
}

Step.jsonID("discourseOneboxRender", OneboxRenderStep);

/** The Markdown document to publish for an edit, including history replay. */
export function docToSerialize(
  tr: Transaction,
  appliedDoc: Node
): Node | undefined {
  if (!tr.docChanged || tr.getMeta("addToHistory") === false) {
    return;
  }

  const tail = tr.steps.at(-1);
  if (!(tail instanceof OneboxRenderStep)) {
    return appliedDoc;
  }

  const lastEdit = tr.steps.findLastIndex(
    (step) => !(step instanceof OneboxRenderStep)
  );
  if (lastEdit >= 0) {
    // Undo restores the link. On Redo, read the document before it became a preview.
    return tail.restoresLink ? appliedDoc : tr.docs[lastEdit + 1];
  }
}
