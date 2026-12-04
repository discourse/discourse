import { tracked } from "@glimmer/tracking";
import { hash } from "@ember/helper";
import {
  click,
  find,
  focus,
  render,
  rerender,
  settled,
  triggerEvent,
  waitUntil,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import Section from "discourse/components/sidebar/section";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import {
  centerOf,
  dragEvent,
  dragEventNow,
  dragOver,
  externalDragOver,
  simulateExternalDrag,
  startDrag,
} from "discourse/tests/helpers/ui-kit/drag-and-drop-helper";
import dDragAndDropSource from "discourse/ui-kit/modifiers/d-drag-and-drop-source";

/** A drag carrying a real URL, the way a link dragged from another tab arrives. */
function urlTransfer() {
  const dataTransfer = new DataTransfer();
  dataTransfer.setData("text/uri-list", "https://example.com/dropped");
  return dataTransfer;
}

/** Selected text, which may or may not turn out to contain a URL. */
function textTransfer() {
  const dataTransfer = new DataTransfer();
  dataTransfer.setData("text/html", "<p>some selected text</p>");
  dataTransfer.setData("text/plain", "some selected text");
  return dataTransfer;
}

function fileTransfer() {
  const dataTransfer = new DataTransfer();
  dataTransfer.items.add(
    new File(["payload"], "a.txt", { type: "text/plain" })
  );
  return dataTransfer;
}

/** Past the midpoint of every link, so a drop lands at the end of the list. */
function belowAllLinks() {
  return {
    clientY: find(".sidebar-section").getBoundingClientRect().bottom - 2,
  };
}

module("Integration | Component | Sidebar | Section", function (hooks) {
  setupRenderingTest(hooks);

  test("a clipped heading stays on one line as focus moves to its action", async function (assert) {
    const actions = [{ id: "options", title: "Options", action() {} }];
    await render(
      <template>
        <div style="width: 160px">
          <Section
            @collapsable={{true}}
            @headerActions={{actions}}
            @headerActionsIcon="ellipsis-vertical"
            @headerActionsInline={{true}}
            @headerLinkText="Starred channels"
            @sectionName="test"
          />
        </div>
      </template>
    );

    const heading = find(".sidebar-section-header");
    const label = find(".sidebar-section-header-text");
    const row = find(".sidebar-section-header-wrapper");
    const height = row.offsetHeight;
    heading.focus({ focusVisible: true });
    const scrolls = window.matchMedia(
      "(prefers-reduced-motion: no-preference) and (forced-colors: none)"
    ).matches;
    if (scrolls) {
      await waitUntil(() => label.scrollLeft !== 0);
    }
    assert.true(label.scrollWidth > label.clientWidth, "the title overflows");
    assert.strictEqual(label.scrollLeft !== 0, scrolls);
    assert.strictEqual(row.offsetHeight, height, "the row stays one line");

    await focus('[data-sidebar-action-id="options"]');
    assert.strictEqual(label.scrollLeft, 0, "the title returns to its start");
    assert.dom('[data-sidebar-action-id="options"]').isFocused();
  });

  test("inline header actions retain individual icons and callbacks", async function (assert) {
    this.headerActions = [
      {
        id: "show",
        icon: "eye",
        title: "Show all",
        action: () => assert.step("show"),
      },
      { id: "options", title: "Options", action: () => assert.step("options") },
    ];
    await render(
      <template>
        <Section
          @headerActions={{this.headerActions}}
          @headerActionsIcon="ellipsis-vertical"
          @headerActionsInline={{true}}
          @sectionName="test"
        />
      </template>
    );
    assert
      .dom(".sidebar-section-header-button")
      .exists({ count: 2 }, "both actions are separate buttons");
    assert
      .dom('[data-sidebar-action-id="show"] .d-icon-eye')
      .exists("the action has its own icon");
    assert
      .dom('[data-sidebar-action-id="options"] .d-icon-ellipsis-vertical')
      .exists("the shared icon remains a fallback");
    await click('[data-sidebar-action-id="show"]');
    await click('[data-sidebar-action-id="options"]');
    assert.verifySteps(
      ["show", "options"],
      "each action runs its own callback"
    );
  });

  test("inline actions retain focus when their state changes", async function (assert) {
    const headerActions = tracked([
      { id: "toggle", icon: "eye", title: "Show all", action() {} },
    ]);
    await render(
      <template>
        <Section
          @headerActions={{headerActions.value}}
          @headerActionsInline={{true}}
          @sectionName="test"
        />
      </template>
    );
    await focus('[data-sidebar-action-id="toggle"]');
    headerActions.value = [
      { id: "toggle", icon: "eye-slash", title: "Apply filters", action() {} },
    ];
    await settled();
    assert
      .dom('[data-sidebar-action-id="toggle"]')
      .isFocused("the updated action retains keyboard focus");
    assert
      .dom('[data-sidebar-action-id="toggle"] .d-icon-eye-slash')
      .exists("the icon reflects the new state");
  });

  test("multiple header actions default to a dropdown", async function (assert) {
    this.headerActions = [{ title: "First" }, { title: "Second" }];
    await render(
      <template>
        <Section @headerActions={{this.headerActions}} @sectionName="test" />
      </template>
    );
    assert
      .dom(".sidebar-section-header-dropdown")
      .exists("existing callers retain the dropdown");
    assert
      .dom(".sidebar-section-header-button")
      .doesNotExist("inline buttons are opt-in");
  });

  test("the header dropdown is a menu of menu items", async function (assert) {
    this.headerActions = [{ title: "First" }, { title: "Second" }];
    await render(
      <template>
        <Section
          @headerActions={{this.headerActions}}
          @headerLinkText="Categories"
          @sectionName="test"
        />
      </template>
    );
    await click(".sidebar-section-header-dropdown");

    assert
      .dom(".fk-d-menu")
      .doesNotHaveAttribute(
        "role",
        "the float does not announce itself as a dialog around the menu"
      );
    assert
      .dom(".fk-d-menu ul.dropdown-menu")
      .hasAttribute("role", "menu")
      .hasAttribute("aria-label", "Categories options");
    assert
      .dom(".sidebar-section-header-dropdown__item")
      .hasAttribute("role", "menuitem");
  });

  test("default displaySection value for section", async function (assert) {
    const template = <template>
      <Section
        @headerActions={{this.headerActions}}
        @headerActionsIcon="plus"
        @headerLinkText="test header"
        @headerLinkTitle="some title"
        @sectionName="test"
      />
    </template>;

    this.headerActions = [];
    await render(template);

    assert
      .dom(".sidebar-section-wrapper")
      .exists("section is displayed by default if no display arg is provided");
  });

  test("displaySection is dynamic based on argument", async function (assert) {
    const displaySection = tracked(false);
    const headerActions = [];

    const template = <template>
      <Section
        @displaySection={{displaySection.value}}
        @headerActions={{headerActions}}
        @headerActionsIcon="plus"
        @headerLinkText="test header"
        @headerLinkTitle="some title"
        @sectionName="test"
      />
    </template>;

    await render(template);

    assert
      .dom(".sidebar-section-wrapper")
      .doesNotExist("section is not displayed");

    displaySection.value = true;
    await rerender();
    assert.dom(".sidebar-section-wrapper").exists("section is displayed");
  });

  test("can expand and collapse content when section is collapsible", async function (assert) {
    const template = <template>
      <Section
        @collapsable={{true}}
        @headerActions={{this.headerActions}}
        @headerActionsIcon="plus"
        @headerLinkText="test header"
        @headerLinkTitle="some title"
        @sectionName="test"
      />
    </template>;

    this.headerActions = [];
    await render(template);

    assert.dom(".sidebar-section-content").exists("shows content by default");

    await click(".sidebar-section-header-caret");

    assert
      .dom(".sidebar-section-content")
      .doesNotExist("does not show content after collapsing");
  });

  test("accepts web link drops when enabled", async function (assert) {
    this.onLinkDrop = (source, linkDropIndex) => {
      assert.step("drop");
      assert.strictEqual(
        source.getURLs()[0],
        "https://example.com/dropped",
        "passes the dropped payload to the handler"
      );
      assert.strictEqual(linkDropIndex, 2, "drops after the final link");
    };

    await render(
      <template>
        <Section
          @headerLinkText="test header"
          @linkDropEnabled={{true}}
          @onLinkDrop={{this.onLinkDrop}}
          @sectionName="test"
        >
          <li data-sidebar-custom-link="true">First link</li>
          <li data-sidebar-custom-link="true">Second link</li>
        </Section>
      </template>
    );

    const dataTransfer = urlTransfer();
    await externalDragOver(".sidebar-section", {
      dataTransfer,
      coordinates: belowAllLinks(),
    });

    assert
      .dom(".sidebar-section")
      .hasClass("is-link-drop-active", "shows an active drop state");
    assert
      .dom(".sidebar-section-link-drop-indicator")
      .exists("shows where the link will be appended");

    await triggerEvent(".sidebar-section", "drop", {
      dataTransfer,
      ...belowAllLinks(),
    });

    assert.verifySteps(["drop"], "invokes the drop handler once");
    assert
      .dom(".sidebar-section")
      .doesNotHaveClass("is-link-drop-active", "clears the drop state");
    assert
      .dom(".sidebar-section-link-drop-indicator")
      .doesNotExist("clears the insertion indicator");
  });

  test("does not advertise ambiguous text as a link", async function (assert) {
    await render(
      <template>
        <Section
          @headerLinkText="test header"
          @linkDropEnabled={{true}}
          @sectionName="test"
        />
      </template>
    );

    await externalDragOver(".sidebar-section", {
      dataTransfer: textTransfer(),
    });

    assert
      .dom(".sidebar-section")
      .doesNotHaveClass(
        "is-link-drop-active",
        "does not show a drop affordance for selected text"
      );
  });

  test("stays active while the cursor is over its own contents", async function (assert) {
    await render(
      <template>
        <Section
          @headerLinkText="test header"
          @linkDropEnabled={{true}}
          @sectionName="test"
        />
      </template>
    );

    const dataTransfer = urlTransfer();
    await externalDragOver(".sidebar-section", { dataTransfer });

    // Driven event by event: the header text is deliberately not a drop target,
    // which is what this test is about, so the helper's registration guard
    // would refuse it.
    const overHeader = centerOf(".sidebar-section-header-text");
    await dragEvent(".sidebar-section-header-text", "dragenter", {
      dataTransfer,
      ...overHeader,
    });
    await dragEvent(".sidebar-section-header-text", "dragover", {
      dataTransfer,
      ...overHeader,
    });

    assert
      .dom(".sidebar-section")
      .hasClass(
        "is-link-drop-active",
        "a descendant that is not itself a drop target does not take the section's place"
      );

    await triggerEvent(".sidebar-section", "dragleave", { dataTransfer });

    assert
      .dom(".sidebar-section")
      .doesNotHaveClass(
        "is-link-drop-active",
        "clears the state after leaving the section"
      );
  });

  test("clears the drop state when the drag is abandoned", async function (assert) {
    await render(
      <template>
        <Section
          @headerLinkText="test header"
          @linkDropEnabled={{true}}
          @sectionName="test"
        />
      </template>
    );

    const dataTransfer = urlTransfer();
    await externalDragOver(".sidebar-section", { dataTransfer });
    assert
      .dom(".sidebar-section")
      .hasClass("is-link-drop-active", "shows the active drop state");

    await triggerEvent(document, "dragend", { dataTransfer });

    assert
      .dom(".sidebar-section")
      .doesNotHaveClass(
        "is-link-drop-active",
        "a drag released outside any target still ends the hover state"
      );
  });

  test("does not accept non-link drops", async function (assert) {
    this.onLinkDrop = () => assert.step("drop");

    await render(
      <template>
        <Section
          @headerLinkText="test header"
          @linkDropEnabled={{true}}
          @onLinkDrop={{this.onLinkDrop}}
          @sectionName="test"
        />
      </template>
    );

    await simulateExternalDrag(".sidebar-section", {
      dataTransfer: fileTransfer(),
    });

    assert
      .dom(".sidebar-section")
      .doesNotHaveClass("is-link-drop-active", "does not show a drop state");
    assert.verifySteps([], "does not invoke the drop handler");
  });

  test("does not accept web link drops when disabled", async function (assert) {
    this.onLinkDrop = () => assert.step("drop");

    await render(
      <template>
        <Section
          @headerLinkText="test header"
          @linkDropEnabled={{false}}
          @onLinkDrop={{this.onLinkDrop}}
          @sectionName="test"
        />
      </template>
    );

    await simulateExternalDrag(".sidebar-section", {
      dataTransfer: urlTransfer(),
    });

    assert
      .dom(".sidebar-section")
      .doesNotHaveClass("is-link-drop-active", "does not show a drop state");
    assert.verifySteps([], "does not invoke the drop handler");
  });

  module("dragging over a collapsed section", function () {
    const collapsedSection = <template>
      <Section
        @collapsable={{true}}
        @headerLinkText="test header"
        @linkDropEnabled={{true}}
        @onLinkDrop={{@onLinkDrop}}
        @sectionName="test"
      >
        <li data-sidebar-custom-link="true">First link</li>
        <li data-sidebar-custom-link="true">Second link</li>
      </Section>
    </template>;

    async function renderCollapsed(onLinkDrop) {
      await render(
        <template><collapsedSection @onLinkDrop={{onLinkDrop}} /></template>
      );
      await click(".sidebar-section-header-caret");
    }

    test("opens under a link held over it", async function (assert) {
      await renderCollapsed();

      assert
        .dom(".sidebar-section-content")
        .doesNotExist("starts collapsed, so there is nothing to aim at");

      await externalDragOver(".sidebar-section", {
        dataTransfer: urlTransfer(),
      });

      assert
        .dom(".sidebar-section-content")
        .exists(
          "holding a link over a collapsed section opens it, so the drop can be aimed at a row"
        );
    });

    test("opens under one of its own links being moved over it", async function (assert) {
      const movable = <template>
        <div
          data-test-row
          {{dDragAndDropSource
            type="sidebar-link"
            data=(hash sectionId=1 linkId=2 index=0)
            effectAllowed="move"
          }}
        >a row from elsewhere</div>
        <collapsedSection />
      </template>;
      await render(movable);
      await click(".sidebar-section-header-caret");

      assert.dom(".sidebar-section-content").doesNotExist("starts collapsed");

      const dataTransfer = new DataTransfer();
      await startDrag("[data-test-row]", { dataTransfer });
      await dragOver(".sidebar-section", { dataTransfer });
      await settled();

      assert
        .dom(".sidebar-section-content")
        .exists(
          "a link being moved opens a collapsed section the same way an incoming one does"
        );
    });

    test("appends rather than claiming the top while still closed", async function (assert) {
      let index = "not called";
      await renderCollapsed((_source, linkDropIndex) => {
        index = linkDropIndex;
      });

      const aim = {
        dataTransfer: urlTransfer(),
        ...centerOf(".sidebar-section"),
        ...belowAllLinks(),
      };
      // All in one task, so the dwell timer cannot open the section before
      // the drop lands.
      dragEventNow(".sidebar-section", "dragenter", aim);
      dragEventNow(".sidebar-section", "dragover", aim);
      dragEventNow(".sidebar-section", "drop", aim);
      await settled();

      assert.strictEqual(
        index,
        undefined,
        "a section showing no rows has no position to report, so the link goes to the end rather than ahead of links the user cannot see"
      );
    });

    test("closes again when the link wanders off before dropping", async function (assert) {
      await renderCollapsed();

      const dataTransfer = urlTransfer();
      await externalDragOver(".sidebar-section", { dataTransfer });
      assert.dom(".sidebar-section-content").exists("the dwell opened it");

      const { left, bottom } = find(".sidebar-section").getBoundingClientRect();
      await dragEvent(document.body, "dragover", {
        dataTransfer,
        clientX: left,
        clientY: bottom + 50,
      });
      await settled();

      assert
        .dom(".sidebar-section-content")
        .doesNotExist(
          "a drag that wanders off undoes the reveal, leaving the section as the user had it"
        );
    });

    test("stays open after the link is dropped into it", async function (assert) {
      const dropped = [];
      await renderCollapsed((link) => dropped.push(link));

      await simulateExternalDrag(".sidebar-section", {
        dataTransfer: urlTransfer(),
      });

      assert.strictEqual(dropped.length, 1, "the drop landed");
      assert
        .dom(".sidebar-section-content")
        .exists("the section keeps showing the link the user just dropped");
    });
  });
});
