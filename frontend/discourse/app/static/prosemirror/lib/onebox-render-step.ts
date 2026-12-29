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
    json: { replacement: ReturnType<Step["toJSON"]> }
  ) {
    return new OneboxRenderStep(Step.fromJSON(schema, json.replacement));
  }

  constructor(private readonly replacement: Step) {
    super();
  }

  apply(doc: Node) {
    return this.replacement.apply(doc);
  }

  getMap() {
    return this.replacement.getMap();
  }

  invert(doc: Node): OneboxRenderStep {
    return new OneboxRenderStep(this.replacement.invert(doc));
  }

  map(mapping: Mappable): OneboxRenderStep | null {
    const mapped = this.replacement.map(mapping);
    return mapped && new OneboxRenderStep(mapped);
  }

  toJSON() {
    return {
      stepType: "discourseOneboxRender",
      replacement: this.replacement.toJSON(),
    };
  }
}

Step.jsonID("discourseOneboxRender", OneboxRenderStep);

export function shouldPublishMarkdown(tr: Transaction): boolean {
  return (
    tr.docChanged &&
    tr.getMeta("addToHistory") !== false &&
    !(tr.steps[0] instanceof OneboxRenderStep)
  );
}
