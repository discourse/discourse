import { tracked } from "@glimmer/tracking";
import { getOwner } from "@ember/owner";
import {
  click,
  fillIn,
  find,
  findAll,
  focus,
  render,
  settled,
  triggerKeyEvent,
  waitFor,
  waitUntil,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import DTooltip from "discourse/float-kit/components/d-tooltip";
import { forceMobile } from "discourse/lib/mobile";
import { capabilities } from "discourse/services/capabilities";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import {
  DefaultHost,
  Host,
  ITEMS,
  optionWithText,
} from "discourse/tests/helpers/ui-kit/select/d-select-hosts";
import {
  disableVirtualization,
  enableVirtualization,
} from "discourse/ui-kit/-internals/windowing/virtualizer";
import DSelect from "discourse/ui-kit/select/d-select";
import { selectOption } from "discourse/ui-kit/select/select-engine";

module(
  "Integration | ui-kit | select | DSelect | button variant",
  function (hooks) {
    setupRenderingTest(hooks);

    // VoiceOver in Safari reads the active option only from a field with the combobox role.
    test("opens into an expanded combo box filter + listbox with wired ids, and filters as you type", async function (assert) {
      await render(<template><Host @variant="button" /></template>);
      await click(".d-select__trigger");

      assert
        .dom(".d-select__filter")
        .hasAttribute("aria-autocomplete", "list")
        .hasAttribute("role", "combobox")
        .hasAttribute("type", "text")
        .hasAttribute("aria-expanded", "true")
        .hasAttribute("aria-haspopup", "listbox");
      assert.dom("[role='listbox']").exists("results are a listbox");
      assert.dom("[role='option']").exists({ count: 3 }, "one option per item");

      const listboxId = document
        .querySelector("[role='listbox']")
        .getAttribute("id");
      assert
        .dom(".d-select__filter")
        .hasAttribute(
          "aria-controls",
          listboxId,
          "aria-controls points at the listbox"
        );

      await fillIn(".d-select__filter", "ban");
      assert.dom("[role='option']").exists({ count: 1 });
      assert.dom("[role='option']").hasText("Banana");

      await fillIn(".d-select__filter", "cherry p");
      assert
        .dom("[role='option']")
        .hasText("Cherry pie", "spaces reach the filter");
    });

    /**
     * Holds animation frames until the returned function runs them, so a test can act between the
     * update that opens the list and the next painted frame.
     */
    function holdFrames() {
      const frames = [];
      const stub = sinon
        .stub(window, "requestAnimationFrame")
        .callsFake((callback) => frames.push(callback));
      return () => {
        stub.restore();
        frames.splice(0).forEach((callback) => callback(performance.now()));
      };
    }

    /** Presses a key on the trigger without settling, so the next frame stays held. */
    function pressOnTrigger(key) {
      find(".d-select__trigger").dispatchEvent(
        new KeyboardEvent("keydown", { key, bubbles: true, cancelable: true })
      );
    }

    // VoiceOver in Safari keeps its cursor on the trigger when the field takes focus in the update
    // that opens the list. Other browsers don't need the wait. iOS shows its keyboard only for
    // focus taken during the opening gesture, and the mobile modal moves focus itself as it opens.
    for (const { where, safari, ios, mobile } of [
      { where: "in Safari", safari: true },
      { where: "in other browsers", safari: false },
      { where: "on iOS", safari: true, ios: true },
      { where: "in the mobile modal", safari: true, mobile: true },
    ]) {
      const delayed = where === "in Safari";
      test(`the search field takes focus ${delayed ? "a painted frame after the list opens" : "at once"} ${where}`, async function (assert) {
        sinon.stub(capabilities, "isSafari").value(safari);
        sinon.stub(capabilities, "isIOS").value(Boolean(ios));
        if (mobile) {
          forceMobile();
        }
        await render(<template><Host @variant="button" /></template>);
        await focus(".d-select__trigger");
        const runFrames = holdFrames();
        pressOnTrigger("Enter");
        await waitUntil(() => find(".d-select__filter"));

        if (delayed) {
          assert
            .dom(".d-select__trigger")
            .isFocused("the trigger keeps focus until a frame is painted");
        } else {
          assert
            .dom(".d-select__filter")
            .isFocused("the field takes focus in the opening update");
        }

        runFrames();
        await settled();
        assert
          .dom(".d-select__filter")
          .isFocused("the field has focus once the list is shown");
      });
    }

    test("in Safari, an arrow pressed before the search field takes focus moves through the list", async function (assert) {
      sinon.stub(capabilities, "isSafari").value(true);
      await render(<template><Host @variant="button" /></template>);
      await focus(".d-select__trigger");
      const runFrames = holdFrames();
      pressOnTrigger("Enter");
      await waitUntil(() => find(".d-select__filter"));
      pressOnTrigger("ArrowDown");
      runFrames();
      await settled();

      assert.dom(".d-select__filter").isFocused();
      assert
        .dom("[role='option'].--active")
        .hasText("Apple", "the arrow reached the list");
    });

    test("in Safari, focus that leaves before the search field takes it stays where it went", async function (assert) {
      sinon.stub(capabilities, "isSafari").value(true);
      await render(
        <template>
          <button class="elsewhere" type="button">Elsewhere</button>
          <Host @variant="button" />
        </template>
      );
      await focus(".d-select__trigger");
      const runFrames = holdFrames();
      pressOnTrigger("Enter");
      await waitUntil(() => find(".d-select__filter"));
      find(".elsewhere").focus();
      runFrames();
      await settled();

      assert
        .dom(".elsewhere")
        .isFocused("the delayed focus doesn't pull it back");
    });

    // A new search that keeps the count still says it, or the reader can't tell the search ran.
    test("a new search with an unchanged count says the count again", async function (assert) {
      const announce = sinon.spy(
        getOwner(this).lookup("service:a11y"),
        "announce"
      );
      await render(<template><Host @variant="button" /></template>);
      await click(".d-select__trigger");
      await fillIn(".d-select__filter", "b");

      announce.resetHistory();

      await fillIn(".d-select__filter", "ba");

      assert
        .dom("[role='option'].--active")
        .doesNotExist("no row holds the cursor to report the set");
      assert.strictEqual(
        announce.withArgs(sinon.match(/result/), "polite").callCount,
        1,
        "the second search says its count, the same as the first's"
      );
    });

    test("the trigger is a disclosure button that Enter, Space, a letter and click open", async function (assert) {
      await render(<template><Host @variant="button" /></template>);

      // The trigger is a disclosure that opens the panel; the panel's field is the combo box.
      assert
        .dom(".d-select__trigger")
        .hasAttribute("role", "button", "the trigger is a disclosure button")
        .hasAttribute(
          "aria-haspopup",
          "dialog",
          "haspopup names the popup container, which is a dialog holding the filter and the list"
        )
        .hasAttribute("tabindex", "0", "the trigger is focusable")
        .hasAttribute("aria-expanded", "false");

      await focus(".d-select__trigger");
      await triggerKeyEvent(".d-select__trigger", "keydown", "Enter");
      assert.dom("[role='listbox']").exists("Enter opens the list");
      assert.dom(".d-select__trigger").hasAttribute("aria-expanded", "true");

      await render(<template><Host @variant="button" /></template>);
      await focus(".d-select__trigger");
      await triggerKeyEvent(".d-select__trigger", "keydown", " ");
      assert.dom("[role='listbox']").exists("Space opens the disclosure");

      await triggerKeyEvent(".d-select__filter", "keydown", "Escape");
      assert.dom("[role='listbox']").doesNotExist("Escape closes it again");

      await click(".d-select__trigger");
      assert.dom("[role='listbox']").exists("click opens the disclosure");

      await render(<template><Host @variant="button" /></template>);
      await focus(".d-select__trigger");
      await triggerKeyEvent(".d-select__trigger", "keydown", "C");
      assert
        .dom(".d-select__filter")
        .isFocused("a letter opens the disclosure into its search")
        .hasValue("C", "and starts the search with it");
      assert
        .dom("[role='option']")
        .hasText("Cherry pie", "the list is already narrowed");
      assert.strictEqual(
        document.querySelector(".d-select__filter").selectionStart,
        1,
        "the caret follows the letter, so typing goes on after it"
      );
    });

    test("ArrowDown + Enter and a pointer click select an option and close", async function (assert) {
      for (const [name, pick] of [
        [
          "keyboard",
          async () => {
            await fillIn(".d-select__filter", "app");
            await triggerKeyEvent(".d-select__filter", "keydown", "ArrowDown");
            await triggerKeyEvent(".d-select__filter", "keydown", "Enter");
          },
        ],
        ["pointer", () => click("[role='option'][aria-selected='false']")],
      ]) {
        await render(<template><Host @variant="button" /></template>);
        await click(".d-select__trigger");
        await pick();

        assert
          .dom("[role='listbox']")
          .doesNotExist(`${name}: selecting closes the menu`);
        assert
          .dom(".d-select__value")
          .hasText("Apple", `${name}: the trigger shows the pick`);
      }
    });

    test("uses default labels when presentation blocks are omitted", async function (assert) {
      await render(
        <template><DefaultHost @value={{2}} @variant="button" /></template>
      );

      assert
        .dom(".d-select__value")
        .hasText("Banana", "the button trigger uses the selection fallback");

      await click(".d-select__trigger");
      assert
        .dom("[role='option']")
        .exists({ count: 3 }, "the block-free button renders every option")
        .hasText("Apple", "option rows use the item fallback");
    });

    // The query lives in the panel, detached from the trigger that shows the value, so a kept
    // query would narrow the reopened list by a term the reader can no longer see.
    test("closing clears the panel filter so the next open starts whole", async function (assert) {
      await render(
        <template><DSelect @options={{ITEMS}} @variant="button" /></template>
      );

      await click(".d-select__trigger");
      await fillIn(".d-select__filter", "ban");
      assert
        .dom("[role='option']")
        .exists({ count: 1 }, "the query narrows the list while open");

      await triggerKeyEvent(".d-select__filter", "keydown", "Escape");
      await click(".d-select__trigger");

      // Both halves matter: clearing only the visible input would leave the engine still
      // filtering, so the row count is what proves the query itself is gone.
      assert
        .dom(".d-select__filter")
        .hasValue("", "the filter input reopens empty");
      assert
        .dom("[role='option']")
        .exists({ count: ITEMS.length }, "and the whole list is back");
    });

    test("reopening a select clears a previous roving highlight", async function (assert) {
      await render(
        <template><DSelect @options={{ITEMS}} @variant="button" /></template>
      );

      await click(".d-select__trigger");
      assert
        .dom("[role='option'].--active")
        .doesNotExist("a button select opens with no highlight");

      await triggerKeyEvent(".d-select__filter", "keydown", "ArrowDown");
      assert
        .dom("[role='option'].--active")
        .exists("arrowing down seeds the highlight");

      await triggerKeyEvent(".d-select__filter", "keydown", "Escape");
      await click(".d-select__trigger");
      assert
        .dom("[role='option'].--active")
        .doesNotExist("reopening does not restore the stale highlight");
    });
  }
);
module(
  "Integration | ui-kit | select | DSelect | popup role",
  function (hooks) {
    setupRenderingTest(hooks);

    // A panel that holds only the list (a select-only combobox, or a typeahead whose input lives in
    // the trigger) must not put a dialog between the combobox and its options, as APG describes.
    test("a select-only or typeahead panel does not wrap its listbox in a dialog", async function (assert) {
      for (const variant of ["static", "typeahead"]) {
        await render(<template><Host @variant={{variant}} /></template>);
        await click("[role='combobox']");

        assert.dom("[role='listbox']").exists(`${variant}: the list is open`);
        assert
          .dom(".d-select__filter")
          .doesNotExist(`${variant}: no query input sits in the panel`);
        assert
          .dom(".d-select__content")
          .hasAttribute(
            "role",
            "none",
            `${variant}: the panel is a presentational container, not a dialog`
          );
        assert
          .dom("[role='dialog']")
          .doesNotExist(
            `${variant}: nothing between the combobox and its options is a dialog`
          );
        await dSelect().close();
      }
    });

    // A panel with its own query input is the dialog its trigger's `aria-haspopup` promises.
    test("a panel with a query input keeps its dialog role", async function (assert) {
      await render(<template><Host @variant="button" /></template>);
      await click(".d-select__trigger");

      assert.dom("[role='listbox']").exists("the list is open");
      assert
        .dom(".d-select__content")
        .hasAttribute(
          "role",
          "dialog",
          "a searchable panel stays a dialog, matching aria-haspopup"
        );
    });
  }
);
module("Integration | ui-kit | select | DSelect | static", function (hooks) {
  setupRenderingTest(hooks);

  test("the trigger itself is a select-only combobox (no filter input)", async function (assert) {
    await render(<template><Host @variant="static" /></template>);

    assert
      .dom(".d-select__trigger")
      .hasAttribute("role", "combobox", "the trigger is the combobox")
      .hasAttribute("aria-haspopup", "listbox")
      .hasAttribute("tabindex", "0", "the trigger is focusable")
      .hasAttribute("aria-expanded", "false");
    assert
      .dom("input[role='combobox']")
      .doesNotExist("no filter input — the trigger is the combobox");

    await click(".d-select__trigger");

    assert.dom("[role='listbox']").exists();
    assert.dom("[role='option']").exists({ count: 3 });

    const listboxId = document.querySelector("[role='listbox']").id;
    assert
      .dom(".d-select__trigger")
      .hasAttribute("aria-expanded", "true")
      .hasAttribute(
        "aria-controls",
        listboxId,
        "aria-controls points at the open listbox"
      );

    await click("[role='option']");
    assert.dom("[role='listbox']").doesNotExist("selecting closes (single)");
    assert.dom(".d-select__value").hasText("Apple");
  });

  test("keyboard opening keeps focus on the trigger and activates the first option through aria-activedescendant", async function (assert) {
    await render(<template><Host @variant="static" /></template>);

    await focus(".d-select__trigger");
    await triggerKeyEvent(".d-select__trigger", "keydown", "ArrowDown");

    assert.dom("[role='listbox']").exists("ArrowDown opens the list");
    assert
      .dom(".d-select__trigger")
      .isFocused("focus stays on the combobox trigger");
    assert
      .dom("[role='option'][tabindex='0']")
      .doesNotExist(
        "options are not roving tab stops (active-descendant mode)"
      );

    await render(<template><Host @variant="static" /></template>);

    await focus(".d-select__trigger");
    await triggerKeyEvent(".d-select__trigger", "keydown", "Enter");

    const firstOptionId = find("[role='option']").id;
    assert
      .dom(".d-select__trigger")
      .hasAttribute(
        "aria-activedescendant",
        firstOptionId,
        "Enter activates the first option on open"
      );
    assert
      .dom("[role='option']")
      .hasClass("--active", "the active option has the visual active state");

    await triggerKeyEvent(".d-select__trigger", "keydown", "Escape");
    await triggerKeyEvent(".d-select__trigger", "keydown", "ArrowDown");

    assert
      .dom(".d-select__trigger")
      .hasAttribute(
        "aria-activedescendant",
        find("[role='option']").id,
        "ArrowDown also activates the first option on open"
      );

    await render(<template><Host @variant="static" /></template>);
    await focus(".d-select__trigger");
    await triggerKeyEvent(".d-select__trigger", "keydown", " ");

    assert
      .dom(".d-select__trigger")
      .hasAttribute(
        "aria-activedescendant",
        find("[role='option']").id,
        "Space opens the list and activates the first option"
      );
  });

  test("a static select first drawn narrow gets the keyboard once the window widens", async function (assert) {
    const narrow = tracked(true);
    const site = this.owner.lookup("service:site");
    Object.defineProperty(site, "mobileView", {
      configurable: true,
      get: () => narrow.value,
    });

    try {
      await render(<template><Host @variant="static" /></template>);
      narrow.value = false;
      await settled();

      await focus(".d-select__trigger");
      await triggerKeyEvent(".d-select__trigger", "keydown", "Enter");

      assert
        .dom(".d-select__trigger")
        .hasAttribute(
          "aria-activedescendant",
          find("[role='option']").id,
          "the trigger points at the first option, as on a wide first render"
        );
    } finally {
      delete site.mobileView;
    }
  });

  test("keyboard opening skips a disabled first option", async function (assert) {
    const items = [
      selectOption({ id: 1, name: "Apple" }, { disabled: true }),
      { id: 2, name: "Banana" },
    ];

    await render(
      <template>
        <DSelect
          @identifier="test-select"
          @options={{items}}
          @variant="static"
        />
      </template>
    );
    await focus(".d-select__trigger");
    await triggerKeyEvent(".d-select__trigger", "keydown", "Enter");

    assert
      .dom(".d-select__trigger")
      .hasAttribute(
        "aria-activedescendant",
        findAll("[role='option']")[1].id,
        "the cursor lands on the first enabled option"
      );
  });

  test("typing a letter highlights the next option whose name starts with it, and opens a closed list on it", async function (assert) {
    await render(<template><Host @variant="static" /></template>);

    await focus(".d-select__trigger");
    await triggerKeyEvent(".d-select__trigger", "keydown", "Enter");
    await triggerKeyEvent(".d-select__trigger", "keydown", "C");

    assert
      .dom(".d-select__trigger")
      .hasAttribute(
        "aria-activedescendant",
        optionWithText("Cherry pie").id,
        "the highlight moves to the match"
      )
      .isFocused("focus stays on the combobox trigger");

    await triggerKeyEvent(".d-select__trigger", "keydown", "Enter");

    assert.dom(".d-select__value").hasText("Cherry pie");

    await render(<template><Host @variant="static" /></template>);

    await focus(".d-select__trigger");
    await triggerKeyEvent(".d-select__trigger", "keydown", "C");

    assert.dom("[role='listbox']").exists("the letter opens the list");
    assert
      .dom(".d-select__trigger")
      .hasAttribute(
        "aria-activedescendant",
        optionWithText("Cherry pie").id,
        "the highlight starts on the match"
      )
      .isFocused("focus stays on the combobox trigger");
  });

  test("letters typed into an empty list are not replayed when it next opens", async function (assert) {
    const options = tracked([]);
    await render(
      <template>
        <DefaultHost @options={{options.value}} @variant="static" />
      </template>
    );

    await focus(".d-select__trigger");
    await triggerKeyEvent(".d-select__trigger", "keydown", "C");
    await triggerKeyEvent(".d-select__trigger", "keydown", "Escape");
    options.value = [
      { id: 1, name: "Apple" },
      { id: 2, name: "Cherry" },
    ];
    await settled();
    await triggerKeyEvent(".d-select__trigger", "keydown", "Enter");

    assert
      .dom(".d-select__trigger")
      .hasAttribute(
        "aria-activedescendant",
        optionWithText("Apple").id,
        "the list opens on its first option, not on the old letter's match"
      );
  });

  test("letters typed while the list opens all narrow the match", async function (assert) {
    const options = [
      { id: 1, name: "Apple" },
      { id: 2, name: "Cherry" },
      { id: 3, name: "Chocolate" },
    ];
    await render(
      <template>
        <DefaultHost @options={{options}} @variant="static" />
      </template>
    );

    const trigger = find(".d-select__trigger");
    trigger.focus();
    for (const key of ["c", "h", "o"]) {
      trigger.dispatchEvent(
        new KeyboardEvent("keydown", { key, bubbles: true, cancelable: true })
      );
    }
    await settled();

    assert
      .dom(trigger)
      .hasAttribute(
        "aria-activedescendant",
        optionWithText("Chocolate").id,
        "no letter is lost to the list mounting"
      );
  });

  test("keyboard lifecycle gates aria-controls and restores trigger focus", async function (assert) {
    await render(<template><Host @variant="static" /></template>);

    assert
      .dom(".d-select__trigger")
      .doesNotHaveAttribute(
        "aria-controls",
        "a closed trigger does not reference an unrendered listbox"
      );

    await focus(".d-select__trigger");
    await triggerKeyEvent(".d-select__trigger", "keydown", "Enter");

    const listbox = find("[role='listbox']");
    assert
      .dom(".d-select__trigger")
      .isFocused("Enter leaves DOM focus on the trigger")
      .hasAttribute(
        "aria-controls",
        listbox.id,
        "the open trigger references the rendered listbox"
      );

    await triggerKeyEvent(".d-select__trigger", "keydown", "Escape");
    assert.dom("[role='listbox']").doesNotExist("Escape closes the listbox");
    assert
      .dom(".d-select__trigger")
      .isFocused("closing restores focus to the trigger")
      .doesNotHaveAttribute(
        "aria-controls",
        "closing removes the stale listbox reference"
      );
  });

  test("uses default labels when presentation blocks are omitted", async function (assert) {
    await render(
      <template><DefaultHost @value={{2}} @variant="static" /></template>
    );

    assert
      .dom(".d-select__value")
      .hasText("Banana", "the static trigger uses the selection fallback");

    await click(".d-select__trigger");
    assert
      .dom("[role='option']")
      .exists({ count: 3 }, "the block-free static select renders every option")
      .hasText("Apple", "option rows use the item fallback");
  });

  test("a static combobox leaves its value to its contents while it can take focus, and keeps it in its name when disabled", async function (assert) {
    for (const disabled of [false, true]) {
      await render(
        <template>
          <DSelect
            class="kt"
            @disabled={{disabled}}
            @options={{ITEMS}}
            @texts={{hash ariaLabel="Fruit"}}
            @value={{2}}
            @variant="static"
          />
        </template>
      );

      if (disabled) {
        assert
          .dom(".kt")
          .doesNotHaveAttribute("tabindex", "it leaves the tab order")
          .hasAria(
            "label",
            "Fruit, Banana",
            "browsers expose no value for a combobox that can't take focus"
          );
      } else {
        assert
          .dom(".kt")
          .hasAttribute("role", "combobox")
          .hasAria("label", "Fruit", "the value is not spoken twice")
          .hasText("Banana", "the value is the combobox's contents");
      }
    }
  });

  test("focus leaving the trigger for another field closes it", async function (assert) {
    await render(
      <template>
        <button class="outside" type="button">outside</button>
        <Host @variant="static" />
      </template>
    );
    await focus(".d-select__trigger");
    await triggerKeyEvent(".d-select__trigger", "keydown", "Enter");
    assert.dom("[role='listbox']").exists();

    await focus(".outside");

    assert.dom("[role='listbox']").doesNotExist("Shift+Tab out closes");
  });

  test("focus moving from the trigger into the panel keeps it open", async function (assert) {
    await render(
      <template>
        <DSelect @options={{ITEMS}} @variant="static">
          <:footer>
            <button class="footer-action" type="button">Act</button>
          </:footer>
        </DSelect>
      </template>
    );
    await focus(".d-select__trigger");
    await triggerKeyEvent(".d-select__trigger", "keydown", "Enter");

    await focus(".footer-action");

    assert.dom("[role='listbox']").exists("Tab into the footer stays open");
  });
});
module(
  "Integration | ui-kit | select | DSelect | static, mobile",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      forceMobile();
      // Window the list as production does; tests otherwise render every row at once.
      enableVirtualization();
    });

    hooks.afterEach(function () {
      disableVirtualization();
    });

    /**
     * Checks that the open modal list put focus on `entry`, that ArrowDown moves it to `next`,
     * that typing the first letter of `entry` brings focus back to it, and that Escape closes
     * only the modal.
     */
    async function assertModalListFocus(assert, entry, next, label) {
      assert
        .dom(".fk-d-menu-modal")
        .exists(`${label}: the static select renders in a mobile modal`);
      assert
        .dom(".fk-d-menu-modal input")
        .doesNotExist(`${label}: the modal has no search input to hold focus`);

      const entryOption = optionWithText(entry);
      assert.strictEqual(
        document.activeElement,
        entryOption,
        `${label}: real DOM focus moves to ${entry} inside the modal`
      );
      assert
        .dom(entryOption)
        .hasAttribute(
          "tabindex",
          "0",
          `${label}: the focused option is the roving tab stop`
        );
      assert
        .dom(".fk-d-menu-modal [role='option'][tabindex='0']")
        .exists({ count: 1 }, `${label}: the other options are not tab stops`);
      assert
        .dom(".d-select__trigger")
        .isNotFocused(
          `${label}: focus is not stranded on the trigger outside the modal`
        )
        .doesNotHaveAttribute(
          "aria-activedescendant",
          `${label}: focus mode does not use the out-of-modal trigger as a controller`
        );

      await triggerKeyEvent(document.activeElement, "keydown", "ArrowDown");

      assert.strictEqual(
        document.activeElement,
        optionWithText(next),
        `${label}: ArrowDown moves focus to ${next}`
      );

      await triggerKeyEvent(document.activeElement, "keydown", entry[0]);

      assert.strictEqual(
        document.activeElement,
        optionWithText(entry),
        `${label}: typing "${entry[0]}" moves focus back to ${entry}`
      );

      await triggerKeyEvent(document.activeElement, "keydown", "Escape");

      assert
        .dom(".fk-d-menu-modal")
        .doesNotExist(`${label}: Escape closes the modal`);
      assert
        .dom(".d-select__trigger")
        .isFocused(`${label}: focus returns to the trigger`);
    }

    const scenarios = [
      {
        name: "with nothing selected",
        entry: "Apple",
        next: "Banana",
        Select: <template><Host @variant="static" /></template>,
      },
      {
        name: "with a value selected",
        entry: "Banana",
        next: "Cherry pie",
        Select: <template><Host @value={{2}} @variant="static" /></template>,
      },
    ];

    test("the modal list with or without a value takes focus, roves it, types to select and closes alone", async function (assert) {
      for (const { name, entry, next, Select } of scenarios) {
        await render(<template><Select /></template>);
        await focus(".d-select__trigger");
        await triggerKeyEvent(".d-select__trigger", "keydown", "Enter");

        await assertModalListFocus(assert, entry, next, name);
      }
    });

    test("the modal list whose options load after it opens takes focus, roves it, types to select and closes alone", async function (assert) {
      const pending = deferredLoad();
      let loadCalls = 0;
      const load = () => {
        loadCalls++;
        return pending.promise;
      };
      const resolveValue = (value) => ITEMS.find((item) => item.id === value);

      await render(
        <template>
          <DSelect
            @identifier="test-select"
            @load={{load}}
            @resolveValue={{resolveValue}}
            @value={{2}}
            @variant="static"
          />
        </template>
      );
      assert.strictEqual(loadCalls, 0, "nothing loads before the list opens");

      await focus(".d-select__trigger");
      const opening = triggerKeyEvent(".d-select__trigger", "keydown", "Enter");
      try {
        await waitFor(".fk-d-menu-modal .d-select__skeleton");
        assert.strictEqual(
          loadCalls,
          1,
          "the list mounts before its options arrive"
        );
      } finally {
        pending.resolve(ITEMS);
      }
      await opening;
      // The rows mount once the browser reports the list's height, which can come after
      // `settled()`; the focus they take is what this test checks.
      await waitUntil(() => optionWithText("Banana"));
      await settled();

      await assertModalListFocus(
        assert,
        "Banana",
        "Cherry pie",
        "options that load after it opens"
      );
    });

    test("removing the last held item with nothing else listed moves focus to it, listed again", async function (assert) {
      const held = tracked([ITEMS[0].id]);
      const update = (value) => (held.value = value);
      const options = [ITEMS[0]];
      await render(
        <template>
          <DSelect
            @hideSelected={{true}}
            @multiple={{true}}
            @onChange={{update}}
            @options={{options}}
            @value={{held.value}}
            @variant="static"
          />
        </template>
      );
      await click(".d-select__trigger");
      await focus(".fk-d-menu-modal .d-select__strip-remove");

      await triggerKeyEvent(document.activeElement, "keydown", "Delete");

      assert.deepEqual(held.value, [], "the held item is removed");
      assert
        .dom(optionWithText(ITEMS[0].name))
        .isFocused("focus is on the item, not the modal around the list");
    });

    test("rows that mount later leave focus where it is in the modal", async function (assert) {
      const options = tracked(ITEMS);

      await render(
        <template>
          <DSelect @options={{options.value}} @variant="static" />
        </template>
      );
      await focus(".d-select__trigger");
      await triggerKeyEvent(".d-select__trigger", "keydown", "Enter");
      assert
        .dom(optionWithText("Apple"))
        .isFocused("opening focuses the first option");

      const body = find(".fk-d-menu-modal .d-modal__body");
      body.focus();
      options.value = [...ITEMS, { id: 4, name: "Date" }];
      await settled();

      assert.dom(optionWithText("Date")).exists("a new row mounts");
      assert
        .dom(body)
        .isFocused("the new row does not pull focus back into the list");
    });
  }
);
module(
  "Integration | ui-kit | select | DSelect | viewport change while open",
  function (hooks) {
    setupRenderingTest(hooks);

    test("an open single or multi select keeps one panel as the viewport crosses the breakpoint", async function (assert) {
      const narrow = tracked(false);
      sinon
        .stub(getOwner(this).lookup("service:site"), "mobileView")
        .get(() => narrow.value);

      for (const multiple of [false, true]) {
        const kind = multiple ? "multi-select" : "single select";
        narrow.value = false;

        await render(
          <template><DefaultHost @multiple={{multiple}} /></template>
        );
        await click(".d-select__trigger");
        assert
          .dom(".fk-d-menu")
          .exists({ count: 1 }, `${kind}: wide, the panel floats`);

        narrow.value = true;
        await settled();
        assert
          .dom(".fk-d-menu-modal")
          .exists({ count: 1 }, `${kind}: narrow, the panel is one modal`);
        assert
          .dom(".fk-d-menu")
          .doesNotExist(`${kind}: narrow, no floating panel is left`);

        narrow.value = false;
        await settled();
        assert
          .dom(".fk-d-menu")
          .exists(
            { count: 1 },
            `${kind}: wide again, the panel is one floating panel`
          );
        assert
          .dom(".fk-d-menu-modal")
          .doesNotExist(`${kind}: wide again, no modal is left`);
        assert
          .dom("[role='listbox']")
          .exists({ count: 1 }, `${kind}: wide again, there is one list`);
        await dSelect().close();
      }
    });

    test("an open select beside a tooltip keeps one panel as the viewport crosses the breakpoint", async function (assert) {
      const narrow = tracked(false);
      sinon
        .stub(getOwner(this).lookup("service:site"), "mobileView")
        .get(() => narrow.value);

      await render(
        <template>
          <DTooltip @content="Tip" @identifier="beside" @inline={{true}} />
          <DefaultHost @multiple={{true}} />
        </template>
      );
      await click(".d-select__trigger");

      narrow.value = true;
      await settled();
      assert
        .dom(".fk-d-menu")
        .doesNotExist("narrow, no floating panel is left");

      narrow.value = false;
      await settled();
      assert
        .dom(".fk-d-menu")
        .exists({ count: 1 }, "wide again, the panel is one floating panel");
      assert
        .dom(".fk-d-menu-modal")
        .doesNotExist("wide again, no modal is left");
    });
  }
);
module(
  "Integration | ui-kit | select | DSelect | overlay scroll",
  function (hooks) {
    setupRenderingTest(hooks);

    const MANY = Array.from({ length: 40 }, (_, i) => ({
      id: i + 1,
      name: `Item ${i + 1}`,
    }));

    test("auto-highlighting the first option on open does not call scrollIntoView", async function (assert) {
      // Options render before the portalled overlay is positioned, so `scrollIntoView` would
      // scroll the page to the portal root.
      const spy = sinon.spy(HTMLElement.prototype, "scrollIntoView");

      await render(
        <template>
          <DSelect @identifier="test-select" @options={{ITEMS}} />
        </template>
      );
      spy.resetHistory();

      await click("[role='combobox']");

      assert
        .dom("[role='option'].--active")
        .exists("the first option is auto-highlighted on open");
      assert.false(
        spy.called,
        "the highlight is scrolled within the listbox, not via scrollIntoView (which scrolls the portalled overlay's page position)"
      );
    });

    test("opening with a value activates the selected option and scrolls to it", async function (assert) {
      const spy = sinon.spy(HTMLElement.prototype, "scrollIntoView");

      await render(
        <template>
          <DSelect @identifier="test-select" @options={{MANY}} @value={{30}} />
        </template>
      );
      spy.resetHistory();

      await click("[role='combobox']");

      assert
        .dom("[role='option'].--active")
        .hasText(
          "Item 30",
          "the cursor is restored to the user's choice, not the first row"
        );
      assert.true(
        find(".d-virtual-list").scrollTop > 0,
        "and the list viewport is scrolled to it"
      );
      assert.false(
        spy.called,
        "scrolled within the list viewport, never via scrollIntoView"
      );
    });

    test("opening with a value while filtering activates the first match, not the selection", async function (assert) {
      await render(
        <template>
          <DSelect @identifier="test-select" @options={{MANY}} @value={{30}} />
        </template>
      );

      await click("[role='combobox']");
      await fillIn("[role='combobox']", "Item 1");

      assert
        .dom("[role='option'].--active")
        .hasText(
          "Item 1",
          "Enter should take the best match for what was typed"
        );
    });

    test("shortening the query re-seeds the cursor to the top of the widened list", async function (assert) {
      await render(
        <template>
          <DSelect @identifier="test-select" @options={{MANY}} />
        </template>
      );

      await click("[role='combobox']");
      await fillIn("[role='combobox']", "Item 12");
      assert.dom("[role='option'].--active").hasText("Item 12");

      // Widening keeps the active row in the set; following it would scroll the newly added
      // rows above it out of sight.
      await fillIn("[role='combobox']", "Item 1");

      assert
        .dom("[role='option'].--active")
        .hasText(
          "Item 1",
          "the cursor moves to the first row of the new result set"
        );
      assert.strictEqual(
        find(".d-virtual-list").scrollTop,
        0,
        "and the list is scrolled to the top so the newly-matching rows are visible"
      );
    });

    test("keyboard navigation scrolls an off-screen option into view within the listbox", async function (assert) {
      await render(
        <template>
          <DSelect @identifier="test-select" @options={{MANY}} />
        </template>
      );

      await click("[role='combobox']");
      const viewport = find(".d-virtual-list");
      assert.strictEqual(
        viewport.scrollTop,
        0,
        "the list starts at the top with the first option highlighted"
      );

      for (let i = 0; i < 20; i++) {
        await triggerKeyEvent("[role='combobox']", "keydown", "ArrowDown");
      }

      assert.true(
        viewport.scrollTop > 0,
        "arrowing down scrolls the active option into view inside the list viewport"
      );
    });
  }
);
/** A promise whose settlement the test controls. */
function deferredLoad() {
  let resolve;
  const promise = new Promise((done) => (resolve = done));
  return { promise, resolve };
}
