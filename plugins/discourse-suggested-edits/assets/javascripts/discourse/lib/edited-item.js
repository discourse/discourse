import { cook } from "discourse/lib/text";
import { sanitizePreviewHtml } from "./sanitize-rendered-preview.js";

const LIST_ITEM = /^\s*(?:[-*+]|\d+[.)])\s/;
const HEADING = /^\s{0,3}#{1,6}\s/;

/**
 * The Markdown an item has once its edited changes are applied. Changes are
 * whole lines, which can be part of a longer paragraph, list item or table, so
 * the rest of that block is included.
 *
 * @param {object[]} changes
 * @param {object} options
 * @param {Map<number, string>} options.editedTexts
 * @param {string} options.following - The post's Markdown after the last change.
 * @param {boolean} options.inList - Whether the item is one or more list items.
 */
export function editedItemSource(changes, { editedTexts, following, inList }) {
  const text = changes
    .map((change, index) => {
      const between = index > 0 ? change.context_before : "";
      return between + (editedTexts.get(change.id) ?? change.after_text);
    })
    .join("");
  const source = blockStart(changes[0].context_before, text, inList) + text;
  return source + blockEnd(following, source, inList);
}

function blockStart(before, text, inList) {
  const [firstLine] = text.split("\n");
  if (LIST_ITEM.test(firstLine) || HEADING.test(firstLine)) {
    return "";
  }

  const start = [];
  // Whole lines come before a change, so the last part is always empty.
  for (const line of before.split("\n").slice(0, -1).reverse()) {
    if ((!line.trim() && !inList) || HEADING.test(line)) {
      break;
    }
    start.unshift(`${line}\n`);
    if (LIST_ITEM.test(line)) {
      break;
    }
  }
  return start.join("");
}

function blockEnd(after, source, inList) {
  if (!inList && /\n\s*\n$/.test(source)) {
    return "";
  }

  const [firstLine] = source.split("\n");
  const ownIndent = LIST_ITEM.test(firstLine) ? indentOf(firstLine) : Infinity;
  const end = [];
  let isAfterBlank = false;
  for (const line of after.split("\n")) {
    if (!line.trim()) {
      if (!inList) {
        break;
      }
      isAfterBlank = true;
    } else if (
      HEADING.test(line) ||
      (indentOf(line) <= ownIndent && (isAfterBlank || LIST_ITEM.test(line)))
    ) {
      break;
    }
    end.push(`${line}\n`);
  }
  return end.join("");
}

function indentOf(line) {
  return line.search(/\S/);
}

/**
 * @param {string} source
 * @param {{ container: "list" | "quote" | null }} place
 * @returns {Promise<Element[]>} The blocks to put where the item is.
 */
export async function cookEditedItem(source, { container }) {
  const template = document.createElement("template");
  template.innerHTML =
    (await sanitizePreviewHtml(String(await cook(source)))) ?? "";
  // Only the blocks the server marked belong to an item.
  for (const node of template.content.querySelectorAll(
    "[data-suggested-edit-item], [data-suggested-edit-variant]"
  )) {
    delete node.dataset.suggestedEditItem;
    delete node.dataset.suggestedEditVariant;
  }
  const blocks = [...template.content.children];

  if (container === "list") {
    const items = blocks.flatMap((block) =>
      block.matches("ul, ol") ? [...block.children] : []
    );
    if (items.length || !blocks.length) {
      return items;
    }
    const item = document.createElement("li");
    item.append(...blocks);
    return [item];
  }

  if (container === "quote") {
    return blocks.flatMap((block) =>
      block.matches("blockquote") ? [...block.children] : block
    );
  }

  return blocks;
}

/**
 * Lines of a code block can't be cooked on their own, but they are shown as is.
 *
 * @returns {Element | null} A copy with the edited lines, or null if some of
 *   the changes aren't in the code itself.
 */
export function editCodeBlock(block, changes, editedTexts) {
  const copy = block.cloneNode(true);
  const code = copy.querySelector("code") ?? copy;
  let text = code.textContent;
  let position = 0;

  for (const change of changes) {
    const start = text.indexOf(change.after_text, position);
    if (!change.after_text || start < 0) {
      return null;
    }
    const edited = editedTexts.get(change.id) ?? change.after_text;
    text =
      text.slice(0, start) +
      edited +
      text.slice(start + change.after_text.length);
    position = start + edited.length;
  }

  code.textContent = text;
  return copy;
}
