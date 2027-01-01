import { tracked } from "@glimmer/tracking";
import {
  click,
  find,
  focus,
  render,
  rerender,
  settled,
  triggerEvent,
  triggerKeyEvent,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import DMenu from "discourse/float-kit/components/d-menu";
import { forceMobile } from "discourse/lib/mobile";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import DFloatingSidePanel from "discourse/ui-kit/d-floating-side-panel";
import dAutoFocus from "discourse/ui-kit/modifiers/d-auto-focus";

const PANEL = ".d-floating-side-panel";
const noop = () => {};

module("Integration | ui-kit | DFloatingSidePanel", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.closeCount = 0;
    this.onClose = () => this.closeCount++;
  });

  test("renders its text and blocks, and is named by its title", async function (assert) {
    await render(
      <template>
        <DFloatingSidePanel
          @byline="Updated today"
          @onClose={{noop}}
          @title="Details"
          as |panel|
        >
          <panel.Body>Body content</panel.Body>
          <panel.Footer>Footer content</panel.Footer>
        </DFloatingSidePanel>
      </template>
    );

    assert.dom(`${PANEL}__title`).hasText("Details");
    assert.dom(`${PANEL}__byline`).hasText("Updated today");
    assert.dom(`${PANEL}__body`).hasText("Body content");
    assert.dom(`${PANEL}__footer`).hasText("Footer content");
    assert.dom(PANEL).hasAttribute("role", "dialog");
    assert
      .dom(PANEL)
      .hasAttribute("aria-labelledby", find(`${PANEL}__title`).id);
  });

  test("renders no byline or footer when neither is given", async function (assert) {
    await render(
      <template>
        <DFloatingSidePanel @onClose={{noop}} @title="Details" as |panel|>
          <panel.Body>Body content</panel.Body>
        </DFloatingSidePanel>
      </template>
    );

    assert.dom(`${PANEL}__byline`).doesNotExist();
    assert.dom(`${PANEL}__footer`).doesNotExist();
  });

  test("renders the footer only while the consumer does", async function (assert) {
    const hasFooter = tracked(false);

    await render(
      <template>
        <DFloatingSidePanel @onClose={{noop}} @title="Details" as |panel|>
          {{#if hasFooter.value}}
            <panel.Footer>Footer content</panel.Footer>
          {{/if}}
        </DFloatingSidePanel>
      </template>
    );

    assert.dom(`${PANEL}__footer`).doesNotExist();

    hasFooter.value = true;
    await rerender();

    assert.dom(`${PANEL}__footer`).exists();
  });

  test("@fullHeight replaces the default card", async function (assert) {
    const fullHeight = tracked(false);

    await render(
      <template>
        <DFloatingSidePanel
          @fullHeight={{fullHeight.value}}
          @onClose={{noop}}
          @title="Details"
        />
      </template>
    );

    assert.dom(PANEL).doesNotHaveClass("--full-height");

    fullHeight.value = true;
    await rerender();

    assert.dom(PANEL).hasClass("--full-height");
  });

  test("forwards attributes to the panel", async function (assert) {
    await render(
      <template>
        <DFloatingSidePanel
          class="custom-panel"
          data-test="panel"
          @onClose={{noop}}
          @title="Details"
        />
      </template>
    );

    assert.dom(PANEL).hasClass("custom-panel");
    assert.dom(PANEL).hasAttribute("data-test", "panel");
  });

  test("the close button closes it", async function (assert) {
    await render(
      <template>
        <DFloatingSidePanel @onClose={{this.onClose}} @title="Details" />
      </template>
    );

    await click(`${PANEL}__close`);

    assert.strictEqual(this.closeCount, 1);
    assert.dom(PANEL).exists("the consumer decides when to remove it");
  });

  test("Escape closes it while focus is inside", async function (assert) {
    await render(
      <template>
        <DFloatingSidePanel
          @onClose={{this.onClose}}
          @title="Details"
          as |panel|
        >
          <panel.Body><input class="inside" /></panel.Body>
        </DFloatingSidePanel>
      </template>
    );

    await focus(".inside");
    await triggerKeyEvent(".inside", "keydown", "Escape");

    assert.strictEqual(this.closeCount, 1);
  });

  test("Escape still closes it when the focused control is removed", async function (assert) {
    const showControl = tracked(true);

    await render(
      <template>
        <DFloatingSidePanel
          @onClose={{this.onClose}}
          @title="Details"
          as |panel|
        >
          <panel.Body>
            {{#if showControl.value}}
              <button class="inside" type="button">Retry</button>
            {{/if}}
          </panel.Body>
        </DFloatingSidePanel>
      </template>
    );

    await focus(".inside");
    showControl.value = false;
    await rerender();
    await triggerKeyEvent(document.body, "keydown", "Escape");

    assert.strictEqual(this.closeCount, 1);
  });

  test("Escape does nothing while focus is on the page", async function (assert) {
    await render(
      <template>
        <input class="outside" />
        <DFloatingSidePanel @onClose={{this.onClose}} @title="Details" />
      </template>
    );

    await focus(".outside");
    await triggerKeyEvent(".outside", "keydown", "Escape");

    assert.strictEqual(this.closeCount, 0);
  });

  test("Escape does nothing when the content handled it", async function (assert) {
    const handleKey = (event) => event.preventDefault();

    await render(
      <template>
        <DFloatingSidePanel
          @onClose={{this.onClose}}
          @title="Details"
          as |panel|
        >
          <panel.Body><input
              class="inside"
              {{on "keydown" handleKey}}
            /></panel.Body>
        </DFloatingSidePanel>
      </template>
    );

    await focus(".inside");
    await triggerKeyEvent(".inside", "keydown", "Escape");

    assert.strictEqual(this.closeCount, 0);
  });

  test("Escape does nothing while composing text", async function (assert) {
    await render(
      <template>
        <DFloatingSidePanel
          @onClose={{this.onClose}}
          @title="Details"
          as |panel|
        >
          <panel.Body><input class="inside" /></panel.Body>
        </DFloatingSidePanel>
      </template>
    );

    await focus(".inside");
    await triggerEvent(".inside", "keydown", {
      key: "Escape",
      isComposing: true,
    });

    assert.strictEqual(this.closeCount, 0);
  });

  test("Escape closes a menu opened from the panel first", async function (assert) {
    await render(
      <template>
        <DFloatingSidePanel
          @onClose={{this.onClose}}
          @title="Details"
          as |panel|
        >
          <panel.Body>
            <DMenu @inline={{true}} @label="Options">Menu content</DMenu>
          </panel.Body>
        </DFloatingSidePanel>
      </template>
    );

    await click(".fk-d-menu__trigger");
    assert.dom(".fk-d-menu").exists("the menu is open");

    await triggerKeyEvent(document.activeElement, "keydown", "Escape");
    assert.dom(".fk-d-menu").doesNotExist("the menu closed");
    assert.strictEqual(this.closeCount, 0, "the panel stayed open");

    await triggerKeyEvent(document.activeElement, "keydown", "Escape");
    assert.strictEqual(this.closeCount, 1, "the panel closes next");
  });

  test("a click outside does nothing by default", async function (assert) {
    await render(
      <template>
        <button class="outside" type="button">Page</button>
        <DFloatingSidePanel @onClose={{this.onClose}} @title="Details" />
      </template>
    );

    await click(".outside");

    assert.strictEqual(this.closeCount, 0);
  });

  test("@closeOnClickOutside closes it on a completed click, which still reaches the page", async function (assert) {
    let pageClicks = 0;
    const clickPage = () => pageClicks++;

    await render(
      <template>
        <button class="outside" type="button" {{on "click" clickPage}}>
          Page
        </button>
        <DFloatingSidePanel
          @closeOnClickOutside={{true}}
          @onClose={{this.onClose}}
          @title="Details"
          as |panel|
        >
          <panel.Body><button
              class="inside"
              type="button"
            >Inside</button></panel.Body>
        </DFloatingSidePanel>
      </template>
    );

    await click(".inside");
    assert.strictEqual(this.closeCount, 0, "a click inside keeps it open");

    await triggerEvent(".outside", "pointerdown");
    assert.strictEqual(this.closeCount, 0, "a press alone keeps it open");

    await click(".outside");
    assert.strictEqual(this.closeCount, 1, "a click closes it");
    assert.strictEqual(pageClicks, 1, "the page received the click");
  });

  test("@closeOnClickOutside ignores clicks in overlays", async function (assert) {
    await render(
      <template>
        <div class="modal-container"><span class="in-modal"></span></div>
        <div id="dialog-holder"><span class="in-dialog"></span></div>
        <div class="fk-d-menu"><span class="in-menu"></span></div>
        <div class="fk-d-menu-modal"><span class="in-menu-modal"></span></div>
        <div class="fk-d-tooltip__content"><span
            class="in-tooltip"
          ></span></div>
        <DFloatingSidePanel
          @closeOnClickOutside={{true}}
          @onClose={{this.onClose}}
          @title="Details"
        />
      </template>
    );

    for (const target of [
      ".in-modal",
      ".in-dialog",
      ".in-menu",
      ".in-menu-modal",
      ".in-tooltip",
    ]) {
      await click(target);
      assert.strictEqual(this.closeCount, 0, `${target} keeps it open`);
    }
  });

  test("opening a panel closes the one that is already open", async function (assert) {
    const first = tracked(true);
    const second = tracked(false);
    const closeFirst = () => (first.value = false);
    const closeSecond = () => (second.value = false);

    await render(
      <template>
        {{#if first.value}}
          <DFloatingSidePanel @onClose={{closeFirst}} @title="First" />
        {{/if}}
        {{#if second.value}}
          <DFloatingSidePanel @onClose={{closeSecond}} @title="Second" />
        {{/if}}
      </template>
    );

    second.value = true;
    await settled();

    assert.dom(PANEL).exists({ count: 1 });
    assert.dom(`${PANEL}__title`).hasText("Second");
    assert.dom(PANEL).isFocused();

    first.value = true;
    await settled();

    assert.dom(PANEL).exists({ count: 1 });
    assert.dom(`${PANEL}__title`).hasText("First", "it works both ways");
  });

  test("stays open when the consumer replaces its content", async function (assert) {
    const title = tracked("First");
    const close = () => (title.value = null);

    await render(
      <template>
        {{#each (array title.value) key="@identity" as |text|}}
          {{#if text}}
            <DFloatingSidePanel @onClose={{close}} @title={{text}} />
          {{/if}}
        {{/each}}
      </template>
    );

    title.value = "Second";
    await settled();

    assert.dom(PANEL).exists({ count: 1 });
    assert.dom(`${PANEL}__title`).hasText("Second");
  });

  test("takes focus when rendered and gives it back when removed", async function (assert) {
    const isOpen = tracked(false);

    await render(
      <template>
        <button class="trigger" type="button">Open</button>
        {{#if isOpen.value}}
          <DFloatingSidePanel @onClose={{noop}} @title="Details" />
        {{/if}}
      </template>
    );

    await focus(".trigger");
    isOpen.value = true;
    await rerender();
    assert.dom(PANEL).isFocused();

    isOpen.value = false;
    await rerender();
    assert.dom(".trigger").isFocused();
  });

  test("leaves focus alone when it moved to the page", async function (assert) {
    const isOpen = tracked(false);

    await render(
      <template>
        <button class="trigger" type="button">Open</button>
        <input class="outside" />
        {{#if isOpen.value}}
          <DFloatingSidePanel @onClose={{noop}} @title="Details" />
        {{/if}}
      </template>
    );

    await focus(".trigger");
    isOpen.value = true;
    await rerender();
    await focus(".outside");

    isOpen.value = false;
    await rerender();
    assert.dom(".outside").isFocused();
  });

  test("leaves focus on content that takes it, and still gives it back", async function (assert) {
    const isOpen = tracked(false);

    await render(
      <template>
        <button class="opener" type="button"></button>
        {{#if isOpen.value}}
          <DFloatingSidePanel @onClose={{noop}} @title="Details" as |panel|>
            <panel.Body><input class="search" {{dAutoFocus}} /></panel.Body>
          </DFloatingSidePanel>
        {{/if}}
      </template>
    );
    await focus(".opener");

    isOpen.value = true;
    await settled();
    assert.dom(".search").isFocused();

    isOpen.value = false;
    await settled();
    assert.dom(".opener").isFocused();
  });

  test("is a modal sheet on mobile", async function (assert) {
    forceMobile();

    await render(
      <template>
        <DFloatingSidePanel
          class="custom-panel"
          @byline="Updated today"
          @onClose={{this.onClose}}
          @title="Details"
          as |panel|
        >
          <panel.Body>Body content</panel.Body>
          <panel.Footer>Footer content</panel.Footer>
        </DFloatingSidePanel>
      </template>
    );

    assert.dom(PANEL).doesNotExist();
    assert.dom(".d-modal.custom-panel").hasAttribute("aria-modal", "true");
    assert.dom(".d-modal__title-text").hasText("Details");
    assert.dom(".d-modal__subtitle-text").hasText("Updated today");
    assert.dom(`.d-modal ${PANEL}__body`).hasText("Body content");
    assert.dom(`.d-modal ${PANEL}__footer`).hasText("Footer content");

    await click(".modal-close");
    assert.strictEqual(this.closeCount, 1);
  });

  test("Escape closes the mobile sheet once", async function (assert) {
    forceMobile();

    await render(
      <template>
        <DFloatingSidePanel @onClose={{this.onClose}} @title="Details" />
      </template>
    );
    await triggerKeyEvent(document.activeElement, "keydown", "Escape");

    assert.strictEqual(this.closeCount, 1);
  });
});
