import { focus, render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import dRovingFocus from "discourse/ui-kit/modifiers/d-roving-focus";
import TypeAhead from "discourse/ui-kit/modifiers/d-roving-focus/type-ahead";

/**
 * The practice page specifies type-ahead as matching the item whose accessible NAME starts with
 * what was typed, which is why these fixtures deliberately disagree with their own text content.
 */

function pressKey(selector, key, modifiers = {}) {
  const element = document.querySelector(selector);
  const event = new KeyboardEvent("keydown", {
    key,
    bubbles: true,
    cancelable: true,
    ...modifiers,
  });
  element.dispatchEvent(event);
  return event;
}

module(
  "Integration | ui-kit | Modifier | dRovingFocus | type-ahead",
  function (hooks) {
    setupRenderingTest(hooks);

    test("moves the cursor to the next item whose accessible name matches", async function (assert) {
      await render(
        <template>
          <div
            role="listbox"
            {{dRovingFocus
              orientation="vertical"
              itemSelector=".item"
              typeAhead=true
            }}
          >
            <button aria-label="Apple" class="item a" role="option">1</button>
            <button aria-label="Banana" class="item b" role="option">2</button>
            <button aria-label="Cherry" class="item c" role="option">3</button>
          </div>
        </template>
      );

      await focus(".a");
      pressKey(".a", "b");
      await settled();

      assert
        .dom(document.activeElement)
        .hasClass(
          "b",
          "the name is what a reader hears, so it is what they type against"
        );
    });

    test("matching ignores case and diacritics", async function (assert) {
      await render(
        <template>
          <div
            role="listbox"
            {{dRovingFocus
              orientation="vertical"
              itemSelector=".item"
              typeAhead=true
            }}
          >
            <button aria-label="Apple" class="item a" role="option">1</button>
            <button aria-label="Éclair" class="item b" role="option">2</button>
          </div>
        </template>
      );

      await focus(".a");
      pressKey(".a", "e");
      await settled();

      assert
        .dom(document.activeElement)
        .hasClass(
          "b",
          "case folding alone would leave e and E-acute as different letters"
        );
    });

    test("accumulates characters, so a longer query narrows further", async function (assert) {
      await render(
        <template>
          <div
            role="listbox"
            {{dRovingFocus
              orientation="vertical"
              itemSelector=".item"
              typeAhead=true
            }}
          >
            <button aria-label="Bar" class="item a" role="option">1</button>
            <button aria-label="Baz" class="item b" role="option">2</button>
          </div>
        </template>
      );

      await focus(".a");
      pressKey(".a", "b");
      pressKey(".b", "a");
      pressKey(".b", "r");
      await settled();

      assert
        .dom(document.activeElement)
        .hasClass(
          "a",
          "the lone b walks off Bar onto Baz, so only an accumulated bar brings the cursor back"
        );
    });

    test("Shift produces a capital rather than being rejected as a chord", async function (assert) {
      await render(
        <template>
          <div
            role="listbox"
            {{dRovingFocus
              orientation="vertical"
              itemSelector=".item"
              typeAhead=true
            }}
          >
            <button aria-label="Apple" class="item a" role="option">1</button>
            <button aria-label="Banana" class="item b" role="option">2</button>
          </div>
        </template>
      );

      await focus(".a");
      pressKey(".a", "B", { shiftKey: true });
      await settled();

      assert
        .dom(document.activeElement)
        .hasClass(
          "b",
          "rejecting every shiftKey event makes capitals untypeable"
        );
    });

    test("a real shortcut is still left to whoever owns it", async function (assert) {
      await render(
        <template>
          <div
            role="listbox"
            {{dRovingFocus
              orientation="vertical"
              itemSelector=".item"
              typeAhead=true
            }}
          >
            <button aria-label="Apple" class="item a" role="option">1</button>
            <button aria-label="Banana" class="item b" role="option">2</button>
          </div>
        </template>
      );

      await focus(".a");
      const event = pressKey(".a", "b", { ctrlKey: true });
      await settled();

      assert
        .dom(document.activeElement)
        .hasClass("a", "Ctrl+B belongs to the page, not to the list");
      assert.false(event.defaultPrevented, "and it is not consumed");
    });

    test("an unmatched character leaves the cursor but is still consumed", async function (assert) {
      await render(
        <template>
          <div
            role="listbox"
            {{dRovingFocus
              orientation="vertical"
              itemSelector=".item"
              typeAhead=true
            }}
          >
            <button aria-label="Apple" class="item a" role="option">1</button>
            <button aria-label="Banana" class="item b" role="option">2</button>
          </div>
        </template>
      );

      await focus(".a");
      const event = pressKey(".a", "z");
      await settled();

      assert
        .dom(".a")
        .isFocused("a query with no match leaves the reader's cursor in place");
      assert.true(
        event.defaultPrevented,
        "a letter the list claimed must not also reach the page's keyboard shortcuts"
      );
    });

    test("AltGr still types, since it sets both ctrlKey and altKey", async function (assert) {
      await render(
        <template>
          <div
            role="listbox"
            {{dRovingFocus
              orientation="vertical"
              itemSelector=".item"
              typeAhead=true
            }}
          >
            <button aria-label="Apple" class="item a" role="option">1</button>
            <button aria-label="Łódź" class="item b" role="option">2</button>
          </div>
        </template>
      );

      await focus(".a");
      pressKey(".a", "ł", { ctrlKey: true, altKey: true });
      await settled();

      assert
        .dom(document.activeElement)
        .hasClass(
          "b",
          "an ISO layout produces this character with a modifier combination that is not a shortcut"
        );
    });

    test("Space activates on an empty query and extends a started one", async function (assert) {
      const activated = [];
      const visited = [];
      const onActivate = (item) => activated.push(item.className);
      const onActiveChange = (item) => visited.push(item.dataset.name);

      await render(
        <template>
          <div
            role="listbox"
            {{dRovingFocus
              orientation="vertical"
              itemSelector=".item"
              typeAhead=true
              onActivate=onActivate
              onActiveChange=onActiveChange
            }}
          >
            <button aria-label="Apple" class="item a" role="option">1</button>
            <button
              aria-label="Ap pie"
              class="item b"
              data-name="Ap pie"
              role="option"
            >
              2
            </button>
            <button
              aria-label="Pear"
              class="item pear"
              data-name="Pear"
              role="option"
            >3</button>
          </div>
        </template>
      );

      await focus(".a");
      pressKey(".a", " ");
      await settled();
      assert.deepEqual(
        activated,
        ["item a"],
        "with nothing typed, Space is activation"
      );

      pressKey(".a", "a");
      pressKey(".b", "p");
      pressKey(".b", " ");
      pressKey(".b", "p");
      await settled();

      assert
        .dom('[aria-label="Ap pie"]')
        .isFocused(
          "mid-query Space stays a character and keeps the full match"
        );
      assert.false(
        visited.includes("Pear"),
        "preserving the buffer keeps a fresh p query from wrapping onto Pear"
      );
      assert.deepEqual(
        activated,
        ["item a"],
        "and it did not also activate anything"
      );
    });

    test("characters typed into an embedded editable are left alone", async function (assert) {
      await render(
        <template>
          <div
            role="listbox"
            {{dRovingFocus
              orientation="vertical"
              itemSelector=".item"
              typeAhead=true
            }}
          >
            <button aria-label="Apple" class="item a" role="option">1</button>
            <div aria-label="Banana" class="item b" role="option">
              {{! eslint-disable-next-line ember/template-no-nested-interactive }}
              <input class="inner" type="text" />
            </div>
          </div>
        </template>
      );

      await focus(".inner");
      const event = pressKey(".inner", "b");
      await settled();

      assert.false(
        event.defaultPrevented,
        "the caret owns the character, and the listener element being non-editable is not the question"
      );
    });

    test("the query lapses, so a later character starts a new one", async function (assert) {
      await render(
        <template>
          <div
            role="listbox"
            {{dRovingFocus
              orientation="vertical"
              itemSelector=".item"
              typeAhead=true
            }}
          >
            <button aria-label="Apple" class="item a" role="option">1</button>
            <button aria-label="Banana" class="item b" role="option">2</button>
            <button aria-label="Ab" class="item c" role="option">3</button>
          </div>
        </template>
      );

      await focus(".a");

      // Timestamps rather than a timer, so the lapse is expressed by the events themselves.
      const first = new KeyboardEvent("keydown", {
        key: "b",
        bubbles: true,
        cancelable: true,
      });
      Object.defineProperty(first, "timeStamp", { value: 1000 });
      document.querySelector(".a").dispatchEvent(first);
      await settled();

      const later = new KeyboardEvent("keydown", {
        key: "b",
        bubbles: true,
        cancelable: true,
      });
      Object.defineProperty(later, "timeStamp", { value: 99000 });
      document.activeElement.dispatchEvent(later);
      await settled();

      assert
        .dom(document.activeElement)
        .hasClass(
          "b",
          "a fresh single-character query re-matches rather than searching for bb"
        );
    });

    test("repeating a character walks the items sharing that initial", async function (assert) {
      await render(
        <template>
          <div
            role="listbox"
            {{dRovingFocus
              orientation="vertical"
              itemSelector=".item"
              typeAhead=true
            }}
          >
            <button aria-label="Apple" class="item a" role="option">1</button>
            <button aria-label="Apricot" class="item b" role="option">2</button>
            <button aria-label="Banana" class="item c" role="option">3</button>
          </div>
        </template>
      );

      await focus(".a");
      pressKey(".a", "a");
      await settled();
      assert
        .dom(document.activeElement)
        .hasClass(
          "b",
          "the first press moves to the next item sharing the initial"
        );

      pressKey(".b", "a");
      await settled();
      assert
        .dom(document.activeElement)
        .hasClass(
          "a",
          "a repeated character cycles rather than searching for the literal run"
        );
    });

    test("still types when a logical count is set but nothing is off-window", async function (assert) {
      const warn = sinon.stub(console, "warn");

      await render(
        <template>
          <div
            role="listbox"
            {{dRovingFocus
              orientation="vertical"
              itemSelector=".item"
              typeAhead=true
              logicalCount=2
            }}
          >
            <button aria-label="Apple" class="item a" role="option">1</button>
            <button aria-label="Banana" class="item b" role="option">2</button>
          </div>
        </template>
      );

      await focus(".a");
      pressKey(".a", "b");
      await settled();

      assert
        .dom(document.activeElement)
        .hasClass(
          "b",
          "every row is mounted, so the search is complete and there is nothing to be wrong about"
        );
      assert.false(warn.calledWithMatch(/typeAhead/), "and no reason to warn");
    });

    test("declines to type-ahead over a windowed group", async function (assert) {
      const warn = sinon.stub(console, "warn");

      await render(
        <template>
          <div
            role="listbox"
            {{dRovingFocus
              orientation="vertical"
              itemSelector=".item"
              typeAhead=true
              logicalCount=500
            }}
          >
            <button aria-label="Apple" class="item a" role="option">1</button>
            <button aria-label="Banana" class="item b" role="option">2</button>
          </div>
        </template>
      );

      await focus(".a");
      pressKey(".a", "b");
      await settled();

      assert
        .dom(document.activeElement)
        .hasClass(
          "a",
          "searching only the mounted rows would answer with a nearer match while a truer one sits off-window"
        );
      assert.true(
        warn.calledWithMatch(/typeAhead/),
        "and says so rather than failing quietly"
      );
    });

    test("a fully mounted list keeps type-ahead when a row is disabled", async function (assert) {
      const warn = sinon.stub(console, "warn");

      await render(
        <template>
          <div
            role="listbox"
            {{dRovingFocus
              orientation="vertical"
              itemSelector=".item"
              typeAhead=true
              logicalCount=3
            }}
          >
            <button aria-label="Apple" class="item a" role="option">1</button>
            <button
              aria-disabled="true"
              aria-label="Banana"
              class="item b"
              role="option"
            >2</button>
            <button aria-label="Cherry" class="item c" role="option">3</button>
          </div>
        </template>
      );

      await focus(".a");
      pressKey(".a", "c");
      await settled();

      assert
        .dom(document.activeElement)
        .hasClass(
          "c",
          "a skipped row is not an off-window row, so the search still runs"
        );
      assert.false(
        warn.calledWithMatch(/typeAhead/),
        "and a complete window earns no windowed warning"
      );
    });

    test("with no cursor, a single character matches from the first item", async function (assert) {
      await render(
        <template>
          <div
            aria-controls="ta-lb"
            class="tri"
            role="combobox"
            tabindex="0"
          ></div>
          <div
            id="ta-lb"
            role="listbox"
            {{dRovingFocus
              focusStrategy="active-descendant"
              controllerElement=".tri"
              itemSelector=".item"
              activeClass="--active"
              entryFocus="none"
              typeAhead=true
            }}
          >
            <button aria-label="Apple" class="item a" role="option">1</button>
            <button aria-label="Apricot" class="item b" role="option">2</button>
            <button aria-label="Banana" class="item c" role="option">3</button>
          </div>
        </template>
      );

      pressKey(".tri", "a");
      await settled();

      assert
        .dom(".a")
        .hasClass(
          "--active",
          "an unseeded search begins at the top of the list"
        );

      pressKey(".tri", "a");
      await settled();

      assert
        .dom(".b")
        .hasClass(
          "--active",
          "repeating the character still cycles to the next match"
        );
    });

    test("an active-mode hit on the current row is reannounced", async function (assert) {
      await render(
        <template>
          <div
            aria-controls="ta-lb"
            class="controller"
            role="combobox"
            tabindex="0"
          ></div>
          <div
            id="ta-lb"
            role="listbox"
            {{dRovingFocus
              focusStrategy="active-descendant"
              controllerElement=".controller"
              itemSelector=".item"
              activeClass="--active"
              entryFocus="first"
              typeAhead=true
            }}
          >
            <button aria-label="Apple" class="item a" role="option">1</button>
            <button aria-label="Banana" class="item b" role="option">2</button>
          </div>
        </template>
      );

      const activeId = document.querySelector(".a").id;
      pressKey(".controller", "a");

      assert
        .dom(".controller")
        .doesNotHaveAttribute(
          "aria-activedescendant",
          "matching the current row briefly drops the cursor so it can be announced again"
        );

      await settled();

      assert
        .dom(".a")
        .hasClass("--active", "reannouncing does not move the highlight");
      assert
        .dom(".controller")
        .hasAttribute(
          "aria-activedescendant",
          activeId,
          "the runloop restores the cursor to the same matching row"
        );
    });

    test("an editable active-mode controller keeps printable characters", async function (assert) {
      await render(
        <template>
          <input aria-controls="ta-lb" class="controller" role="combobox" />
          <div
            id="ta-lb"
            role="listbox"
            {{dRovingFocus
              focusStrategy="active-descendant"
              controllerElement=".controller"
              itemSelector=".item"
              activeClass="--active"
              entryFocus="first"
              typeAhead=true
            }}
          >
            <button aria-label="Apple" class="item a" role="option">1</button>
            <button aria-label="Banana" class="item b" role="option">2</button>
          </div>
        </template>
      );

      await focus(".controller");
      const event = pressKey(".controller", "b");
      await settled();

      assert
        .dom(".a")
        .hasClass(
          "--active",
          "the input's character does not move the listbox highlight"
        );
      assert
        .dom(".b")
        .doesNotHaveClass(
          "--active",
          "a matching row cannot claim text meant for the input"
        );
      assert.false(
        event.defaultPrevented,
        "the printable character remains available to the editable controller"
      );
    });

    test("a failed accessible-name load is retried by a later configure", async function (assert) {
      const loads = [];
      let outcome = "reject";
      const namer = (element) => element.dataset.name ?? "";
      const loader = () => {
        const promise =
          outcome === "reject"
            ? Promise.reject(new Error("simulated chunk failure"))
            : Promise.resolve(namer);
        loads.push(promise);
        return promise;
      };
      const typeAhead = new TypeAhead(loader);

      typeAhead.configure(true);
      assert.strictEqual(
        loads.length,
        1,
        "the first configure starts one load"
      );
      await settled();

      outcome = "resolve";
      typeAhead.configure(true);
      assert.strictEqual(
        loads.length,
        2,
        "a failed load leaves the next configure free to retry"
      );
      await settled();

      const apple = document.createElement("button");
      apple.dataset.name = "Apple";
      const banana = document.createElement("button");
      banana.dataset.name = "Banana";
      const activated = [];
      typeAhead.handle(
        new KeyboardEvent("keydown", { key: "b", cancelable: true }),
        {
          editableController: false,
          logicalCount: undefined,
          mountedCount: () => 2,
          items: () => [apple, banana],
          currentIndex: () => -1,
          activate: (item) => activated.push(item),
          reannounce: () => {},
          warnWindowed: () => {},
        }
      );
      assert.deepEqual(
        activated,
        [banana],
        "the retried namer serves the search"
      );
    });

    test("typing itself retries a failed name load, and is matched once it loads", async function (assert) {
      const loads = [];
      let outcome = "reject";
      const namer = (element) => element.dataset.name ?? "";
      const loader = () => {
        const promise =
          outcome === "reject"
            ? Promise.reject(new Error("simulated chunk failure"))
            : Promise.resolve(namer);
        loads.push(promise);
        return promise;
      };
      const typeAhead = new TypeAhead(loader);

      typeAhead.configure(true);
      await settled();
      assert.strictEqual(loads.length, 1, "the configure-time load failed");

      const apple = document.createElement("button");
      apple.dataset.name = "Apple";
      const banana = document.createElement("button");
      banana.dataset.name = "Banana";
      const activated = [];
      const context = {
        editableController: false,
        logicalCount: undefined,
        mountedCount: () => 2,
        items: () => [apple, banana],
        currentIndex: () => -1,
        activate: (item) => activated.push(item),
        reannounce: () => {},
        warnWindowed: () => {},
      };

      outcome = "resolve";
      const event = new KeyboardEvent("keydown", {
        key: "b",
        cancelable: true,
      });
      typeAhead.handle(event, context);
      assert.true(
        event.defaultPrevented,
        "a letter typed before the names load is consumed too"
      );
      assert.strictEqual(
        loads.length,
        2,
        "a group that never reconfigures still recovers, because typing is the retry"
      );
      await settled();

      assert.deepEqual(
        activated,
        [banana],
        "the keystroke that retried the load is matched once the names arrive"
      );
    });
  }
);
