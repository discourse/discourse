import { liquidLanguage } from "@codemirror/lang-liquid";
import { Language, syntaxTree } from "@codemirror/language";
import type { Extension } from "@codemirror/state";
import { EditorState, Prec } from "@codemirror/state";
import type { Input, SyntaxNode, TreeFragment } from "@lezer/common";
import { parseMixed, Parser } from "@lezer/common";

// Liquid has no line comments outside a tag, so a line is commented with a
// block; an HTML comment would still run the Liquid in it.
export const LIQUID_COMMENT = {
  block: { open: "{% comment %}", close: "{% endcomment %}" },
};

function liquidTagAt(state: EditorState, pos: number, side: -1 | 0 | 1) {
  for (
    let node: SyntaxNode | null = syntaxTree(state).resolve(pos, side);
    node;
    node = node.parent
  ) {
    if (node.name === "Tag" && node.getChild("liquid")) {
      return node;
    }
  }
  return null;
}

// Each line of `{% liquid %}` is a statement, which `#` comments out where the
// renderer accepts that tag. The lines with the tag's own delimiters break if
// commented on their own, so they are only commented along with the whole
// tag, as a block.
export function liquidStatementComments(lineComments: boolean): Extension {
  return Prec.highest(
    EditorState.languageData.of((state, pos, side) => {
      const tag = liquidTagAt(state, pos, side);
      if (!tag) {
        return [];
      }

      const { doc } = state;
      const first = doc.lineAt(tag.from).number;
      const last = doc.lineAt(tag.to).number;
      const range = state.selection.ranges.find(
        ({ from, to }) =>
          doc.lineAt(from).from <= pos && pos <= doc.lineAt(to).to
      ) ?? { from: pos, to: pos };
      const start = doc.lineAt(range.from).number;
      const end = doc.lineAt(range.to).number;

      if (start <= first && end >= last) {
        return [];
      }
      if (start > first && end < last && lineComments) {
        return [{ commentTokens: { line: "#" } }];
      }
      return [{ commentTokens: {} }];
    })
  );
}

// The parser doesn't read whitespace control, so it sees each trim dash as a
// space. Swapping one character for one keeps every offset in the document.
const TRIM_MARKERS = /\{\{-|\{%-|-\}\}|-%\}/g;

function blankDash(marker: string) {
  return marker.startsWith("-")
    ? ` ${marker.slice(1)}`
    : `${marker.slice(0, 2)} `;
}

class TrimInput implements Input {
  declare readonly length: number;
  declare readonly lineChunks: boolean;
  #input: Input;
  #chunk!: string;
  #chunkFrom!: number;
  #chunkTo?: number;

  constructor(input: Input) {
    this.#input = input;
    this.length = input.length;
    this.lineChunks = input.lineChunks;
  }

  read(from: number, to: number) {
    // Two characters either side catch a marker that the range splits.
    const start = Math.max(0, from - 2);
    const end = Math.min(this.length, to + 2);
    return this.#input
      .read(start, end)
      .replace(TRIM_MARKERS, blankDash)
      .slice(from - start, to - start);
  }

  // A chunk can be a whole line, asked for again from each position the
  // parser resumes at. Keeping the last one makes those repeats free.
  chunk(from: number) {
    const text = this.#input.chunk(from);
    const to = from + text.length;
    if (this.#chunkTo !== to || from < this.#chunkFrom) {
      this.#chunk = text.includes("-") ? this.read(from, to) : text;
      this.#chunkFrom = from;
      this.#chunkTo = to;
    }
    return this.#chunk.slice(from - this.#chunkFrom);
  }
}

class TrimParser extends Parser {
  #inner: Parser;

  constructor(inner: Parser) {
    super();
    this.#inner = inner;
  }

  createParse(
    input: Input,
    fragments: readonly TreeFragment[],
    ranges: readonly { from: number; to: number }[]
  ) {
    return this.#inner.createParse(new TrimInput(input), fragments, ranges);
  }
}

/** Liquid tags over `base`, which parses the text between them. */
export function liquidOver(base: Language): Language {
  const language = liquidLanguage.configure(
    {
      wrap: parseMixed((node) =>
        node.type.isTop
          ? {
              parser: base.parser,
              overlay: (n) => n.name === "Text" || n.name === "RawText",
            }
          : null
      ),
    },
    "liquid"
  );

  return new Language(
    language.data,
    new TrimParser(language.parser),
    [],
    language.name
  );
}
