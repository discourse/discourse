// Code editors (VS Code, Monaco) put a syntax-highlighted rendering of the
// selected source on the clipboard: a container styled with `white-space: pre`,
// one <div> per line, token <span>s. The HTML carries no semantics beyond the
// source text, so the source itself is what should be pasted - converting the
// highlighting to Markdown would escape or destroy the source's own markup.

const EDITOR_CONTAINER =
  /<(?:div|span)[^>]*style=(?:"[^"]*white-space:\s*pre(?:-wrap)?\s*[;"]|'[^']*white-space:\s*pre(?:-wrap)?\s*[;'])/i;
const PREFORMATTED_WHITESPACE = /^pre(-wrap)?$/;
const RICH_CONTENT_SELECTOR =
  "a, img, pre, table, ul, ol, input, button, iframe, svg";

export function isCodeEditorHtml(html) {
  return EDITOR_CONTAINER.test(html);
}

function sourceText(element) {
  let text = "";

  function walk(node) {
    const hasLineChildren = [...node.childNodes].some(
      (child) => child.nodeName === "DIV" || child.nodeName === "P"
    );

    for (const child of node.childNodes) {
      if (child.nodeType === 3) {
        // Whitespace between line elements is markup formatting, not source
        // indentation - the latter lives inside the line elements.
        if (!hasLineChildren || /\S/.test(child.nodeValue)) {
          text += child.nodeValue;
        }
      } else if (child.nodeType !== 1) {
        continue;
      } else if (child.nodeName === "BR") {
        text += "\n";
      } else if (child.nodeName === "DIV" || child.nodeName === "P") {
        if (text && !text.endsWith("\n")) {
          text += "\n";
        }
        const start = text.length;
        walk(child);
        // An empty line element still represents a (blank) line
        if (text.length === start || !text.endsWith("\n")) {
          text += "\n";
        }
      } else {
        walk(child);
      }
    }
  }

  walk(element);
  return text
    .replace(/\r\n?/g, "\n")
    .replace(/\u00a0/g, " ")
    .replace(/\s+$/, "");
}

/**
 * Recovers the source text from a code editor's highlighted clipboard HTML,
 * or null when the HTML is not of that shape.
 *
 * @param {string} html - clipboard text/html
 * @returns {string | null} the source text with original line breaks
 */
export function codeEditorSource(html) {
  if (!isCodeEditorHtml(html)) {
    return null;
  }

  const doc = new DOMParser().parseFromString(html, "text/html");

  for (const element of doc.querySelectorAll('[style*="white-space"]')) {
    if (
      element.nodeName === "PRE" ||
      element.closest("pre") ||
      !PREFORMATTED_WHITESPACE.test(element.style.whiteSpace) ||
      element.querySelector(RICH_CONTENT_SELECTOR)
    ) {
      continue;
    }
    return sourceText(element);
  }

  return null;
}
