import { findAll, focus, render, triggerKeyEvent } from "@ember/test-helpers";
import { module, test } from "qunit";
import ApiSections from "discourse/components/sidebar/api-sections";
import BaseCustomSidebarPanel from "discourse/lib/sidebar/base-custom-sidebar-panel";
import BaseCustomSidebarSection from "discourse/lib/sidebar/base-custom-sidebar-section";
import BaseCustomSidebarSectionLink from "discourse/lib/sidebar/base-custom-sidebar-section-link";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

function link(name, text) {
  return new (class extends BaseCustomSidebarSectionLink {
    name = name;
    text = text;
    title = text;
    href = `#${name}`;
  })();
}

function section({ name, text, links, items, collapsedByDefault = false }) {
  return class extends BaseCustomSidebarSection {
    name = name;
    text = text;
    links = links;
    items = items;
    collapsedByDefault = collapsedByDefault;
  };
}

function configurePanel(owner, sections) {
  const panel = new (class extends BaseCustomSidebarPanel {
    key = "test";
    displayHeader = true;
  })();
  panel.sections = sections;

  const sidebarState = owner.lookup("service:sidebar-state");
  sidebarState.panels = [panel];
  sidebarState.setPanel(panel.key);
  sidebarState.setSeparatedMode();
}

/** Two sections, each with its own links, so a header has somewhere to go. */
function twoSections({ collapsedByDefault = false } = {}) {
  return [
    section({
      name: "guides",
      text: "Guides",
      links: [link("pages", "Pages"), link("reference", "Reference")],
      collapsedByDefault,
    }),
    section({
      name: "resources",
      text: "Resources",
      links: [link("tools", "Tools")],
      collapsedByDefault,
    }),
  ];
}

/** A section inside a section, which is how a plugin nests its own content. */
function nestedSections() {
  const Docs = section({
    name: "docs",
    text: "Docs",
    links: [link("create", "Create a doc")],
  });

  return [
    section({
      name: "guides",
      text: "Guides",
      items: [
        { type: "link", link: link("pages", "Pages") },
        { type: "section", section: Docs },
      ],
    }),
  ];
}

/** The items as the user moves through them, in order. */
function itemNames() {
  return findAll('[role="tree"] [role="treeitem"]').map((item) =>
    item.textContent.trim().replace(/\s+/g, " ")
  );
}

function itemNamed(text) {
  return findAll('[role="tree"] [role="treeitem"]').find((item) =>
    item.textContent.trim().startsWith(text)
  );
}

const tree = <template>
  <ApiSections @asTree={{true}} @collapsable={{true}} />
</template>;

module("Integration | Component | Sidebar | Tree", function (hooks) {
  setupRenderingTest(hooks, { stubRouter: true });

  test("the sidebar is one tree, and its rows are its items", async function (assert) {
    configurePanel(this.owner, twoSections());
    await render(tree);

    assert.dom('[role="tree"]').exists({ count: 1 }, "there is a single tree");
    assert
      .dom('[role="tree"]')
      .hasAttribute("aria-label", "Sidebar", "the tree is named");
    assert.deepEqual(
      itemNames(),
      ["Guides", "Pages", "Reference", "Resources", "Tools"],
      "headers and links are items, in the order they are read"
    );
    assert.strictEqual(
      findAll('[role="tree"] li').filter(
        (row) => row.getAttribute("role") !== "none"
      ).length,
      0,
      "the list items themselves carry no role"
    );
  });

  test("the tree is a single tab stop", async function (assert) {
    configurePanel(this.owner, twoSections());
    await render(tree);

    assert.strictEqual(
      findAll('[role="tree"] [role="treeitem"][tabindex="0"]').length,
      1,
      "exactly one item is reachable with Tab"
    );
  });

  test("the arrow keys move between items and stop at the ends", async function (assert) {
    configurePanel(this.owner, twoSections());
    await render(tree);

    const first = itemNamed("Guides");
    await focus(first);

    await triggerKeyEvent(first, "keydown", "ArrowUp");
    assert.dom(first).isFocused("Up on the first item does not wrap");

    await triggerKeyEvent(first, "keydown", "ArrowDown");
    assert.dom(itemNamed("Pages")).isFocused("Down moves to the next item");

    await triggerKeyEvent(itemNamed("Pages"), "keydown", "ArrowUp");
    assert.dom(first).isFocused("Up moves back");

    const last = itemNamed("Tools");
    await focus(last);
    await triggerKeyEvent(last, "keydown", "ArrowDown");
    assert.dom(last).isFocused("Down on the last item does not wrap");
  });

  test("Home and End go to the first and last item", async function (assert) {
    configurePanel(this.owner, twoSections());
    await render(tree);

    const pages = itemNamed("Pages");
    await focus(pages);

    await triggerKeyEvent(pages, "keydown", "End");
    assert.dom(itemNamed("Tools")).isFocused("End goes to the last item");

    await triggerKeyEvent(itemNamed("Tools"), "keydown", "Home");
    assert.dom(itemNamed("Guides")).isFocused("Home goes to the first item");
  });

  test("Right expands a section and focus stays on its header", async function (assert) {
    configurePanel(this.owner, twoSections({ collapsedByDefault: true }));
    await render(tree);

    const header = itemNamed("Guides");
    await focus(header);
    assert.dom(header).hasAttribute("aria-expanded", "false");

    await triggerKeyEvent(header, "keydown", "ArrowRight");

    assert
      .dom(itemNamed("Guides"))
      .hasAttribute("aria-expanded", "true", "the section opens")
      .isFocused("and focus stays on the header");
  });

  test("Left collapses a section and focus stays on its header", async function (assert) {
    configurePanel(this.owner, twoSections());
    await render(tree);

    const header = itemNamed("Guides");
    await focus(header);
    assert.dom(header).hasAttribute("aria-expanded", "true");

    await triggerKeyEvent(header, "keydown", "ArrowLeft");

    assert
      .dom(itemNamed("Guides"))
      .hasAttribute("aria-expanded", "false", "the section closes")
      .isFocused("and focus stays on the header");
  });

  test("Right on an open section with no button of its own does nothing", async function (assert) {
    configurePanel(this.owner, twoSections());
    await render(tree);

    const header = itemNamed("Guides");
    await focus(header);

    await triggerKeyEvent(header, "keydown", "ArrowRight");

    assert
      .dom(itemNamed("Guides"))
      .isFocused("focus does not fall into the section");
  });

  test("Left on a link goes to the header of its section", async function (assert) {
    configurePanel(this.owner, twoSections());
    await render(tree);

    const page = itemNamed("Pages");
    await focus(page);

    await triggerKeyEvent(page, "keydown", "ArrowLeft");

    assert.dom(itemNamed("Guides")).isFocused();
  });

  test("Left on a closed nested section goes to the section that holds it", async function (assert) {
    configurePanel(this.owner, nestedSections());
    await render(tree);

    const nested = itemNamed("Docs");
    await focus(nested);
    await triggerKeyEvent(nested, "keydown", "ArrowLeft");
    assert
      .dom(itemNamed("Docs"))
      .hasAttribute("aria-expanded", "false", "the first press closes it");

    await triggerKeyEvent(itemNamed("Docs"), "keydown", "ArrowLeft");
    assert
      .dom(itemNamed("Guides"))
      .isFocused("the second press goes up to the parent section");
  });
});
