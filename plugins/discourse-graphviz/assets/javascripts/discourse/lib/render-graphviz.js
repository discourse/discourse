import { trustHTML } from "@ember/template";
import { hrefAllowed } from "pretty-text/sanitizer";
import loadScript from "discourse/lib/load-script";

let vizPromise;

// Graphviz interpolates DOT attribute values (font names, labels, URLs, ...)
// into its SVG output without escaping them, so the rendered document can hold
// attacker-chosen elements and attributes. Keep only the static SVG vocabulary
// Graphviz emits for diagrams.
const SVG_ELEMENTS = new Set([
  "a",
  "circle",
  "defs",
  "desc",
  "ellipse",
  "g",
  "line",
  "lineargradient",
  "path",
  "polygon",
  "polyline",
  "radialgradient",
  "rect",
  "stop",
  "svg",
  "text",
  "title",
  "tspan",
]);

const SVG_ATTRIBUTES = new Set([
  "baseline-shift",
  "class",
  "color",
  "cx",
  "cy",
  "d",
  "dominant-baseline",
  "fill",
  "fill-opacity",
  "fill-rule",
  "font-family",
  "font-size",
  "font-stretch",
  "font-style",
  "font-variant",
  "font-weight",
  "fx",
  "fy",
  "gradientunits",
  "height",
  "id",
  "letter-spacing",
  "offset",
  "opacity",
  "points",
  "r",
  "rx",
  "ry",
  "shape-rendering",
  "stroke",
  "stroke-dasharray",
  "stroke-dashoffset",
  "stroke-linecap",
  "stroke-linejoin",
  "stroke-miterlimit",
  "stroke-opacity",
  "stroke-width",
  "text-anchor",
  "text-decoration",
  "transform",
  "viewbox",
  "width",
  "word-spacing",
  "x",
  "x1",
  "x2",
  "y",
  "y1",
  "y2",
]);

// Attributes that carry behavior or URLs are allowed only on the element that
// needs them. "style" on "stop" is the only CSS Graphviz emits, and it is
// scoped to that gradient stop.
const SVG_ELEMENT_ATTRIBUTES = new Map([
  ["a", new Set(["href", "target", "xlink:href", "xlink:title"])],
  ["stop", new Set(["style"])],
  ["svg", new Set(["xmlns", "xmlns:xlink"])],
]);

function loadViz() {
  vizPromise ??= loadScript(
    "/plugins/discourse-graphviz/javascripts/viz-3.0.1.js"
  );
  return vizPromise;
}

// viz.js does not sanitize its output, so reduce it to the static SVG vocabulary
// Graphviz emits before the SVG is injected into the page.
export function sanitizeGraphvizSvg(svg) {
  // Comments and processing instructions are serialized verbatim, and HTML ends
  // both at the first ">", so data they hold can release markup the element
  // allowlist never sees once the serialized SVG is inserted.
  const nonMarkupNodes = svg.ownerDocument.createTreeWalker(
    svg,
    // eslint-disable-next-line no-bitwise
    NodeFilter.SHOW_COMMENT | NodeFilter.SHOW_PROCESSING_INSTRUCTION
  );
  const nodesToRemove = [];
  while (nonMarkupNodes.nextNode()) {
    nodesToRemove.push(nonMarkupNodes.currentNode);
  }
  nodesToRemove.forEach((node) => node.remove());

  for (const element of [svg, ...svg.querySelectorAll("*")]) {
    const tagName = element.localName.toLowerCase();

    if (element !== svg && !SVG_ELEMENTS.has(tagName)) {
      element.remove();
      continue;
    }

    const elementAttributes = SVG_ELEMENT_ATTRIBUTES.get(tagName);
    for (const attribute of [...element.attributes]) {
      const name = attribute.name.toLowerCase();
      if (!SVG_ATTRIBUTES.has(name) && !elementAttributes?.has(name)) {
        element.removeAttributeNode(attribute);
      }
    }

    // SVG title/desc are HTML integration points, so element children are
    // reparsed as HTML once the serialized SVG is injected.
    if (tagName === "title" || tagName === "desc") {
      for (const child of [...element.children]) {
        child.remove();
      }
    }

    if (tagName === "a") {
      const hrefs = [...element.attributes]
        .filter((attribute) => attribute.localName.toLowerCase() === "href")
        .map((attribute) => attribute.value.trim());

      // Allow only http/https and relative/anchor links; drop mailto, which hrefAllowed otherwise permits.
      if (
        hrefs.some(
          (href) => href && (!hrefAllowed(href) || /^mailto:/i.test(href))
        )
      ) {
        element.replaceWith(...element.childNodes);
      }
    }
  }

  return svg;
}

export async function generateGraph(source, engine) {
  await loadViz();

  /* global vizRenderStringSync */
  const rendered = vizRenderStringSync(source, { format: "svg", engine });

  const doc = new DOMParser().parseFromString(rendered, "image/svg+xml");
  if (doc.querySelector("parsererror")) {
    throw new Error(doc.querySelector("parsererror").textContent);
  }

  return trustHTML(sanitizeGraphvizSvg(doc.documentElement).outerHTML);
}
