/* eslint-disable no-script-url */
import { module, test } from "qunit";
import {
  generateGraph,
  sanitizeGraphvizSvg,
} from "discourse/plugins/discourse-graphviz/discourse/lib/render-graphviz";

function sanitize(inner) {
  const svg = `<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink">${inner}</svg>`;
  const doc = new DOMParser().parseFromString(svg, "image/svg+xml");
  return sanitizeGraphvizSvg(doc.documentElement).outerHTML;
}

function sanitizeAndInsertAsHtml(inner) {
  const container = document.createElement("div");
  container.innerHTML = sanitize(inner);
  return container;
}

async function generateAndInsertAsHtml(source) {
  const container = document.createElement("div");
  container.innerHTML = await generateGraph(source, "dot");
  document.getElementById("ember-testing").appendChild(container);
  return container;
}

function attributeNames(container) {
  return [...container.querySelectorAll("*")].flatMap((element) =>
    [...element.attributes].map((attribute) => attribute.name.toLowerCase())
  );
}

function appendSentinel(id) {
  const sentinel = document.createElement("span");
  sentinel.id = id;
  sentinel.textContent = "outside";
  document.getElementById("ember-testing").appendChild(sentinel);
  return sentinel;
}

module("Unit | Utility | render-graphviz | sanitize", function () {
  test("strips anchors with javascript: URLs", function (assert) {
    const result = sanitize(
      `<a xlink:href="javascript:alert(1)"><text>x</text></a>`
    );
    assert.false(result.includes("javascript:"), "removes javascript scheme");
    assert.true(result.includes("<text"), "keeps the inner content");
  });

  test("strips anchors case-insensitively", function (assert) {
    const result = sanitize(
      `<a xlink:href="JaVaScRiPt:alert(1)"><text>x</text></a>`
    );
    assert.false(/javascript:/i.test(result), "removes mixed-case javascript");
  });

  test("strips data:, vbscript:, file: and mailto: URLs", function (assert) {
    for (const scheme of [
      "data:text/html,alert(1)",
      "vbscript:alert(1)",
      "file:///etc/passwd",
      "mailto:test@example.com",
    ]) {
      const result = sanitize(`<a xlink:href="${scheme}"><text>x</text></a>`);
      assert.true(
        result.includes("<text"),
        `unwraps anchor but keeps content for ${scheme}`
      );
      assert.false(result.includes("<a"), `removes the anchor for ${scheme}`);
    }
  });

  test("preserves http and https URLs", function (assert) {
    for (const url of ["http://example.com", "https://example.com"]) {
      const result = sanitize(`<a xlink:href="${url}"><text>x</text></a>`);
      assert.true(result.includes(url), `keeps ${url}`);
      assert.true(result.includes("<a"), `keeps the anchor for ${url}`);
    }
  });

  test("preserves relative URLs", function (assert) {
    const result = sanitize(`<a xlink:href="/some/path"><text>x</text></a>`);
    assert.true(result.includes("/some/path"), "keeps relative path");
    assert.true(result.includes("<a"), "keeps the anchor");
  });

  test("removes script and foreignObject elements", function (assert) {
    const result = sanitize(
      `<script>alert(1)</script><foreignObject><div>x</div></foreignObject><text>ok</text>`
    );
    assert.false(result.includes("alert"), "removes script content");
    assert.false(result.includes("foreignObject"), "removes foreignObject");
    assert.true(result.includes("ok"), "keeps safe content");
  });

  test("removes uppercase executable elements before trusted HTML insertion", function (assert) {
    const result = sanitize(
      `<SCRIPT>window.graphvizXssExecuted = true</SCRIPT><FOREIGNOBJECT><IMG src="invalid" onerror="window.graphvizXssExecuted = true" /></FOREIGNOBJECT><A HREF="data:text/html,alert(1)"><text>link</text></A><text>ok</text>`
    );

    assert.false(result.includes("SCRIPT"), "removes uppercase script content");
    assert.false(
      result.includes("FOREIGNOBJECT"),
      "removes uppercase foreignObject content"
    );
    assert.false(
      result.includes("data:text/html"),
      "removes unsafe uppercase links"
    );
    assert.true(result.includes("link"), "keeps safe link content");
    assert.true(result.includes("ok"), "keeps safe content");
  });

  test("removes HTML breakout elements before trusted HTML insertion", function (assert) {
    const container = sanitizeAndInsertAsHtml(
      `<IMG src="https://attacker.example/image" /><DIV>breakout</DIV><text>safe content</text>`
    );

    assert.strictEqual(container.querySelector("img"), null, "removes images");
    assert.strictEqual(
      container.querySelector("div"),
      null,
      "removes HTML elements"
    );
    assert.true(
      container.innerHTML.includes("safe content"),
      "keeps safe SVG content"
    );
  });

  test("removes style elements before trusted HTML insertion", function (assert) {
    const container = document.createElement("div");
    const sentinel = document.createElement("span");
    sentinel.id = "graphviz-style-sentinel";
    sentinel.textContent = "outside";
    container.appendChild(sentinel);
    document.getElementById("ember-testing").appendChild(container);

    const graph = document.createElement("div");
    graph.innerHTML = sanitize(
      `<STYLE>#graphviz-style-sentinel { display: none !important; }</STYLE><style>#graphviz-style-sentinel { color: rgb(255, 0, 0); }</style><text>safe content</text>`
    );
    container.appendChild(graph);

    assert.strictEqual(
      graph.querySelector("style"),
      null,
      "removes style elements regardless of casing"
    );

    const computed = window.getComputedStyle(sentinel);
    assert.notStrictEqual(
      computed.display,
      "none",
      "injected stylesheet cannot hide content outside the graph"
    );
    assert.notStrictEqual(
      computed.color,
      "rgb(255, 0, 0)",
      "injected stylesheet cannot restyle content outside the graph"
    );
    assert.true(
      graph.innerHTML.includes("safe content"),
      "keeps safe SVG content"
    );

    container.remove();
  });

  test("removes HTML children of SVG title and desc before trusted HTML insertion", function (assert) {
    const container = sanitizeAndInsertAsHtml(
      `<title><iframe src="https://attacker.example/title"></iframe>graph title</title><desc><iframe src="https://attacker.example/desc"></iframe>graph description</desc><TITLE><iframe src="https://attacker.example/upper-title"></iframe>upper graph title</TITLE><DESC><math><mtext><iframe src="https://attacker.example/desc-math"></iframe></mtext></math>upper graph description</DESC><ellipse cx="10" cy="10" rx="5" ry="5"></ellipse><text>safe content</text>`
    );

    assert.strictEqual(
      container.querySelector("iframe"),
      null,
      "removes HTML iframes reparsed from title/desc integration points"
    );
    assert.deepEqual(
      [...container.querySelectorAll("*")]
        .filter(
          (element) => element.namespaceURI === "http://www.w3.org/1999/xhtml"
        )
        .map((element) => element.localName),
      [],
      "no HTML namespace elements survive the SVG round trip"
    );
    assert.false(
      container.innerHTML.includes("attacker.example"),
      "removes attacker URLs from title and desc"
    );
    for (const text of [
      "graph title",
      "graph description",
      "upper graph title",
      "upper graph description",
    ]) {
      assert.true(
        container.textContent.includes(text),
        `keeps ordinary ${text} text`
      );
    }
    assert.notStrictEqual(
      container.querySelector("ellipse"),
      null,
      "keeps geometry"
    );
    assert.notStrictEqual(
      container.querySelector("text"),
      null,
      "keeps safe SVG content"
    );
  });

  test("removes processing instructions before trusted HTML insertion", function (assert) {
    const container = sanitizeAndInsertAsHtml(
      `<metadata><?graphviz > <div id="pi-breakout">breakout</div> ?></metadata><title><?graphviz > <iframe src="https://attacker.example/pi"></iframe> ?>graph title</title><text>safe content</text>`
    );

    assert.strictEqual(
      container.querySelector("div"),
      null,
      "removes markup released by processing instruction data"
    );
    assert.strictEqual(
      container.querySelector("iframe"),
      null,
      "removes markup released from title integration points"
    );
    assert.deepEqual(
      [...container.querySelectorAll("*")]
        .filter(
          (element) => element.namespaceURI === "http://www.w3.org/1999/xhtml"
        )
        .map((element) => element.localName),
      [],
      "no HTML namespace elements survive the SVG round trip"
    );
    assert.true(
      container.textContent.includes("graph title"),
      "keeps ordinary graph title text"
    );
    assert.true(
      container.innerHTML.includes("safe content"),
      "keeps safe SVG content"
    );
  });

  test("removes XML comments before trusted HTML insertion", function (assert) {
    const sentinel = appendSentinel("graphviz-comment-sentinel");

    const container = sanitizeAndInsertAsHtml(
      `<title><!--> <style>#graphviz-comment-sentinel { display: none !important; }</style> -->graph title</title><text>safe content</text>`
    );
    document.getElementById("ember-testing").appendChild(container);

    assert.false(
      container.innerHTML.includes("<!--"),
      "serializes no comments into the trusted HTML"
    );
    assert.strictEqual(
      container.querySelector("style"),
      null,
      "removes markup released by comment data"
    );
    assert.notStrictEqual(
      window.getComputedStyle(sentinel).display,
      "none",
      "injected stylesheet cannot hide content outside the graph"
    );
    assert.true(
      container.textContent.includes("graph title"),
      "keeps ordinary graph title text"
    );
    assert.true(
      container.textContent.includes("safe content"),
      "keeps safe SVG content"
    );

    container.remove();
    sentinel.remove();
  });

  test("removes anchors with any disallowed href attribute before trusted HTML insertion", function (assert) {
    const graphs = [
      `<a xlink:href="https://example.com" href="data:text/html,test"><text>first</text></a>`,
      `<a href="data:text/html,test" xlink:href="https://example.com"><text>second</text></a>`,
      `<A xlink:href="https://example.com" HREF="data:text/html,test"><text>third</text></A>`,
    ];

    for (const graph of graphs) {
      const container = sanitizeAndInsertAsHtml(graph);

      for (const anchor of container.querySelectorAll("a")) {
        assert.false(
          (anchor.getAttribute("href") || "").includes("data:text/html"),
          `drops disallowed href for ${graph}`
        );
        assert.false(
          (
            anchor.getAttributeNS("http://www.w3.org/1999/xlink", "href") || ""
          ).includes("data:text/html"),
          `drops disallowed xlink:href for ${graph}`
        );
      }

      assert.false(
        container.innerHTML.includes("data:text/html"),
        `no effective disallowed link survives for ${graph}`
      );
    }

    const safeContainer = sanitizeAndInsertAsHtml(
      `<a xlink:href="https://example.com" href="/relative"><text>safe</text></a>`
    );
    assert.strictEqual(
      safeContainer.querySelector("a")?.getAttribute("href"),
      "/relative",
      "keeps anchors whose href attributes are all allowed"
    );
  });

  test("strips on* event handler attributes", function (assert) {
    const result = sanitize(`<rect onclick="alert(1)" width="10"></rect>`);
    assert.false(result.includes("onclick"), "removes onclick attribute");
    assert.true(result.includes("width"), "keeps benign attributes");
  });

  test("does not let DOT attribute values inject markup into the rendered diagram", async function (assert) {
    const attributeContainer = await generateAndInsertAsHtml(
      `digraph { n [label="node", fontname="Helv\\" data-injected=\\"yes"] }`
    );

    assert.notStrictEqual(
      attributeContainer.querySelector("text"),
      null,
      "renders the node label"
    );
    assert.deepEqual(
      [...attributeContainer.querySelectorAll("*")]
        .flatMap((element) => [...element.attributes])
        .map((attribute) => attribute.name.toLowerCase())
        .filter((name) => name.startsWith("data-") || name.startsWith("on")),
      [],
      "removes attributes injected through a font name"
    );

    const elementContainer = await generateAndInsertAsHtml(
      `digraph { n [label="node", fontname="Helv\\"/><iframe src=\\"https://attacker.example/injected\\"></iframe><constructor></constructor><text fontname=\\"x"] }`
    );

    assert.strictEqual(
      elementContainer.querySelector("iframe"),
      null,
      "removes elements injected through a font name"
    );
    assert.strictEqual(
      elementContainer.querySelector("constructor"),
      null,
      "removes injected elements named like object properties"
    );
    assert.false(
      attributeNames(elementContainer).includes("fontname"),
      "removes the injected attribute"
    );
    assert.true(
      elementContainer.textContent.includes("node"),
      "keeps the node label"
    );

    attributeContainer.remove();
    elementContainer.remove();
  });

  test("does not let DOT attribute values inject comments into the rendered diagram", async function (assert) {
    const sentinel = appendSentinel("graphviz-comment-injection-sentinel");

    const container = await generateAndInsertAsHtml(
      `digraph { n [label="node", fontname="Helv\\"><!--> <style>#graphviz-comment-injection-sentinel { display: none !important; }</style> -->"] }`
    );

    assert.false(
      container.innerHTML.includes("<!--"),
      "serializes no comments into the trusted HTML"
    );
    assert.strictEqual(
      container.querySelector("style"),
      null,
      "removes the stylesheet released by the injected comment"
    );
    assert.notStrictEqual(
      window.getComputedStyle(sentinel).display,
      "none",
      "injected stylesheet cannot hide content outside the graph"
    );
    assert.notStrictEqual(
      container.querySelector("svg"),
      null,
      "renders the diagram"
    );
    assert.true(container.textContent.includes("node"), "keeps the node label");

    container.remove();
    sentinel.remove();
  });

  test("removes SVG animation elements before trusted HTML insertion", function (assert) {
    const container = sanitizeAndInsertAsHtml(
      `<a xlink:href="https://example.com"><set attributeName="xlink:href" to="data:text/html,set" /><animate attributeName="xlink:href" values="https://example.com;data:text/html,animate" /><animateTransform attributeName="transform" type="rotate" values="0;90" /><animateMotion path="M0,0" /><text>link</text></a>`
    );

    assert.strictEqual(
      container.querySelector("set, animate, animateTransform, animateMotion"),
      null,
      "removes elements that can change attributes after sanitization"
    );
    assert.strictEqual(
      container.querySelector("a").getAttribute("xlink:href"),
      "https://example.com",
      "keeps the validated href"
    );

    container.remove();
  });

  test("cannot change a validated link destination after sanitization", async function (assert) {
    const container = await generateAndInsertAsHtml(
      `digraph { n [href="https://example.com", label="click me", fontname="Helv\\"/><set attributeName=\\"xlink:href\\" to=\\"java&#10;script:window.graphvizPwned=1\\"/><text fontname=\\"x"] }`
    );

    assert.strictEqual(
      container.querySelector("set"),
      null,
      "removes animation elements"
    );

    const anchor = container.querySelector("a");
    assert.strictEqual(
      anchor.getAttribute("xlink:href"),
      "https://example.com",
      "keeps the validated href"
    );
    assert.true(
      container.textContent.includes("click me"),
      "keeps the link label"
    );

    await new Promise((resolve) => setTimeout(resolve, 100));

    assert.strictEqual(
      anchor.href.animVal,
      "https://example.com",
      "keeps the effective link destination"
    );

    container.remove();
  });

  test("renders DOT diagrams with labels, geometry and permitted links", async function (assert) {
    const container = await generateAndInsertAsHtml(
      `digraph G { a [label="alpha", href="https://example.com/page"]; a -> b [label="edge"]; }`
    );

    assert.notStrictEqual(
      container.querySelector("svg"),
      null,
      "renders an svg"
    );
    assert.notStrictEqual(
      container.querySelector("ellipse, path, polygon"),
      null,
      "keeps geometry"
    );
    assert.true(
      container.textContent.includes("alpha"),
      "keeps the node label"
    );
    assert.true(container.textContent.includes("edge"), "keeps the edge label");
    assert.strictEqual(
      container.querySelector("a").getAttribute("xlink:href"),
      "https://example.com/page",
      "keeps the permitted link"
    );

    const styledContainer = await generateAndInsertAsHtml(
      `digraph { subgraph cluster_a { label="cluster"; a } a [shape=box, style="filled", fillcolor="red:blue", tooltip="tip"] }`
    );

    assert.notStrictEqual(
      styledContainer.querySelector("linearGradient"),
      null,
      "keeps gradient definitions"
    );
    assert.notStrictEqual(
      styledContainer.querySelector("stop[style]"),
      null,
      "keeps gradient stops"
    );
    assert.notStrictEqual(
      styledContainer.querySelector("polygon[fill^='url(']"),
      null,
      "keeps gradient fills"
    );
    assert.true(
      styledContainer.textContent.includes("cluster"),
      "keeps cluster labels"
    );

    container.remove();
    styledContainer.remove();
  });
});
