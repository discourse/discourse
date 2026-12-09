import { tracked } from "@glimmer/tracking";
import { click, render, rerender, triggerEvent } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import DButton from "discourse/ui-kit/d-button";
import DComboButton from "discourse/ui-kit/d-combo-button";

module("Integration | ui-kit | DComboButton", function (hooks) {
  setupRenderingTest(hooks);

  async function open() {
    await triggerEvent(".fk-d-menu__trigger", "click");
  }

  test("the menu aligns with the trailing edge of its trigger by default", async function (assert) {
    await render(
      <template>
        <DComboButton @hasMenu={{true}} as |combo|>
          <combo.Button @translatedLabel="Action" />
          <combo.Menu @inline={{true}} @visibilityOptimizer="none">
            content
          </combo.Menu>
        </DComboButton>
      </template>
    );
    await open();

    assert.dom(".fk-d-menu").hasAttribute("data-placement", "bottom-end");
  });

  test("@placement overrides the default alignment", async function (assert) {
    await render(
      <template>
        <DComboButton @hasMenu={{true}} as |combo|>
          <combo.Button @translatedLabel="Action" />
          <combo.Menu
            @inline={{true}}
            @placement="bottom-start"
            @visibilityOptimizer="none"
          >
            content
          </combo.Menu>
        </DComboButton>
      </template>
    );
    await open();

    assert.dom(".fk-d-menu").hasAttribute("data-placement", "bottom-start");
  });

  test("the menu trigger uses a chevron icon by default", async function (assert) {
    await render(
      <template>
        <DComboButton @hasMenu={{true}} as |combo|>
          <combo.Button @translatedLabel="Action" />
          <combo.Menu @inline={{true}}>content</combo.Menu>
        </DComboButton>
      </template>
    );

    assert.dom(".fk-d-menu__trigger .d-icon-chevron-down").exists();
  });

  test("@icon overrides the default trigger icon", async function (assert) {
    await render(
      <template>
        <DComboButton @hasMenu={{true}} as |combo|>
          <combo.Button @translatedLabel="Action" />
          <combo.Menu @icon="gear" @inline={{true}}>content</combo.Menu>
        </DComboButton>
      </template>
    );

    assert.dom(".fk-d-menu__trigger .d-icon-gear").exists();
    assert.dom(".fk-d-menu__trigger .d-icon-chevron-down").doesNotExist();
  });

  test("@hasMenu publishes --has-menu and renders the menu", async function (assert) {
    await render(
      <template>
        <DComboButton @hasMenu={{true}} as |combo|>
          <combo.Button @translatedLabel="Action" />
          <combo.Menu @inline={{true}}>content</combo.Menu>
        </DComboButton>
      </template>
    );

    assert.dom(".d-combo-button").hasClass("--has-menu");
    assert.dom(".d-combo-button-menu").exists();
  });

  test("without @hasMenu neither the class nor the menu is rendered", async function (assert) {
    await render(
      <template>
        <DComboButton as |combo|>
          <combo.Button @translatedLabel="Action" />
          <combo.Menu @inline={{true}}>content</combo.Menu>
        </DComboButton>
      </template>
    );

    assert.dom(".d-combo-button").doesNotHaveClass("--has-menu");
    assert.dom(".d-combo-button-menu").doesNotExist();
    assert
      .dom(".d-combo-button-button")
      .exists("the button half still renders");
  });

  test("toggling @hasMenu moves the class and the menu together", async function (assert) {
    const hasMenu = tracked(false);

    await render(
      <template>
        <DComboButton @hasMenu={{hasMenu.value}} as |combo|>
          <combo.Button @translatedLabel="Action" />
          <combo.Menu @inline={{true}}>content</combo.Menu>
        </DComboButton>
      </template>
    );

    assert.dom(".d-combo-button").doesNotHaveClass("--has-menu");
    assert.dom(".d-combo-button-menu").doesNotExist();

    hasMenu.value = true;
    await rerender();

    assert.dom(".d-combo-button").hasClass("--has-menu");
    assert.dom(".d-combo-button-menu").exists();

    hasMenu.value = false;
    await rerender();

    assert.dom(".d-combo-button").doesNotHaveClass("--has-menu");
    assert.dom(".d-combo-button-menu").doesNotExist();
  });

  test("@btnTypeClass reaches both halves", async function (assert) {
    await render(
      <template>
        <DComboButton @btnTypeClass="btn-default" @hasMenu={{true}} as |combo|>
          <combo.Button @translatedLabel="Action" />
          <combo.Menu @inline={{true}}>content</combo.Menu>
        </DComboButton>
      </template>
    );

    assert.dom(".d-combo-button-button").hasClass("btn-default");
    assert.dom(".d-combo-button-menu").hasClass("btn-default");
  });

  test("a per-half class is kept alongside @btnTypeClass", async function (assert) {
    await render(
      <template>
        <DComboButton @btnTypeClass="btn-default" @hasMenu={{true}} as |combo|>
          <combo.Button class="dismiss-read" @translatedLabel="Action" />
          <combo.Menu class="dismiss-menu" @inline={{true}}>content</combo.Menu>
        </DComboButton>
      </template>
    );

    assert.dom(".d-combo-button-button").hasClass("btn-default");
    assert.dom(".d-combo-button-button").hasClass("dismiss-read");
    assert.dom(".d-combo-button-menu").hasClass("btn-default");
    assert.dom(".d-combo-button-menu").hasClass("dismiss-menu");
  });

  test("--has-menu survives a consumer's dynamic class changing", async function (assert) {
    const extra = tracked("first");

    await render(
      <template>
        <DComboButton class={{extra.value}} @hasMenu={{true}} as |combo|>
          <combo.Button @translatedLabel="Action" />
          <combo.Menu @inline={{true}}>content</combo.Menu>
        </DComboButton>
      </template>
    );

    assert.dom(".d-combo-button").hasClass("--has-menu");
    assert.dom(".d-combo-button").hasClass("first");

    extra.value = "second";
    await rerender();

    assert
      .dom(".d-combo-button")
      .hasClass("--has-menu", "the group's own token is not dropped");
    assert.dom(".d-combo-button").hasClass("second");
    assert.dom(".d-combo-button").doesNotHaveClass("first");
  });

  test("changing an argument updates both halves in place and keeps the menu open", async function (assert) {
    const btnTypeClass = tracked("btn-default");
    const icon = tracked("plus");

    await render(
      <template>
        <DComboButton
          @btnTypeClass={{btnTypeClass.value}}
          @hasMenu={{true}}
          as |combo|
        >
          <combo.Button @icon={{icon.value}} @translatedLabel="Action" />
          <combo.Menu @inline={{true}} @visibilityOptimizer="none">
            content
          </combo.Menu>
        </DComboButton>
      </template>
    );
    await open();

    const button = document.querySelector(".d-combo-button-button");
    const trigger = document.querySelector(".fk-d-menu__trigger");

    btnTypeClass.value = "btn-success";
    icon.value = "check";
    await rerender();

    assert.dom(".fk-d-menu").exists("the open menu stays open");
    assert.dom(".d-combo-button-button").hasClass("btn-success");
    assert.dom(".d-combo-button-button .d-icon-check").exists();
    assert.dom(".fk-d-menu__trigger").hasClass("btn-success");
    assert.strictEqual(
      document.querySelector(".d-combo-button-button"),
      button,
      "the button element is kept"
    );
    assert.strictEqual(
      document.querySelector(".fk-d-menu__trigger"),
      trigger,
      "the trigger element is kept"
    );
  });

  test("combo.Menu yields the menu API so its content can close it", async function (assert) {
    await render(
      <template>
        <DComboButton @hasMenu={{true}} as |combo|>
          <combo.Button @translatedLabel="Action" />
          <combo.Menu @inline={{true}} @visibilityOptimizer="none" as |menu|>
            <DButton class="inert" @translatedLabel="Inert" />
            <DButton
              class="close-from-content"
              @action={{menu.close}}
              @translatedLabel="Close"
            />
          </combo.Menu>
        </DComboButton>
      </template>
    );
    await open();

    assert.dom(".close-from-content").exists("the content block rendered");

    await click(".inert");

    assert
      .dom(".fk-d-menu")
      .exists("a click inside the content alone does not close it");

    await click(".close-from-content");

    assert
      .dom(".fk-d-menu")
      .doesNotExist("the yielded close() shut the menu it belongs to");
  });
});
