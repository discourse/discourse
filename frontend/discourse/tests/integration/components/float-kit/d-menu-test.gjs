import { tracked } from "@glimmer/tracking";
import { getOwner } from "@ember/owner";
import didInsert from "@ember/render-modifiers/modifiers/did-insert";
import willDestroy from "@ember/render-modifiers/modifiers/will-destroy";
import { schedule } from "@ember/runloop";
import {
  click,
  find,
  focus,
  render,
  rerender,
  settled,
  triggerEvent,
  triggerKeyEvent,
  waitUntil,
} from "@ember/test-helpers";
import { computePosition, size } from "@floating-ui/dom";
import { modifier } from "ember-modifier";
import { module, test } from "qunit";
import sinon from "sinon";
import ModalContainer from "discourse/components/modal-container";
import DDefaultToast from "discourse/float-kit/components/d-default-toast";
import DMenu from "discourse/float-kit/components/d-menu";
import DMenus from "discourse/float-kit/components/d-menus";
import DTooltips from "discourse/float-kit/components/d-tooltips";
import DMenuInstance from "discourse/float-kit/lib/d-menu-instance";
import { updatePosition } from "discourse/float-kit/lib/update-position";
import { getLockState } from "discourse/lib/body-scroll-lock";
import { forceMobile } from "discourse/lib/mobile";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import DButton from "discourse/ui-kit/d-button";
import DModal from "discourse/ui-kit/d-modal";
import dElement from "discourse/ui-kit/helpers/d-element";

const ModalWithMenu = <template>
  <DModal @closeModal={{@closeModal}} @inline={{true}}>
    <span class="outer-modal-content">Outer modal</span>
    <DMenu @inline={{true}} @label="Permission" @modalForMobile={{true}}>
      <:content as |menu|>
        <DButton class="close-menu" @action={{menu.close}}>Viewer</DButton>
      </:content>
    </DMenu>
  </DModal>
</template>;

const CloseMenuWithData = <template>
  <DButton
    class="close-with-data"
    @action={{fn @close (hash data=(hash saved=true))}}
  />
</template>;

module("Integration | Component | FloatKit | DMenu", function (hooks) {
  setupRenderingTest(hooks);

  async function open() {
    await triggerEvent(".fk-d-menu__trigger", "click");
  }

  async function close() {
    await triggerEvent(".fk-d-menu__trigger.-expanded", "click");
  }

  async function swipeDown(selector) {
    await triggerEvent(selector, "touchstart", {
      touches: [{ clientX: 0, clientY: 0 }],
      changedTouches: [{ clientX: 0, clientY: 0 }],
    });
    await triggerEvent(selector, "touchmove", {
      touches: [{ clientX: 0, clientY: 200 }],
      changedTouches: [{ clientX: 0, clientY: 200 }],
    });
    await triggerEvent(selector, "touchend", {
      touches: [],
      changedTouches: [{ clientX: 0, clientY: 200 }],
    });
  }

  test("@label", async function (assert) {
    await render(
      <template><DMenu @inline={{true}} @label="label" /></template>
    );

    assert.dom(".fk-d-menu__trigger .d-button-label").hasText(/^label$/);
  });

  test("@icon", async function (assert) {
    await render(<template><DMenu @icon="check" @inline={{true}} /></template>);

    assert.dom(".fk-d-menu__trigger .d-icon-check").exists();
  });

  test("@content", async function (assert) {
    await render(
      <template>
        <DMenu @content="content" @inline={{true}} @label="label" />
      </template>
    );
    await open();

    assert.dom(".fk-d-menu").hasText("content");
  });

  test("@modalForMobile", async function (assert) {
    forceMobile();

    await render(
      <template>
        <DMenu
          @content="content"
          @identifier="foo"
          @inline={{true}}
          @modalForMobile={{true}}
        />
      </template>
    );
    await open();

    assert.dom(".fk-d-menu-modal[data-identifier='foo']").hasText("content");
  });

  for (const mobile of [false, true]) {
    const where = mobile ? "its mobile modal" : "its content";

    test(`@ariaLabelledBy names ${where} by a caption on the page`, async function (assert) {
      if (mobile) {
        forceMobile();
      }

      await render(
        <template>
          <span id="menu-caption">Watched</span>
          <DMenu
            @ariaLabel="Options"
            @ariaLabelledBy="menu-caption"
            @content="content"
            @identifier="foo"
            @inline={{true}}
            @modalForMobile={{true}}
          />
        </template>
      );
      await open();

      const content = mobile ? ".fk-d-menu-modal" : ".fk-d-menu";
      assert
        .dom(`${content}[data-identifier='foo']`)
        .hasAttribute("aria-labelledby", "menu-caption")
        .doesNotHaveAttribute("aria-label");
    });

    test(`the ariaLabelledBy option names ${where} for a menu opened through the service`, async function (assert) {
      if (mobile) {
        forceMobile();
      }

      await render(
        <template>
          <span id="menu-caption">Watched</span>
          <button class="service-trigger" type="button">Open</button>
          <DMenus />
          <ModalContainer />
        </template>
      );
      await getOwner(this)
        .lookup("service:menu")
        .show(find(".service-trigger"), {
          ariaLabel: "Options",
          ariaLabelledBy: "menu-caption",
          content: "content",
          identifier: "foo",
          modalForMobile: true,
        });
      await settled();

      const content = mobile ? ".fk-d-menu-modal" : ".fk-d-menu";
      assert
        .dom(`${content}[data-identifier='foo']`)
        .hasAttribute("aria-labelledby", "menu-caption")
        .doesNotHaveAttribute("aria-label");
    });
  }

  test("closing a standalone mobile menu cleans up its modal", async function (assert) {
    forceMobile();

    const initialLockCount = getLockState().lockedNum;

    await render(
      <template>
        <DMenu @inline={{true}} @label="Permission" @modalForMobile={{true}}>
          <:content as |menu|>
            <DButton class="close-menu" @action={{menu.close}}>Viewer</DButton>
          </:content>
        </DMenu>
      </template>
    );

    await open();

    assert.strictEqual(
      getLockState().lockedNum,
      initialLockCount + 1,
      "opening the menu locks body scrolling"
    );

    await click(".close-menu");

    assert.dom(".fk-d-menu-modal").doesNotExist("the menu modal closes");
    assert.strictEqual(
      getLockState().lockedNum,
      initialLockCount,
      "closing the menu releases its body scroll lock"
    );
  });

  test("closing a mobile menu preserves its containing modal", async function (assert) {
    forceMobile();

    await render(<template><ModalContainer /></template>);

    const modal = getOwner(this).lookup("service:modal");
    modal.show(ModalWithMenu);
    await settled();

    await open();
    await click(".close-menu");

    assert
      .dom(".outer-modal-content")
      .exists("the containing modal remains open");
    assert.dom(".fk-d-menu-modal").doesNotExist("the menu modal closes");
  });

  test("DMenu uses a modal while DTooltip stays inline on mobile", async function (assert) {
    forceMobile();

    await render(
      <template>
        <div class="menu-trigger"></div>
        <div class="tooltip-trigger"></div>
        <DMenus />
        <DTooltips />
        <ModalContainer />
      </template>
    );

    const menu = await getOwner(this)
      .lookup("service:menu")
      .show(find(".menu-trigger"), {
        content: "menu content",
        identifier: "mobile-menu",
        modalForMobile: true,
      });
    const tooltip = await getOwner(this)
      .lookup("service:tooltip")
      .show(find(".tooltip-trigger"), {
        content: "tooltip content",
        identifier: "mobile-tooltip",
      });
    await settled();

    assert.true(menu.renderInModal, "the menu instance selects the modal path");
    assert.false(
      tooltip.renderInModal,
      "the tooltip instance keeps the default inline path"
    );
    assert
      .dom(".fk-d-menu-modal")
      .hasText("menu content", "the menu renders in a modal");
    assert
      .dom(".fk-d-menu-modal .fk-d-menu-modal__grip")
      .exists("the modal has a grip");
    assert
      .dom(".fk-d-tooltip__content[data-identifier='mobile-tooltip']")
      .hasText("tooltip content", "the tooltip renders as an inline float");
  });

  test("menu.shouldRenderInModal decides without an instance", async function (assert) {
    forceMobile();

    await render(<template><DMenus /></template>);
    const menu = getOwner(this).lookup("service:menu");

    assert.true(
      menu.shouldRenderInModal(true),
      "mobile plus modalForMobile renders in a modal"
    );
    assert.false(
      menu.shouldRenderInModal(false),
      "mobile alone does not render in a modal"
    );
    assert.false(
      menu.shouldRenderInModal(),
      "an omitted option does not render in a modal"
    );
  });

  test("@onPositioned fires with the content once the float is positioned", async function (assert) {
    const positioned = [];
    this.onPositioned = (element) => positioned.push(element);

    await render(
      <template>
        <DMenu
          @content="content"
          @inline={{true}}
          @label="label"
          @onPositioned={{this.onPositioned}}
        />
      </template>
    );

    assert.strictEqual(
      positioned.length,
      0,
      "nothing is positioned while the menu is closed"
    );

    await open();

    assert.true(positioned.length > 0, "opening positions the float");
    assert.dom(positioned[0]).hasClass("fk-d-menu", "the content is passed");
  });

  for (const option of ["matchTriggerWidth", "matchTriggerMinWidth"]) {
    test(`@${option} sizes the menu before its content first lays out`, async function (assert) {
      const minWidth = option === "matchTriggerMinWidth";
      const widths = [];
      // Content that sizes itself from the menu, such as a windowed list, measures after render.
      const widen = modifier((element) => {
        element.style.width = "480px";
      });
      const recordWidth = modifier((element) => {
        schedule("afterRender", () =>
          widths.push(element.closest(".fk-d-menu").offsetWidth)
        );
      });

      await render(
        <template>
          <DMenu
            @inline={{true}}
            @label="label"
            @matchTriggerMinWidth={{minWidth}}
            @matchTriggerWidth={{not minWidth}}
            {{widen}}
          >
            <:content>
              <span {{recordWidth}}>content</span>
            </:content>
          </DMenu>
        </template>
      );
      await open();

      assert.strictEqual(
        find(".fk-d-menu__trigger").offsetWidth,
        480,
        "the trigger is wider than the content alone"
      );
      assert.strictEqual(
        widths[0],
        find(".fk-d-menu__trigger").offsetWidth,
        `the content's first layout already has the trigger's width (saw ${widths[0]}px)`
      );
    });
  }

  test("@onPositioned fires when the menu renders as a mobile modal", async function (assert) {
    forceMobile();

    const positioned = [];
    this.onPositioned = (element) => positioned.push(element);

    await render(
      <template>
        <DMenu
          @content="content"
          @inline={{true}}
          @label="label"
          @modalForMobile={{true}}
          @onPositioned={{this.onPositioned}}
        />
      </template>
    );
    await open();

    assert.dom(".fk-d-menu-modal").exists("the menu renders as a modal");
    assert.strictEqual(
      positioned.length,
      1,
      "the modal path reports once, since a modal does not reposition"
    );
    assert
      .dom(positioned[0])
      .hasClass("d-modal", "the modal element is passed");
  });

  test("@modalForMobile - swipe down to close", async function (assert) {
    forceMobile();

    await render(
      <template>
        <DMenu
          @content="content"
          @identifier="foo"
          @inline={{true}}
          @modalForMobile={{true}}
        />
      </template>
    );
    await open();

    assert.dom(".fk-d-menu-modal").exists();

    await swipeDown(".fk-d-menu-modal .d-modal__container");

    assert.dom(".fk-d-menu-modal").doesNotExist();
  });

  test("@modalForMobile - swipe down defers to scrolled content", async function (assert) {
    forceMobile();

    await render(
      <template>
        <DMenu @identifier="foo" @inline={{true}} @modalForMobile={{true}}>
          <div class="test-scroll-area" style="height: 50px; overflow-y: auto">
            <div style="height: 500px">tall content</div>
          </div>
        </DMenu>
      </template>
    );
    await open();

    document.querySelector(".test-scroll-area").scrollTop = 100;

    await swipeDown(".test-scroll-area");

    assert.dom(".fk-d-menu-modal").exists();
  });

  test("@onRegisterApi", async function (assert) {
    this.api = null;
    this.onRegisterApi = (api) => (this.api = api);

    await render(
      <template>
        <DMenu @inline={{true}} @onRegisterApi={{this.onRegisterApi}} />
      </template>
    );

    assert.true(this.api instanceof DMenuInstance);
  });

  test("@onShow", async function (assert) {
    this.test = false;
    this.onShow = () => (this.test = true);

    await render(
      <template><DMenu @inline={{true}} @onShow={{this.onShow}} /></template>
    );
    await open();

    assert.true(this.test);
  });

  test("@onClose", async function (assert) {
    const notClosed = Symbol("not closed");
    this.closeData = notClosed;
    this.onClose = (data) => (this.closeData = data);

    await render(
      <template><DMenu @inline={{true}} @onClose={{this.onClose}} /></template>
    );
    await open();
    await close();

    assert.strictEqual(
      this.closeData,
      undefined,
      "an ordinary close supplies no data"
    );
  });

  test("a service-created menu component can close with data", async function (assert) {
    let closeData;

    await render(
      <template>
        <button class="menu-trigger" type="button">Open</button>
        <DMenus />
      </template>
    );

    await getOwner(this)
      .lookup("service:menu")
      .show(find(".menu-trigger"), {
        component: CloseMenuWithData,
        onClose: (data) => (closeData = data),
      });
    await click(".close-with-data");

    assert.deepEqual(
      closeData,
      { saved: true },
      "onClose receives the data supplied by the rendered component"
    );
  });

  test("close data preserves the default trigger focus", async function (assert) {
    this.api = null;
    this.onRegisterApi = (api) => (this.api = api);

    await render(
      <template>
        <button class="outside-button" type="button">Outside</button>
        <DMenu
          @inline={{true}}
          @label="Open"
          @onRegisterApi={{this.onRegisterApi}}
        />
      </template>
    );

    await open();
    await focus(".outside-button");
    await this.api.close({ data: { saved: true } });

    assert
      .dom(".fk-d-menu__trigger")
      .isFocused("supplying only data still restores focus to the trigger");
  });

  test("-expanded class", async function (assert) {
    await render(
      <template><DMenu @inline={{true}} @label="label" /></template>
    );

    assert.dom(".fk-d-menu__trigger").doesNotHaveClass("-expanded");

    await open();

    assert.dom(".fk-d-menu__trigger").hasClass("-expanded");
  });

  test("trigger id attribute", async function (assert) {
    await render(
      <template><DMenu @inline={{true}} @label="label" /></template>
    );

    assert.dom(".fk-d-menu__trigger").hasAttribute("id");
  });

  test("@identifier", async function (assert) {
    await render(
      <template>
        <DMenu @identifier="tip" @inline={{true}} @label="label" />
      </template>
    );

    assert.dom(".fk-d-menu__trigger").hasAttribute("data-identifier", "tip");

    await open();

    assert.dom(".fk-d-menu").hasAttribute("data-identifier", "tip");
  });

  test("aria-expanded attribute", async function (assert) {
    await render(
      <template><DMenu @inline={{true}} @label="label" /></template>
    );

    assert.dom(".fk-d-menu__trigger").hasAttribute("aria-expanded", "false");

    await open();

    assert.dom(".fk-d-menu__trigger").hasAttribute("aria-expanded", "true");
  });

  test("<:trigger>", async function (assert) {
    await render(
      <template>
        <DMenu @inline={{true}}><:trigger>label</:trigger></DMenu>
      </template>
    );

    assert.dom(".fk-d-menu__trigger").containsText("label");
  });

  test("<:content>", async function (assert) {
    await render(
      <template>
        <DMenu @inline={{true}}><:content>content</:content></DMenu>
      </template>
    );

    await open();

    assert.dom(".fk-d-menu").containsText("content");
  });

  test("content role attribute", async function (assert) {
    await render(
      <template><DMenu @inline={{true}} @label="label" /></template>
    );

    await open();

    assert.dom(".fk-d-menu").hasAttribute("role", "dialog");
    assert
      .dom(".fk-d-menu")
      .doesNotHaveAttribute(
        "aria-expanded",
        "the content carries no expanded state — no role it takes supports one, it could only ever be true while rendered, and the trigger already carries it"
      );
  });

  test("@contentRole none removes container semantics", async function (assert) {
    await render(
      <template>
        <DMenu @contentRole="none" @inline={{true}} @label="label" />
      </template>
    );

    await open();

    assert
      .dom(".fk-d-menu")
      .hasAttribute("role", "none", "the requested role is rendered");
    assert
      .dom(".fk-d-menu")
      .doesNotHaveAttribute(
        "aria-labelledby",
        "the presentational container has no accessible name"
      );
    assert
      .dom(".fk-d-menu")
      .doesNotHaveAttribute(
        "aria-expanded",
        "the presentational container has no ARIA state"
      );
  });

  test("service-created menus use @contentRole", async function (assert) {
    await render(
      <template>
        <div class="menu-trigger"></div>
        <DMenus />
      </template>
    );

    await getOwner(this).lookup("service:menu").show(find(".menu-trigger"), {
      content: "content",
      contentRole: "none",
    });
    await settled();

    assert
      .dom(".fk-d-menu")
      .hasAttribute("role", "none", "the service option reaches the menu body");
  });

  test("@component", async function (assert) {
    this.component = DDefaultToast;

    await render(
      <template>
        <DMenu
          @component={{this.component}}
          @data={{hash message="content"}}
          @inline={{true}}
          @label="test"
        />
      </template>
    );

    await open();

    assert.dom(".fk-d-menu").containsText("content");

    await click(".fk-d-menu .btn");

    assert.dom(".fk-d-menu").doesNotExist();
  });

  test("content aria-labelledby attribute", async function (assert) {
    await render(
      <template><DMenu @inline={{true}} @label="label" /></template>
    );

    await open();

    assert.strictEqual(
      document.querySelector(".fk-d-menu__trigger").id,
      document.querySelector(".fk-d-menu").getAttribute("aria-labelledby")
    );
  });

  test("@closeOnEscape", async function (assert) {
    await render(
      <template>
        <DMenu @closeOnEscape={{true}} @inline={{true}} @label="label" />
      </template>
    );
    await open();
    await triggerKeyEvent(document.activeElement, "keydown", "Escape");

    assert.dom(".fk-d-menu").doesNotExist();

    await render(
      <template>
        <DMenu @closeOnEscape={{false}} @inline={{true}} @label="label" />
      </template>
    );
    await open();
    await triggerKeyEvent(document.activeElement, "keydown", "Escape");

    assert.dom(".fk-d-menu").exists();
  });

  test("Escape closes only the newest of nested menus", async function (assert) {
    await render(
      <template>
        <DMenu
          @contentClass="outer-content"
          @inline={{true}}
          @label="outer"
          @triggerClass="outer-trigger"
        >
          <DMenu
            @contentClass="inner-content"
            @inline={{true}}
            @label="inner"
            @triggerClass="inner-trigger"
          />
        </DMenu>
      </template>
    );
    await click(".outer-trigger");
    await click(".inner-trigger");
    await triggerKeyEvent(document.activeElement, "keydown", "Escape");

    assert.dom(".inner-content").doesNotExist("the inner menu closes");
    assert.dom(".outer-content").exists("the outer menu stays open");

    await triggerKeyEvent(document.activeElement, "keydown", "Escape");

    assert.dom(".outer-content").doesNotExist("the next Escape closes it");
  });

  test("Escape closes only a mobile sheet opened from a menu", async function (assert) {
    forceMobile();

    await render(
      <template>
        <DMenu
          @contentClass="outer-content"
          @inline={{true}}
          @label="outer"
          @triggerClass="outer-trigger"
        >
          <DMenu
            @contentClass="sheet-content"
            @inline={{true}}
            @label="inner"
            @modalForMobile={{true}}
            @triggerClass="sheet-trigger"
          />
        </DMenu>
      </template>
    );
    await click(".outer-trigger");
    await click(".sheet-trigger");

    assert.dom(".fk-d-menu-modal.sheet-content").exists("the sheet is open");

    await triggerKeyEvent(document.activeElement, "keydown", "Escape");

    assert.dom(".sheet-content").doesNotExist("the sheet closes");
    assert.dom(".outer-content").exists("the menu under it stays open");
    assert
      .dom(".sheet-trigger")
      .isFocused("focus returns to the sheet's trigger");

    await triggerKeyEvent(document.activeElement, "keydown", "Escape");

    assert
      .dom(".outer-content")
      .doesNotExist("the next Escape closes the menu");
  });

  test("Escape closes only a mobile sheet opened from a modal", async function (assert) {
    forceMobile();
    let closed = 0;
    const closeModal = () => closed++;

    await render(
      <template>
        <DModal @closeModal={{closeModal}} @inline={{true}}>
          <DMenu
            @contentClass="sheet-content"
            @inline={{true}}
            @label="inner"
            @modalForMobile={{true}}
            @triggerClass="sheet-trigger"
          />
        </DModal>
      </template>
    );
    await click(".sheet-trigger");
    await triggerKeyEvent(document.activeElement, "keydown", "Escape");

    assert.dom(".sheet-content").doesNotExist("the sheet closes");
    assert.strictEqual(closed, 0, "the modal under it stays open");
    assert
      .dom(".sheet-trigger")
      .isFocused("focus returns to the sheet's trigger");

    await triggerKeyEvent(document.activeElement, "keydown", "Escape");

    assert.strictEqual(closed, 1, "the next Escape closes the modal");
  });

  test("@closeOnClickOutside", async function (assert) {
    await render(
      <template>
        <span class="test">test</span><DMenu
          @closeOnClickOutside={{true}}
          @inline={{true}}
          @label="label"
        />
      </template>
    );
    await open();
    await triggerEvent(".test", "pointerdown");

    assert.dom(".fk-d-menu").doesNotExist();

    await render(
      <template>
        <span class="test">test</span><DMenu
          @closeOnClickOutside={{false}}
          @inline={{true}}
          @label="label"
        />
      </template>
    );
    await open();
    await triggerEvent(".test", "pointerdown");

    assert.dom(".fk-d-menu").exists();
  });

  test("@maxWidth", async function (assert) {
    await render(
      <template>
        <DMenu @inline={{true}} @label="label" @maxWidth={{20}} />
      </template>
    );
    await open();

    assert.dom(".fk-d-menu").hasStyle({ maxWidth: "20px" });
  });

  test("@constrainHeightToViewport caps the content at the room on its side", async function (assert) {
    await render(
      <template>
        <DMenu
          @constrainHeightToViewport={{true}}
          @inline={{true}}
          @label="label"
        >
          <:content>
            <div style="height: 3000px">tall content</div>
          </:content>
        </DMenu>
      </template>
    );
    await open();

    assert.true(
      find(".fk-d-menu__inner-content").style.maxHeight.endsWith("px"),
      "the content gets a max-height in pixels"
    );
  });

  test("@constrainHeightToViewport with @crossAxisShift={{false}} caps the menu at exactly the room on its side", async function (assert) {
    await render(
      <template>
        <div class="menu"><div class="fk-d-menu__inner-content"></div></div>
      </template>
    );
    const trigger = {
      getBoundingClientRect: () =>
        new DOMRect(100, window.innerHeight - 100, 100, 20),
    };
    const menu = find(".menu");
    const inner = find(".fk-d-menu__inner-content");
    menu.style.cssText = "position: fixed; width: 100px";
    inner.style.height = "20px";
    const options = {
      constrainHeightToViewport: true,
      // Without it the menu may shift over its trigger, and the cap is the whole window.
      crossAxisShift: false,
      fallbackPlacements: ["top"],
      offset: 0,
      padding: 0,
      placement: "bottom",
      strategy: "fixed",
    };

    // The room below, as Floating UI measures it for the flip.
    let room;
    await computePosition(trigger, menu, {
      placement: "bottom",
      strategy: "fixed",
      middleware: [
        size({
          apply({ availableHeight }) {
            room = availableHeight;
          },
        }),
      ],
    });
    // The inner box keeps its own padding and border, which its height leaves out.
    const innerExtra = inner.offsetHeight - 20;
    const frame = menu.offsetHeight - inner.offsetHeight;
    // As tall as the room, so it just fits.
    const fitting = Math.floor(room) - frame;
    inner.style.height = `${fitting - innerExtra}px`;

    await updatePosition(trigger, menu, options);

    assert.strictEqual(menu.dataset.placement, "bottom", "it fits below");
    assert.strictEqual(
      inner.offsetHeight,
      fitting,
      `the height cap doesn't cut it (room ${room}px, max-height ${inner.style.maxHeight})`
    );

    inner.style.height = "3000px";
    await updatePosition(trigger, menu, {
      ...options,
      fallbackPlacements: ["bottom"],
    });

    assert.strictEqual(
      menu.offsetHeight,
      Math.floor(room),
      `a taller menu is cut to the room (max-height ${inner.style.maxHeight})`
    );
  });

  test("@constrainHeightToViewport moves a capped menu to the other side in the same frame, without a ResizeObserver loop", async function (assert) {
    const fallbackPlacements = ["top"];
    await render(
      <template>
        <div class="above" style="height: 300px"></div>
        <DMenu
          @constrainHeightToViewport={{true}}
          @crossAxisShift={{false}}
          @fallbackPlacements={{fallbackPlacements}}
          @inline={{true}}
          @label="label"
          @placement="bottom"
        >
          <:content>
            <div class="grow" style="height: 20px"></div>
          </:content>
        </DMenu>
      </template>
    );
    await open();

    const menu = find(".fk-d-menu");
    const trigger = find(".fk-d-menu__trigger");
    const inner = find(".fk-d-menu__inner-content");
    assert.strictEqual(menu.dataset.placement, "bottom", "precondition: below");

    // Deeper than the menu, so watching it adds no loop of its own.
    const frames = [];
    const watch = new ResizeObserver(() => {
      const menuRect = menu.getBoundingClientRect();
      frames.push({
        placement: menu.dataset.placement,
        clearOfTrigger:
          menuRect.bottom <= trigger.getBoundingClientRect().top + 0.5,
        fillsItsCap: inner.offsetHeight >= parseFloat(inner.style.maxHeight),
      });
    });
    const loopErrors = [];
    const recordLoopError = (event) => {
      if (event.message?.includes("ResizeObserver")) {
        loopErrors.push(event.message);
      }
    };
    window.addEventListener("error", recordLoopError);
    try {
      watch.observe(inner);
      await waitUntil(() => frames.length > 0);
      frames.length = 0;
      // The menu grows to its cap as the page above grows, so it no longer fits below.
      find(".above").style.height = "560px";
      find(".grow").style.height = "3000px";
      await waitUntil(() => frames.length > 0);
      await settled();
    } finally {
      watch.disconnect();
      window.removeEventListener("error", recordLoopError);
    }

    assert.deepEqual(
      frames[0],
      { placement: "top", clearOfTrigger: true, fillsItsCap: true },
      `the first frame after the change has it above, clear of its trigger, at its new cap (${JSON.stringify(frames)})`
    );
    assert.deepEqual(loopErrors, [], "the move raises no ResizeObserver loop");
  });

  test("@crossAxisShift={{false}} keeps a menu too tall for its side off its trigger", async function (assert) {
    const fallbackPlacements = ["bottom-start"];

    await render(
      <template>
        <div style="height: 160px"></div>
        <DMenu
          @crossAxisShift={{false}}
          @fallbackPlacements={{fallbackPlacements}}
          @inline={{true}}
          @label="label"
          @placement="bottom-start"
        >
          <:content>
            <div style="height: 3000px">tall content</div>
          </:content>
        </DMenu>
      </template>
    );
    await open();

    const menuTop = find(".fk-d-menu").getBoundingClientRect().top;
    const triggerBottom = find(".fk-d-menu__trigger").getBoundingClientRect()
      .bottom;

    assert.true(
      menuTop >= triggerBottom,
      `the menu (top ${menuTop}px) stays below its trigger (bottom ${triggerBottom}px)`
    );
  });

  test("applies position", async function (assert) {
    await render(
      <template><DMenu @inline={{true}} @label="label" /></template>
    );
    await open();

    assert.dom(".fk-d-menu").hasAttribute("style", /top: [\d.]+?px/);
    assert.dom(".fk-d-menu").hasAttribute("style", /left: [\d.]+?px/);
  });

  test("content close argument", async function (assert) {
    await render(
      <template>
        <DMenu @inline={{true}}><:trigger>test</:trigger><:content
            as |args|
          ><DButton @action={{args.close}} @icon="xmark" /></:content></DMenu>
      </template>
    );
    await open();

    await click(".d-icon-xmark");

    assert.dom(".fk-d-menu").doesNotExist();
  });

  test("trigger expanded argument reflects the open state", async function (assert) {
    await render(
      <template>
        <DMenu @inline={{true}}>
          <:trigger as |args|>
            <span class="expanded-flag">{{if
                args.expanded
                "open"
                "closed"
              }}</span>
          </:trigger>
          <:content>content</:content>
        </DMenu>
      </template>
    );

    assert
      .dom(".expanded-flag")
      .hasText("closed", "expanded is false when closed");

    await open();
    assert
      .dom(".expanded-flag")
      .hasText("open", "expanded flips to true on open");
  });

  test("trigger disabled argument reflects the disabled state", async function (assert) {
    const disabled = tracked(false);

    await render(
      <template>
        <DMenu @disabled={{disabled.value}} @inline={{true}}>
          <:trigger as |args|>
            <span class="disabled-flag">{{if args.disabled "off" "on"}}</span>
          </:trigger>
          <:content>content</:content>
        </DMenu>
      </template>
    );

    assert.dom(".disabled-flag").hasText("on", "disabled is false by default");

    disabled.value = true;
    await rerender();
    assert
      .dom(".disabled-flag")
      .hasText(
        "off",
        "a custom trigger sees the veto it cannot read from @disabled"
      );
  });

  test("@autofocus", async function (assert) {
    await render(
      <template>
        <DMenu @autofocus={{true}} @inline={{true}}>
          <:content>
            <DButton class="my-button" />
          </:content>
        </DMenu>
      </template>
    );
    await open();

    assert.dom(document.activeElement).hasClass("my-button");
  });

  test("closing hands focus back to the trigger when the menu holds it", async function (assert) {
    await render(
      <template>
        <span class="test">test</span><DMenu
          @autofocus={{true}}
          @inline={{true}}
          @label="label"
        >
          <:content>
            <DButton class="my-button" />
          </:content>
        </DMenu>
      </template>
    );

    await open();
    assert.dom(document.activeElement).hasClass("my-button");

    await triggerEvent(".test", "pointerdown");

    assert
      .dom(document.activeElement)
      .hasClass(
        "fk-d-menu__trigger",
        "a click outside closes the menu and returns focus to the trigger"
      );

    await open();
    await close();

    assert
      .dom(document.activeElement)
      .hasClass(
        "fk-d-menu__trigger",
        "toggling the menu shut from its trigger also returns focus"
      );
  });

  test("closing leaves focus alone when something else has taken it", async function (assert) {
    await render(
      <template>
        <DButton class="outside-button" /><DMenu
          @autofocus={{true}}
          @inline={{true}}
          @label="label"
        >
          <:content>
            <DButton class="my-button" />
          </:content>
        </DMenu>
      </template>
    );

    await open();
    await focus(".outside-button");
    await triggerEvent(".outside-button", "pointerdown");

    assert
      .dom(document.activeElement)
      .hasClass(
        "outside-button",
        "focus stays where the user put it rather than snapping to the trigger"
      );
  });

  test("a menu can be closed by identifier", async function (assert) {
    await render(
      <template>
        <DMenu @identifier="test" @inline={{true}}>test</DMenu>
      </template>
    );
    await open();

    await getOwner(this).lookup("service:menu").close("test");

    assert.dom(".fk-d-menu.test-content").doesNotExist();
  });

  test("get a menu by identifier", async function (assert) {
    await render(
      <template>
        <DMenu @identifier="test" @inline={{true}}>test</DMenu>
      </template>
    );
    await open();

    const activeMenu = getOwner(this)
      .lookup("service:menu")
      .getByIdentifier("test");

    await activeMenu.close();

    assert.dom(".fk-d-menu.test-content").doesNotExist();
  });

  test("opening a menu with the same identifier", async function (assert) {
    await render(
      <template>
        <DMenu @class="first" @identifier="foo" @inline={{true}}>1</DMenu><DMenu
          @class="second"
          @identifier="foo"
          @inline={{true}}
        >2</DMenu>
      </template>
    );

    await click(".first.fk-d-menu__trigger");

    assert.dom(".foo-content.first").exists();
    assert.dom(".foo-content.second").doesNotExist();

    await click(".second.fk-d-menu__trigger");

    assert.dom(".foo-content.first").doesNotExist();
    assert.dom(".foo-content.second").exists();
  });

  test("@groupIdentifier", async function (assert) {
    await render(
      <template>
        <DMenu
          @class="first"
          @groupIdentifier="foo"
          @inline={{true}}
        >1</DMenu><DMenu
          @class="second"
          @groupIdentifier="foo"
          @inline={{true}}
        >2</DMenu>
      </template>
    );

    await click(".first.fk-d-menu__trigger");

    assert.dom(".fk-d-menu.first").exists();
    assert.dom(".fk-d-menu.second").doesNotExist();

    await click(".second.fk-d-menu__trigger");

    assert.dom(".fk-d-menu.first").doesNotExist();
    assert.dom(".fk-d-menu.second").exists();
  });

  test("empty @identifier/@groupIdentifier", async function (assert) {
    await render(
      <template>
        <DMenu @class="first" @inline={{true}}>1</DMenu><DMenu
          @class="second"
          @inline={{true}}
        >2</DMenu>
      </template>
    );

    await click(".first.fk-d-menu__trigger");

    assert.dom(".fk-d-menu.first").exists();
    assert.dom(".fk-d-menu.second").doesNotExist();

    await click(".second.fk-d-menu__trigger");

    assert.dom(".fk-d-menu.first").exists("doesn't autoclose");
    assert.dom(".fk-d-menu.second").exists();
  });

  test("@class", async function (assert) {
    await render(
      <template>
        <DMenu @class="first" @inline={{true}}>1</DMenu>
      </template>
    );

    await open();

    assert.dom(".fk-d-menu__trigger.first").exists();
    assert.dom(".fk-d-menu.first").exists();
  });

  test("@triggerClass", async function (assert) {
    await render(
      <template>
        <DMenu @inline={{true}} @triggerClass="first">1</DMenu>
      </template>
    );

    await open();

    assert.dom(".fk-d-menu__trigger.first").exists();
    assert.dom(".fk-d-menu.first").doesNotExist();
  });

  test("@contentClass", async function (assert) {
    await render(
      <template>
        <DMenu @contentClass="first" @inline={{true}}>1</DMenu>
      </template>
    );

    await open();

    assert.dom(".fk-d-menu__trigger.first").doesNotExist();
    assert.dom(".fk-d-menu.first").exists();
  });

  test("focusTrigger on close", async function (assert) {
    this.api = null;
    this.onRegisterApi = (api) => (this.api = api);
    this.close = async () => await this.api.close();

    await render(
      <template>
        <DMenu
          @icon="xmark"
          @inline={{true}}
          @onRegisterApi={{this.onRegisterApi}}
        >
          <DButton class="close" @action={{this.close}} @icon="xmark" />
        </DMenu>
      </template>
    );

    await click(".fk-d-menu__trigger");
    await triggerKeyEvent(document.activeElement, "keydown", "Tab");
    await triggerKeyEvent(document.activeElement, "keydown", "Enter");

    assert.dom(".fk-d-menu__trigger").isFocused();
  });

  test("Tab enters the menu at the first control that can take focus", async function (assert) {
    await render(
      <template>
        <DMenu @inline={{true}}>
          <label>Upload <input style="visibility: hidden" type="file" /></label>
          <button disabled type="button">Restore</button>
          <button class="first" type="button">Back up</button>
        </DMenu>
      </template>
    );

    await open();
    await triggerKeyEvent(".fk-d-menu__trigger", "keydown", "Tab");

    assert.dom(".first").isFocused();
  });

  test("focusTrigger=false still rescues focus the menu was holding", async function (assert) {
    this.api = null;
    this.onRegisterApi = (api) => (this.api = api);
    this.close = async () => await this.api.close({ focusTrigger: false });

    await render(
      <template>
        <DMenu
          @icon="xmark"
          @inline={{true}}
          @onRegisterApi={{this.onRegisterApi}}
        >
          <DButton class="close" @action={{this.close}} @icon="xmark" />
        </DMenu>
      </template>
    );

    await click(".fk-d-menu__trigger");
    await triggerKeyEvent(document.activeElement, "keydown", "Tab");
    await triggerKeyEvent(document.activeElement, "keydown", "Enter");

    assert.dom(".fk-d-menu__trigger").isFocused();
  });

  test("traps pointerdown events only when expanded ", async function (assert) {
    let propagated = false;

    const listener = () => {
      propagated = true;
    };

    this.didInsert = (element) => {
      element.addEventListener("pointerdown", listener);
    };
    this.willDestroy = (element) => {
      element.removeEventListener("pointerdown", listener);
    };

    await render(
      <template>
        <div {{didInsert this.didInsert}} {{willDestroy this.willDestroy}}>
          <DMenu
            @identifier="d-menu-pointerdown-trap-test"
            @inline={{true}}
            @label="label"
          />
        </div>
      </template>
    );

    await triggerEvent(".d-menu-pointerdown-trap-test-trigger", "pointerdown");

    assert.true(
      propagated,
      "the pointerdown event is propagated to the parent element when the menu isn't expanded"
    );

    propagated = false;

    await open();
    await triggerEvent(".d-menu-pointerdown-trap-test-trigger", "pointerdown");

    assert.false(
      propagated,
      "the pointerdown event isn't propagated to the parent element when the menu is expanded"
    );
  });

  test("@triggerComponent", async function (assert) {
    await render(
      <template>
        <DMenu @inline={{true}} @triggerComponent={{dElement "span"}}>1</DMenu>
      </template>
    );

    await open();

    assert.dom("span.fk-d-menu__trigger").exists();
  });

  test("@disabled blocks a custom trigger and updates reactively", async function (assert) {
    const disabled = tracked(true);

    await render(
      <template>
        <DMenu
          @content="content"
          @disabled={{disabled.value}}
          @inline={{true}}
          @triggerComponent={{dElement "div"}}
        />
      </template>
    );

    await click(".fk-d-menu__trigger");
    assert
      .dom(".fk-d-menu")
      .doesNotExist("a custom trigger cannot open while disabled");

    disabled.value = false;
    await rerender();
    await click(".fk-d-menu__trigger");
    assert
      .dom(".fk-d-menu")
      .exists("clearing disabled after mount restores trigger opening");

    disabled.value = true;
    await settled();
    assert
      .dom(".fk-d-menu")
      .doesNotExist("setting disabled closes an open menu");

    await click(".fk-d-menu__trigger");
    assert
      .dom(".fk-d-menu")
      .doesNotExist("setting disabled after mount re-gates trigger opening");
  });

  test("@disabled blocks the default button trigger", async function (assert) {
    await render(
      <template>
        <DMenu
          @content="content"
          @disabled={{true}}
          @inline={{true}}
          @label="label"
        />
      </template>
    );

    assert
      .dom(".fk-d-menu__trigger")
      .isDisabled("the default trigger retains its native disabled state");

    find(".fk-d-menu__trigger").dispatchEvent(
      new MouseEvent("click", { bubbles: true })
    );
    await settled();
    assert
      .dom(".fk-d-menu")
      .doesNotExist("the default trigger cannot open while disabled");
  });

  test("disabled delayed-hover does not swallow the first click after re-enabling", async function (assert) {
    const disabled = tracked(true);

    await render(
      <template>
        <DMenu
          @content="content"
          @disabled={{disabled.value}}
          @inline={{true}}
          @triggerComponent={{dElement "div"}}
          @triggers={{array "delayed-hover" "click"}}
        />
      </template>
    );

    triggerEvent(".fk-d-menu__trigger", "pointerenter");
    await settled();
    assert
      .dom(".fk-d-menu")
      .doesNotExist("disabled vetoes the delayed-hover open");

    disabled.value = false;
    await rerender();
    await click(".fk-d-menu__trigger");
    assert
      .dom(".fk-d-menu")
      .exists("the first click after re-enabling opens the menu");
  });

  test("disabling during beforeTrigger vetoes the pending open", async function (assert) {
    const disabled = tracked(false);
    let resolveBeforeTrigger;
    const beforeTrigger = () =>
      new Promise((resolve) => (resolveBeforeTrigger = resolve));

    await render(
      <template>
        <DMenu
          @beforeTrigger={{beforeTrigger}}
          @content="content"
          @disabled={{disabled.value}}
          @inline={{true}}
          @triggerComponent={{dElement "div"}}
        />
      </template>
    );

    find(".fk-d-menu__trigger").dispatchEvent(
      new MouseEvent("click", { bubbles: true })
    );
    disabled.value = true;
    await rerender();
    resolveBeforeTrigger();
    await settled();

    assert
      .dom(".fk-d-menu")
      .doesNotExist(
        "a pending trigger cannot open after the menu becomes disabled"
      );
  });

  test("disabling an open menu returns focus to a trigger that stays focusable", async function (assert) {
    const disabled = tracked(false);

    await render(
      <template>
        <DMenu
          tabindex="0"
          @disabled={{disabled.value}}
          @inline={{true}}
          @triggerComponent={{dElement "div"}}
        >
          <:content><input class="menu-input" /></:content>
        </DMenu>
      </template>
    );

    await click(".fk-d-menu__trigger");
    await focus(".menu-input");
    assert.dom(".menu-input").isFocused("focus moved into the open menu");

    disabled.value = true;
    await settled();

    assert.dom(".fk-d-menu").doesNotExist("becoming disabled closed the menu");
    assert
      .dom(".fk-d-menu__trigger")
      .isFocused(
        "the close hands focus back, so a caller that keeps its trigger focusable does not lose it"
      );
  });

  test("a disabled trigger still consumes its click (does not fall through to a clickable ancestor)", async function (assert) {
    let ancestorClicks = 0;
    const onAncestorClick = () => ancestorClicks++;

    await render(
      <template>
        {{! eslint-disable ember/template-no-invalid-interactive }}
        <div {{on "click" onAncestorClick}}>
          <DMenu
            @content="content"
            @disabled={{true}}
            @inline={{true}}
            @triggerComponent={{dElement "div"}}
          />
        </div>
      </template>
    );

    await click(".fk-d-menu__trigger");

    assert.dom(".fk-d-menu").doesNotExist("the disabled menu does not open");
    assert.strictEqual(
      ancestorClicks,
      0,
      "the disabled trigger consumes the click instead of activating its ancestor"
    );
  });

  test("@matchTriggerWidth", async function (assert) {
    await render(
      <template>
        <DMenu
          style="width: 200px;"
          @inline={{true}}
          @label="a long label"
          @matchTriggerWidth={{true}}
        >1</DMenu>
      </template>
    );

    await open();

    assert.dom(".fk-d-menu.-content").hasStyle({
      width: "200px",
    });
  });

  // Matching the trigger's width already decides the width, so the menu's default max width
  // must not cap it: a trigger wider than the cap would otherwise get a narrower menu.
  test("@matchTriggerWidth is not capped by the default max width", async function (assert) {
    await render(
      <template>
        <DMenu
          style="width: 500px;"
          @inline={{true}}
          @label="a long label"
          @matchTriggerWidth={{true}}
        >1</DMenu>
      </template>
    );

    await open();

    assert.dom(".fk-d-menu.-content").hasStyle({ width: "500px" });
  });

  test("@matchTriggerWidth is not capped by an explicit @maxWidth", async function (assert) {
    await render(
      <template>
        <DMenu
          style="width: 500px;"
          @inline={{true}}
          @label="a long label"
          @matchTriggerWidth={{true}}
          @maxWidth={{300}}
        >1</DMenu>
      </template>
    );

    await open();

    assert.dom(".fk-d-menu.-content").hasStyle({ width: "500px" });
  });

  // A trigger measured through a transform comes back a fraction of a pixel off, by a different
  // amount each time the transform changes, as it does while a modal animates in.
  ["matchTriggerWidth", "matchTriggerMinWidth"].forEach((arg) => {
    test(`@${arg} keeps the menu's width while a transform around the trigger changes`, async function (assert) {
      const matchWidth = arg === "matchTriggerWidth";
      const matchMinWidth = arg === "matchTriggerMinWidth";

      await render(
        <template>
          <div class="scaled" style="transform: scale(0.7)">
            <DMenu
              style="width: 537px;"
              @inline={{true}}
              @label="a long label"
              @matchTriggerMinWidth={{matchMinWidth}}
              @matchTriggerWidth={{matchWidth}}
            >1</DMenu>
          </div>
        </template>
      );

      await open();

      assert.strictEqual(
        find(".fk-d-menu.-content").offsetWidth,
        537,
        "the menu opens as wide as the trigger"
      );

      const widths = new Set();
      const observer = new ResizeObserver((entries) => {
        for (const entry of entries) {
          widths.add(entry.contentRect.width);
        }
      });
      observer.observe(find(".fk-d-menu.-content"));
      const nextFrame = () =>
        new Promise((resolve) => requestAnimationFrame(resolve));
      await nextFrame();

      for (let step = 1; step <= 30; step++) {
        find(".scaled").style.transform = `scale(${0.7 + step / 100})`;
        window.dispatchEvent(new Event("resize"));
        await settled();
        await nextFrame();
      }
      observer.disconnect();

      assert.deepEqual(
        [...widths],
        [[...widths][0]],
        "the menu is never resized while the trigger's width stays the same"
      );

      find(".fk-d-menu__trigger").style.width = "400px";
      await nextFrame();
      await settled();

      assert.strictEqual(
        find(".fk-d-menu.-content").offsetWidth,
        400,
        "the menu still follows a real change to the trigger's width"
      );
    });
  });

  test("@matchTriggerWidth replaces a menu width set in another unit", async function (assert) {
    await render(
      <template>
        <DMenu
          style="width: 200px;"
          @inline={{true}}
          @label="a long label"
          @matchTriggerWidth={{true}}
        >1</DMenu>
      </template>
    );

    await open();
    find(".fk-d-menu.-content").style.width = "200%";
    window.dispatchEvent(new Event("resize"));
    await settled();

    assert.dom(".fk-d-menu.-content").hasStyle({ width: "200px" });
  });

  test("delayed-hover opens menu after delay", async function (assert) {
    await render(
      <template>
        <DMenu
          @content="content"
          @inline={{true}}
          @label="label"
          @triggers={{array "delayed-hover"}}
        />
      </template>
    );

    triggerEvent(".fk-d-menu__trigger", "pointerenter");
    assert.dom(".fk-d-menu").doesNotExist("menu not open before delay");

    await settled();

    assert.dom(".fk-d-menu").exists("menu opens after delay");
  });

  test("delayed-hover cancels when pointer leaves before delay", async function (assert) {
    await render(
      <template>
        <DMenu
          @content="content"
          @inline={{true}}
          @label="label"
          @triggers={{array "delayed-hover"}}
        />
      </template>
    );

    triggerEvent(".fk-d-menu__trigger", "pointerenter");
    await triggerEvent(".fk-d-menu__trigger", "pointerleave");

    assert.dom(".fk-d-menu").doesNotExist("menu does not open after leave");
  });

  test("delayed-hover click during pending delay opens menu", async function (assert) {
    await render(
      <template>
        <DMenu
          @content="content"
          @inline={{true}}
          @label="label"
          @triggers={{array "delayed-hover" "click"}}
        />
      </template>
    );

    triggerEvent(".fk-d-menu__trigger", "pointerenter");
    await click(".fk-d-menu__trigger");

    assert
      .dom(".fk-d-menu")
      .exists("menu opens via click during pending hover");
  });

  test("@matchTriggerMinWidth", async function (assert) {
    await render(
      <template>
        <DMenu
          style="width: 200px;"
          @inline={{true}}
          @label="a long label"
          @matchTriggerMinWidth={{true}}
        >1</DMenu>
      </template>
    );

    await open();

    assert.dom(".fk-d-menu.-content").hasStyle({
      minWidth: "200px",
    });
  });

  test("@hoverGracePeriod keeps the menu open while the pointer crosses to the content", async function (assert) {
    await render(
      <template>
        <DMenu
          @content="content"
          @hoverGracePeriod={{150}}
          @inline={{true}}
          @label="label"
          @triggers={{array "hover"}}
          @untriggers={{array "hover"}}
        />
      </template>
    );

    await triggerEvent(".fk-d-menu__trigger", "pointermove");
    assert.dom(".fk-d-menu").exists();

    const trigger = document.querySelector(".fk-d-menu__trigger");
    const content = document.querySelector(".fk-d-menu");
    trigger.dispatchEvent(new PointerEvent("pointerleave"));
    content.dispatchEvent(new PointerEvent("pointerenter"));
    await settled();

    assert.dom(".fk-d-menu").exists();
  });

  test("@hoverGracePeriod closes the menu after the grace period when the pointer leaves entirely", async function (assert) {
    await render(
      <template>
        <DMenu
          @content="content"
          @hoverGracePeriod={{150}}
          @inline={{true}}
          @label="label"
          @triggers={{array "hover"}}
          @untriggers={{array "hover"}}
        />
      </template>
    );

    await triggerEvent(".fk-d-menu__trigger", "pointermove");
    await triggerEvent(".fk-d-menu__trigger", "pointerleave");

    assert.dom(".fk-d-menu").doesNotExist();
  });

  test("default hoverGracePeriod (0) does not install hover-close on interactive menus", async function (assert) {
    await render(
      <template>
        <DMenu
          @content="content"
          @inline={{true}}
          @label="label"
          @triggers={{array "hover"}}
          @untriggers={{array "hover"}}
        />
      </template>
    );

    await triggerEvent(".fk-d-menu__trigger", "pointermove");
    await triggerEvent(".fk-d-menu__trigger", "pointerleave");

    assert
      .dom(".fk-d-menu")
      .exists("interactive menu stays open without grace period");
  });

  test("destroys its instance when the menu itself is torn down", async function (assert) {
    const rendered = tracked(true);

    await render(
      <template>
        {{#if rendered.value}}
          <DMenu @content="content" @inline={{true}} @label="label" />
        {{/if}}
      </template>
    );

    await click(".fk-d-menu__trigger");
    assert.dom(".fk-d-menu").exists();

    const menuService = getOwner(this).lookup("service:menu");
    assert.strictEqual(menuService.registeredMenus.size, 1, "menu registered");

    rendered.value = false;
    await rerender();

    assert.dom(".fk-d-menu").doesNotExist("the float is gone");
    assert.strictEqual(
      menuService.registeredMenus.size,
      0,
      "the instance is not leaked"
    );
  });

  test("a changing triggerComponent does not kill the menu", async function (assert) {
    const label = tracked("first");

    const trigger = <template>
      <button ...attributes type="button">{{@componentArgs.expanded}}</button>
    </template>;
    const otherTrigger = <template>
      <button ...attributes type="button">changed</button>
    </template>;

    await render(
      <template>
        <DMenu
          @content="content"
          @inline={{true}}
          @triggerComponent={{if (eq label.value "first") trigger otherTrigger}}
        />
      </template>
    );

    await click(".fk-d-menu__trigger");
    assert.dom(".fk-d-menu").exists("opens with the first trigger");

    await click(".fk-d-menu__trigger");
    label.value = "second";
    await rerender();

    await click(".fk-d-menu__trigger");
    assert
      .dom(".fk-d-menu")
      .exists("still opens after the trigger component is swapped");
  });
  test("@closeOnScroll ignores an overflow container whose content fits", async function (assert) {
    await render(
      <template>
        <div class="scroller" style="height: 100px; overflow-y: auto">
          <div style="height: 1000px">
            <div style="overflow-x: auto">
              <DMenu
                @closeOnScroll={{true}}
                @content="content"
                @inline={{true}}
                @label="label"
              />
            </div>
          </div>
        </div>
      </template>
    );

    await click(".fk-d-menu__trigger");
    assert.dom(".fk-d-menu").exists();

    await triggerEvent(".scroller", "scroll");

    assert
      .dom(".fk-d-menu")
      .doesNotExist(
        "scrolling the nearest scrollable ancestor closes the menu"
      );
  });

  module("inside a modal dialog", function () {
    test("renders within the dialog, where assistive technology can reach it", async function (assert) {
      await render(
        <template>
          <DMenus />
          <DModal @inline={{true}} @title="Manage">
            <:body>
              <DMenu
                @content="content"
                @identifier="in-modal"
                @inline={{false}}
                @label="Open"
              />
            </:body>
          </DModal>
        </template>
      );
      await click(".fk-d-menu__trigger");

      assert
        .dom("[aria-modal='true'] .fk-d-menu[data-identifier='in-modal']")
        .exists("the menu is inside the modal dialog");
      assert
        .dom("#d-menu-portals .fk-d-menu")
        .doesNotExist("nothing renders in the page's menu portal");
    });

    test("takes pointer events there, though the dialog lets them through", async function (assert) {
      await render(
        <template>
          <DMenus />
          <DModal @inline={{true}} @title="Manage">
            <:body>
              <DMenu
                @content="content"
                @identifier="in-modal"
                @inline={{false}}
                @label="Open"
              />
            </:body>
          </DModal>
        </template>
      );
      await click(".fk-d-menu__trigger");

      assert.strictEqual(
        getComputedStyle(find(".fk-d-menu[data-identifier='in-modal']"))
          .pointerEvents,
        "auto"
      );
    });

    test("a menu outside any modal still renders in the page's menu portal", async function (assert) {
      await render(
        <template>
          <DMenus />
          <DMenu
            @content="content"
            @identifier="outside"
            @inline={{false}}
            @label="Open"
          />
        </template>
      );
      await click(".fk-d-menu__trigger");

      assert
        .dom("#d-menu-portals .fk-d-menu[data-identifier='outside']")
        .exists();
    });
  });

  test("closing an unregistered menu does not probe the registry", async function (assert) {
    const menu = getOwner(this).lookup("service:menu");
    const instance = menu.newInstance(document.createElement("button"));
    let probes = 0;

    // A tracked set strongly retains any absent key passed to `has()`, and
    // nothing else exposes that retention, so the probe itself is asserted.
    menu.registeredMenus = new Proxy(menu.registeredMenus, {
      get(target, prop, receiver) {
        if (prop === "has") {
          probes++;
        }
        return Reflect.get(target, prop, receiver);
      },
    });

    await menu.close(instance);

    assert.strictEqual(
      probes,
      0,
      "the registry is not probed for an absent menu"
    );
  });
});

/** Holds frames so assertions can observe the collapsed trigger before removal. */
function holdFrames(sandbox) {
  const frames = [];
  const stub = sandbox
    .stub(window, "requestAnimationFrame")
    .callsFake((callback) => frames.push(callback));
  let released = false;

  return () => {
    if (released) {
      return;
    }
    released = true;
    stub.restore();
    frames.splice(0).forEach((callback) => callback(performance.now()));
  };
}

/** Flushes rendering without waiting for the deliberately held paint waiter. */
async function renderCloseUpdate() {
  await Promise.resolve();
  await rerender();
}

module(
  "Integration | Component | FloatKit | DMenu | closing",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      this.sandbox = sinon.createSandbox();
      this.sandbox.stub(document, "hidden").value(false);
    });

    hooks.afterEach(function () {
      this.sandbox.restore();
    });

    test("collapse is painted before removal and focus returns after removal", async function (assert) {
      let api;
      const register = (instance) => (api = instance);

      await render(
        <template>
          <DMenu @inline={{true}} @label="Options" @onRegisterApi={{register}}>
            <button class="menu-action" type="button">Action</button>
          </DMenu>
        </template>
      );
      await click(".fk-d-menu__trigger");
      await focus(".menu-action");

      const trigger = find(".fk-d-menu__trigger");
      const focusSnapshots = [];
      const recordFocus = () =>
        focusSnapshots.push({
          contentPresent: !!find(".fk-d-menu"),
          expanded: trigger.getAttribute("aria-expanded"),
        });
      trigger.addEventListener("focus", recordFocus);
      const runFrames = holdFrames(this.sandbox);
      const closing = api.close();

      try {
        await renderCloseUpdate();

        assert
          .dom(trigger)
          .hasAttribute(
            "aria-expanded",
            "false",
            "screen readers receive the collapsed state before the menu disappears"
          );
        assert
          .dom(".fk-d-menu")
          .exists(
            "the collapsed state has a frame to reach assistive technology before removal"
          );
        assert
          .dom(".menu-action")
          .isFocused(
            "focus stays in the menu until its collapsed state can be painted"
          );
        assert.deepEqual(
          focusSnapshots,
          [],
          "the trigger is not announced before the collapsed state can be painted"
        );
      } finally {
        runFrames();
        await closing;
        await settled();
        trigger.removeEventListener("focus", recordFocus);
      }

      assert.deepEqual(
        focusSnapshots,
        [{ contentPresent: false, expanded: "false" }],
        "returned focus announces a collapsed trigger only after its menu is gone"
      );
      assert
        .dom(".fk-d-menu")
        .doesNotExist("the menu finishes closing when animation frames resume");
      assert
        .dom(trigger)
        .isFocused(
          "keyboard users regain the trigger after the menu is removed"
        );
    });

    for (const suppressFirst of [true, false]) {
      test(`overlapping closes merge data and focus when focus is suppressed ${suppressFirst ? "first" : "last"}`, async function (assert) {
        let api;
        const register = (instance) => (api = instance);
        const closeData = [];
        const onClose = (data) => closeData.push(data);
        const firstData = { action: "first" };
        // An explicit null must replace the earlier data too.
        const lastData = suppressFirst ? { action: "last" } : null;

        await render(
          <template>
            <button class="elsewhere" type="button">Elsewhere</button>
            <DMenu
              @content="Options"
              @inline={{true}}
              @label="Options"
              @onClose={{onClose}}
              @onRegisterApi={{register}}
            />
          </template>
        );
        await click(".fk-d-menu__trigger");
        await focus(".elsewhere");

        const runFrames = holdFrames(this.sandbox);
        const firstClose = api.close({
          data: firstData,
          ...(suppressFirst ? { focusTrigger: false } : {}),
        });
        let lastClose;

        try {
          await renderCloseUpdate();
          lastClose = api.close({
            data: lastData,
            ...(!suppressFirst ? { focusTrigger: false } : {}),
          });
          await renderCloseUpdate();

          assert.deepEqual(
            closeData,
            [],
            "close callbacks do not run while users can still interact with the closing menu"
          );
          assert
            .dom(".elsewhere")
            .isFocused(
              "overlapping closes do not return focus before a painted collapse"
            );
        } finally {
          runFrames();
          await Promise.all([firstClose, lastClose]);
          await settled();
        }

        assert.deepEqual(
          closeData,
          [lastData],
          "one user dismissal runs the close callback once with the most recent action data"
        );
        assert
          .dom(".fk-d-menu__trigger")
          .isFocused(
            "either close can preserve the user's request to return to the trigger"
          );
      });
    }

    for (const alreadyClosing of [true, false]) {
      test(`a modifier ${alreadyClosing ? "joining" : "starting"} a close does not track menu state`, async function (assert) {
        let api;
        const register = (instance) => (api = instance);
        const showProbe = tracked(false);
        let runs = 0;
        let teardowns = 0;
        let modifierClose;
        const closeFromModifier = modifier(() => {
          runs++;
          // Count accidental reruns without starting another dismissal.
          if (runs === 1) {
            modifierClose = api.close({ focusTrigger: false });
          }
          return () => teardowns++;
        });

        await render(
          <template>
            <DMenu
              @content="Options"
              @inline={{true}}
              @label="Options"
              @onRegisterApi={{register}}
            />
            {{#if showProbe.value}}
              <div class="close-probe" {{closeFromModifier}}></div>
            {{/if}}
          </template>
        );
        await click(".fk-d-menu__trigger");

        const runFrames = holdFrames(this.sandbox);
        const firstClose = alreadyClosing
          ? api.close({ focusTrigger: false })
          : undefined;

        try {
          if (alreadyClosing) {
            await renderCloseUpdate();
          }
          showProbe.value = true;
          await renderCloseUpdate();

          assert.strictEqual(runs, 1, "the modifier has requested a close");
          assert.strictEqual(
            teardowns,
            0,
            "the modifier remains installed while the close is pending"
          );
          assert
            .dom(".fk-d-menu")
            .exists("the menu is still waiting for its collapse to paint");
          assert
            .dom(".fk-d-menu__trigger")
            .hasAttribute(
              "aria-expanded",
              "false",
              "the modifier has joined or started a pending dismissal"
            );
        } finally {
          runFrames();
          await Promise.all([firstClose, modifierClose]);
          await settled();
        }

        assert.dom(".fk-d-menu").doesNotExist("the close has finished");
        assert.strictEqual(
          runs,
          1,
          "finishing the close does not rerun the calling modifier"
        );
        assert.strictEqual(
          teardowns,
          0,
          "finishing the close does not tear down the calling modifier"
        );
      });
    }

    test("a closing menu keeps its width when its trigger resizes", async function (assert) {
      let api;
      const register = (instance) => (api = instance);

      await render(
        <template>
          <DMenu
            style="width: 300px;"
            @content="Options"
            @inline={{true}}
            @label="Options"
            @matchTriggerWidth={{true}}
            @onRegisterApi={{register}}
          />
        </template>
      );
      await click(".fk-d-menu__trigger");

      const menu = find(".fk-d-menu");
      api.close();
      await rerender();
      find(".fk-d-menu__trigger").style.width = "200px";
      await triggerEvent(window, "resize");

      assert.strictEqual(menu.style.width, "300px", "the menu keeps its width");
    });

    test("a group-closed menu reopened during its pending close announces expanded", async function (assert) {
      let first;
      let second;
      const registerFirst = (api) => (first = api);
      const registerSecond = (api) => (second = api);

      await render(
        <template>
          <DMenu
            @class="first"
            @content="First options"
            @groupIdentifier="options"
            @inline={{true}}
            @label="First"
            @onRegisterApi={{registerFirst}}
          />
          <DMenu
            @class="second"
            @content="Second options"
            @groupIdentifier="options"
            @inline={{true}}
            @label="Second"
            @onRegisterApi={{registerSecond}}
          />
        </template>
      );
      await click(".first.fk-d-menu__trigger");

      const runFrames = holdFrames(this.sandbox);
      const closing = first.close({ focusTrigger: false });

      try {
        await renderCloseUpdate();
        assert
          .dom(".first.fk-d-menu__trigger")
          .hasAttribute(
            "aria-expanded",
            "false",
            "the pending dismissal announces a collapsed trigger"
          );
        assert
          .dom(".fk-d-menu.first")
          .exists(
            "the first dismissal remains paintable while group actions occur"
          );

        await second.show();
        await rerender();
        assert
          .dom(".fk-d-menu.first")
          .doesNotExist("opening its group peer closes the first menu");
        assert
          .dom(".fk-d-menu.second")
          .exists("the group peer is open before the first menu is reopened");

        await first.show();
        await rerender();
        assert
          .dom(".fk-d-menu.first")
          .exists(
            "users can reopen the group-closed menu while its earlier close waits"
          );
        assert
          .dom(".first.fk-d-menu__trigger")
          .hasAttribute(
            "aria-expanded",
            "true",
            "the reopened menu is announced as expanded despite its earlier close"
          );
      } finally {
        runFrames();
        await closing;
        await settled();
      }
    });

    test("a reopened menu closes while its earlier onClose is pending", async function (assert) {
      let api;
      const register = (instance) => (api = instance);
      let finishFirstClose;
      const firstCallback = new Promise(
        (resolve) => (finishFirstClose = resolve)
      );
      const onClose = this.sandbox.stub();
      onClose.onFirstCall().returns(firstCallback);

      await render(
        <template>
          <DMenu
            @content="Options"
            @inline={{true}}
            @label="Options"
            @onClose={{onClose}}
            @onRegisterApi={{register}}
          />
        </template>
      );
      await click(".fk-d-menu__trigger");

      const firstClose = api.close();
      let secondClose;

      try {
        await settled();
        assert
          .dom(".fk-d-menu")
          .doesNotExist(
            "the first menu is removed before its callback finishes"
          );
        assert.strictEqual(
          onClose.callCount,
          1,
          "the first dismissal is waiting for its asynchronous close callback"
        );

        await api.show();
        await rerender();
        assert.dom(".fk-d-menu").exists("the menu can be reopened");

        secondClose = api.close();
        await settled();

        assert
          .dom(".fk-d-menu")
          .doesNotExist(
            "the reopened menu closes without waiting for the earlier callback"
          );
        assert
          .dom(".fk-d-menu__trigger")
          .hasAttribute(
            "aria-expanded",
            "false",
            "the second dismissal announces a collapsed trigger"
          );
        assert.strictEqual(
          onClose.callCount,
          2,
          "each dismissed opening receives its own close callback"
        );
      } finally {
        finishFirstClose();
        await Promise.all([firstClose, secondClose]);
        await settled();
      }
    });

    test("an earlier callback finishing preserves a newer dismissal's collapsed trigger", async function (assert) {
      let api;
      const register = (instance) => (api = instance);
      let finishFirstClose;
      const firstCallback = new Promise(
        (resolve) => (finishFirstClose = resolve)
      );
      const onClose = this.sandbox.stub();
      onClose.onFirstCall().returns(firstCallback);

      await render(
        <template>
          <DMenu
            @content="Options"
            @inline={{true}}
            @label="Options"
            @onClose={{onClose}}
            @onRegisterApi={{register}}
          />
        </template>
      );
      await click(".fk-d-menu__trigger");

      const firstClose = api.close();
      let secondClose;
      let runFrames;

      try {
        await settled();
        assert
          .dom(".fk-d-menu")
          .doesNotExist("the first dismissal removes its menu");
        assert.strictEqual(
          onClose.callCount,
          1,
          "the first callback is pending before the menu is reopened"
        );

        await api.show();
        await rerender();
        runFrames = holdFrames(this.sandbox);
        secondClose = api.close();
        await renderCloseUpdate();

        finishFirstClose();
        await firstClose;
        await renderCloseUpdate();

        assert
          .dom(".fk-d-menu")
          .exists(
            "the newer dismissal is still waiting for its paint boundary"
          );
        assert
          .dom(".fk-d-menu__trigger")
          .hasAttribute(
            "aria-expanded",
            "false",
            "finishing an older callback cannot announce a closing menu as expanded"
          );
      } finally {
        finishFirstClose();
        runFrames?.();
        await Promise.all([firstClose, secondClose]);
        await settled();
      }
    });

    test("closing an already closed menu does not collapse its next opening", async function (assert) {
      let api;
      const register = (instance) => (api = instance);

      await render(
        <template>
          <DMenu
            @content="Options"
            @inline={{true}}
            @label="Options"
            @onRegisterApi={{register}}
          />
        </template>
      );
      await click(".fk-d-menu__trigger");

      await api.close();
      await settled();

      assert
        .dom(".fk-d-menu")
        .doesNotExist("the next close starts from a closed menu");
      const runFrames = holdFrames(this.sandbox);
      const redundantClose = api.close({ focusTrigger: false });

      try {
        await api.show();
        await rerender();
        assert
          .dom(".fk-d-menu")
          .exists("a redundant dismissal does not block the next opening");
        assert
          .dom(".fk-d-menu__trigger")
          .hasAttribute(
            "aria-expanded",
            "true",
            "an open menu is not announced as collapsed by an earlier redundant close"
          );
      } finally {
        runFrames();
        await redundantClose;
        await settled();
      }

      assert
        .dom(".fk-d-menu")
        .exists("the reopened menu remains rendered after held frames settle");
      assert
        .dom(".fk-d-menu__trigger")
        .hasAttribute(
          "aria-expanded",
          "true",
          "the trigger remains expanded after the redundant close finishes"
        );
    });
  }
);
