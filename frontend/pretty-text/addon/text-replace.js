// since the markdown.it interface is a bit on the verbose side
// we can keep some general patterns here

// creates a rule suitable for inline parsing and replacement
//
// example:
// const rule = inlineRegexRule(md, {
//   start: '#',
//   matcher: /^#([\w-:]{1,101})/i,
//   emitter: emitter
// });

<<<<<<< refs/backport/target:frontend/pretty-text/addon/text-replace.js
=======
/** The fields of a markdown-it token that `textReplace` reads. */
export interface TextReplaceToken {
  type: string;
  content: string;
  info: string;
  nesting: number;
  children: TextReplaceToken[] | null;
}

/** The parts of a markdown-it core rule's state that `textReplace` uses. */
export interface TextReplaceState {
  tokens: TextReplaceToken[];
}

/**
 * Applies the tokens mapped to a block's children indexes in a single pass.
 *
 * @param children - The children of a markdown-it block token.
 * @param replacements - Maps an index in `children` to the tokens replacing it.
 * @returns The new children, or `children` itself when nothing is mapped.
 */
export function applyReplacements<T>(
  children: T[],
  replacements: Map<number, T[]>
): T[] {
  if (replacements.size === 0) {
    return children;
  }

  const result: T[] = [];

  for (let i = 0; i < children.length; i++) {
    const replacement = replacements.get(i);

    if (replacement) {
      for (const token of replacement) {
        result.push(token);
      }
    } else {
      result.push(children[i]);
    }
  }

  return result;
}

>>>>>>> refs/backport/source:frontend/discourse/pretty-text/text-replace.ts
// based off https://github.com/markdown-it/markdown-it-emoji/blob/master/dist/markdown-it-emoji.js
//
export function textReplace(state, callback, skipAllLinks) {
  let i,
    j,
    l,
    tokens,
    token,
    blockTokens = state.tokens,
    linkLevel = 0;

  for (j = 0, l = blockTokens.length; j < l; j++) {
    if (blockTokens[j].type !== "inline") {
      continue;
    }
<<<<<<< refs/backport/target:frontend/pretty-text/addon/text-replace.js
    tokens = blockTokens[j].children;
=======
    // Inline tokens always have children.
    tokens = blockTokens[j].children!;
    const replacements = new Map<number, TextReplaceToken[]>();
>>>>>>> refs/backport/source:frontend/discourse/pretty-text/text-replace.ts

    // We scan from the end, to keep position when new tags added.
    // Use reversed logic in links start/end match
    for (i = tokens.length - 1; i >= 0; i--) {
      token = tokens[i];

      if (skipAllLinks) {
        if (token.type === "link_open" || token.type === "link_close") {
          linkLevel -= token.nesting;
        } else if (token.type === "html_inline") {
          const openLink = token.content.slice(0, 2).toLowerCase();

          if (openLink === "<a") {
            if (token.content.match(/^<a(\s.*)?>/i)) {
              linkLevel++;
            }
          } else if (token.content.slice(0, 4).toLowerCase() === "</a>") {
            linkLevel--;
          }
        }
      } else {
        if (token.type === "link_open" || token.type === "link_close") {
          if (token.info === "auto") {
            linkLevel -= token.nesting;
          }
        }
      }

      if (token.type === "text" && linkLevel === 0) {
        let split;
        if ((split = callback(token.content, state))) {
          replacements.set(i, split);
        }
      }
    }

    blockTokens[j].children = applyReplacements(tokens, replacements);
  }
}
