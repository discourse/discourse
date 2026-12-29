import { setOwner } from "@ember/owner";
import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import { setPrefix } from "discourse/lib/get-url";
import BaseCustomSidebarPanel from "discourse/lib/sidebar/base-custom-sidebar-panel";
import docCategorySidebarPanel from "discourse/plugins/documentation/discourse/lib/doc-category-sidebar-panel";
import { topicLinkAttributes } from "discourse/plugins/documentation/discourse/lib/doc-index-tree";

module("Unit | Lib | doc-category-sidebar-panel", function (hooks) {
  setupTest(hooks);

  test("links to the current topic when Discourse is mounted under a subfolder", function (assert) {
    setPrefix("/forum");

    const Panel = docCategorySidebarPanel(BaseCustomSidebarPanel);
    const panel = new Panel();
    const services = {
      "service:router": {
        currentRoute: [{ name: "topic", params: { slug: "guide", id: "42" } }],
      },
      "service:doc-category-sidebar": {
        sectionsConfig: [
          {
            text: "Guides",
            links: [
              { text: "Current guide", href: "/t/guide/42" },
              { text: "Prefixed guide", href: "/forum/t/guide/42" },
              { text: "Other guide", href: "/forum/t/other/43" },
              { text: "Outside the forum", href: "/t/tools/dashboard" },
              { text: "A post", href: "/t/guide/42/3?foo=bar#note" },
            ],
          },
        ],
      },
    };
    setOwner(panel, { lookup: (name) => services[name] });

    const [Section] = panel.sections;
    const [current, prefixed, other, outside, post] = new Section().links;

    assert.strictEqual(
      current.href,
      "/forum/t/guide/42",
      "the link opens under the forum subfolder"
    );
    assert.true(current.currentWhen, "the current guide is active");
    assert.strictEqual(
      prefixed.href,
      current.href,
      "an already-prefixed link keeps its destination"
    );
    assert.true(prefixed.currentWhen, "the already-prefixed guide is active");
    assert.false(other.currentWhen, "another guide is inactive");
    assert.strictEqual(
      outside.href,
      "/t/tools/dashboard",
      "a link outside the forum keeps its destination"
    );
    assert.false(outside.currentWhen, "a link outside the forum is inactive");
    assert.strictEqual(
      post.href,
      "/forum/t/guide/42/3?foo=bar#note",
      "a topic post link keeps its query and fragment after prefixing"
    );
  });

  test("the editor generates topic links under the forum subfolder", function (assert) {
    setPrefix("/forum");

    assert.strictEqual(
      topicLinkAttributes({ slug: "guide", id: 42 }).href,
      "/forum/t/guide/42",
      "the stored path includes the base URI"
    );
    assert.strictEqual(
      topicLinkAttributes({ id: 42 }).href,
      "/forum/t/42",
      "an ID-only topic link includes the base URI"
    );
  });
});
