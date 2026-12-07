import { tracked } from "@glimmer/tracking";
import { hash } from "@ember/helper";
import { on } from "@ember/modifier";
import { getOwner } from "@ember/owner";
import didInsert from "@ember/render-modifiers/modifiers/did-insert";
import {
  clearRender,
  click,
  find,
  render,
  settled,
  triggerEvent,
  triggerKeyEvent,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import DDefaultToast from "discourse/float-kit/components/d-default-toast";
import DTooltip from "discourse/float-kit/components/d-tooltip";
import DTooltips from "discourse/float-kit/components/d-tooltips";
import DTooltipInstance from "discourse/float-kit/lib/d-tooltip-instance";
import { forceMobile } from "discourse/lib/mobile";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

module("Integration | Component | FloatKit | DTooltip", function (hooks) {
  setupRenderingTest(hooks);

  async function hover() {
    await triggerEvent(".fk-d-tooltip__trigger", "pointermove");
  }

  async function leave() {
    await triggerEvent(".fk-d-tooltip__trigger", "pointerleave");
  }

  async function close() {
    await triggerKeyEvent(document.activeElement, "keydown", "Escape");
  }

  test("crossing the mobile breakpoint keeps the tooltip working", async function (assert) {
    const narrow = tracked(false);
    sinon
      .stub(getOwner(this).lookup("service:site"), "mobileView")
      .get(() => narrow.value);

    await render(
      <template><DTooltip @content="Tip" @inline={{true}} /></template>
    );

    narrow.value = true;
    await settled();
    narrow.value = false;
    await settled();

    await hover();
    assert
      .dom(".fk-d-tooltip__content")
      .hasText("Tip", "back on desktop, hovering still opens it");
  });

  test("@label", async function (assert) {
    await render(
      <template><DTooltip @inline={{true}} @label="label" /></template>
    );

    assert.dom(".fk-d-tooltip__label").hasText("label");
  });

  test("@icon", async function (assert) {
    await render(
      <template><DTooltip @icon="check" @inline={{true}} /></template>
    );

    assert.dom(".fk-d-tooltip__icon .d-icon-check").exists();
  });

  test("@content", async function (assert) {
    await render(
      <template>
        <DTooltip @content="content" @inline={{true}} @label="label" />
      </template>
    );
    await hover();

    assert.dom(".fk-d-tooltip__content").hasText("content");
  });

  test("@onRegisterApi", async function (assert) {
    this.api = null;
    this.onRegisterApi = (api) => (this.api = api);

    await render(
      <template>
        <DTooltip @inline={{true}} @onRegisterApi={{this.onRegisterApi}} />
      </template>
    );

    assert.true(this.api instanceof DTooltipInstance);
  });

  test("@onShow", async function (assert) {
    this.test = false;
    this.onShow = () => (this.test = true);

    await render(
      <template><DTooltip @inline={{true}} @onShow={{this.onShow}} /></template>
    );

    await hover();

    assert.true(this.test);
  });

  test("@onClose", async function (assert) {
    this.test = false;
    this.onClose = () => (this.test = true);

    await render(
      <template>
        <DTooltip @inline={{true}} @onClose={{this.onClose}} />
      </template>
    );
    await hover();
    await close();

    assert.true(this.test);
  });

  test("-expanded class", async function (assert) {
    await render(
      <template><DTooltip @inline={{true}} @label="label" /></template>
    );

    assert.dom(".fk-d-tooltip__trigger").doesNotHaveClass("-expanded");

    await hover();

    assert.dom(".fk-d-tooltip__trigger").hasClass("-expanded");
  });

  test("trigger role attribute", async function (assert) {
    await render(
      <template><DTooltip @inline={{true}} @label="label" /></template>
    );

    assert.dom(".fk-d-tooltip__trigger").hasAttribute("role", "button");
  });

  test("trigger id attribute", async function (assert) {
    await render(
      <template><DTooltip @inline={{true}} @label="label" /></template>
    );

    assert.dom(".fk-d-tooltip__trigger").hasAttribute("id");
  });

  test("@identifier", async function (assert) {
    await render(
      <template>
        <DTooltip @identifier="tip" @inline={{true}} @label="label" />
      </template>
    );

    assert.dom(".fk-d-tooltip__trigger").hasAttribute("data-identifier", "tip");

    await hover();

    assert.dom(".fk-d-tooltip__content").hasAttribute("data-identifier", "tip");
  });

  test("aria-expanded attribute", async function (assert) {
    await render(
      <template><DTooltip @inline={{true}} @label="label" /></template>
    );

    assert.dom(".fk-d-tooltip__trigger").hasAttribute("aria-expanded", "false");

    await hover();

    assert.dom(".fk-d-tooltip__trigger").hasAttribute("aria-expanded", "true");
  });

  test("<:trigger>", async function (assert) {
    await render(
      <template>
        <DTooltip @inline={{true}}><:trigger>label</:trigger></DTooltip>
      </template>
    );

    assert.dom(".fk-d-tooltip__trigger").hasText("label");
  });

  test("trigger expanded argument reflects the open state", async function (assert) {
    await render(
      <template>
        <DTooltip @inline={{true}}>
          <:trigger as |args|>
            <span class="expanded-flag">{{if
                args.expanded
                "open"
                "closed"
              }}</span>
          </:trigger>
          <:content>content</:content>
        </DTooltip>
      </template>
    );

    assert
      .dom(".expanded-flag")
      .hasText("closed", "expanded is false when closed");

    await hover();

    assert
      .dom(".expanded-flag")
      .hasText("open", "expanded flips to true on open");
  });

  test("<:content>", async function (assert) {
    await render(
      <template>
        <DTooltip @inline={{true}}><:content>content</:content></DTooltip>
      </template>
    );

    await hover();

    assert.dom(".fk-d-tooltip__content").hasText("content");
  });

  test("content role attribute", async function (assert) {
    await render(
      <template><DTooltip @inline={{true}} @label="label" /></template>
    );

    await hover();

    assert.dom(".fk-d-tooltip__content").hasAttribute("role", "tooltip");
  });

  test("@component", async function (assert) {
    this.component = DDefaultToast;

    await render(
      <template>
        <DTooltip
          @component={{this.component}}
          @data={{hash message="content"}}
          @inline={{true}}
          @label="test"
        />
      </template>
    );

    await hover();

    assert.dom(".fk-d-tooltip__content").containsText("content");

    await click(".fk-d-tooltip__content .btn");

    assert.dom(".fk-d-tooltip__content").doesNotExist();
  });

  test("content aria-labelledby attribute", async function (assert) {
    await render(
      <template><DTooltip @inline={{true}} @label="label" /></template>
    );

    await hover();

    assert.strictEqual(
      document.querySelector(".fk-d-tooltip__trigger").id,
      document
        .querySelector(".fk-d-tooltip__content")
        .getAttribute("aria-labelledby")
    );
  });

  test("@closeOnEscape", async function (assert) {
    await render(
      <template>
        <DTooltip @closeOnEscape={{true}} @inline={{true}} @label="label" />
      </template>
    );
    await hover();
    await close();

    assert.dom(".fk-d-tooltip__content").doesNotExist();

    await render(
      <template>
        <DTooltip @closeOnEscape={{false}} @inline={{true}} @label="label" />
      </template>
    );
    await hover();
    await close();

    assert.dom(".fk-d-tooltip__content").exists();
  });

  test("@closeOnClickOutside", async function (assert) {
    await render(
      <template>
        <span class="test">test</span><DTooltip
          @closeOnClickOutside={{true}}
          @inline={{true}}
          @label="label"
        />
      </template>
    );
    await hover();
    await triggerEvent(".test", "pointerdown");

    assert.dom(".fk-d-tooltip__content").doesNotExist();

    await render(
      <template>
        <span class="test">test</span><DTooltip
          @closeOnClickOutside={{false}}
          @inline={{true}}
          @label="label"
        />
      </template>
    );
    await hover();
    await triggerEvent(".test", "pointerdown");

    assert.dom(".fk-d-tooltip__content").exists();
  });

  test("@maxWidth", async function (assert) {
    await render(
      <template>
        <DTooltip @inline={{true}} @label="label" @maxWidth={{20}} />
      </template>
    );
    await hover();

    assert.dom(".fk-d-tooltip__content").hasStyle({ maxWidth: "20px" });

    await close();

    await render(
      <template>
        <DTooltip @inline={{true}} @label="label" @maxWidth={{100000}} />
      </template>
    );
    await hover();

    // 20 is the default left + right `getPadding` inset the clamp reserves
    assert
      .dom(".fk-d-tooltip__content")
      .hasStyle(
        { maxWidth: `${window.innerWidth - 20}px` },
        "a numeric cap is clamped to the width the viewport leaves"
      );
  });

  test("a keyword @maxWidth is applied verbatim", async function (assert) {
    await render(
      <template>
        <DTooltip @inline={{true}} @label="label" @maxWidth="unset" />
      </template>
    );
    await hover();

    // asserting the declaration rather than the computed value: wrapping a keyword in `min()`
    // is invalid CSS, and the browser drops such a declaration to the same computed `none`
    assert
      .dom(".fk-d-tooltip__content")
      .hasAttribute("style", /max-width: unset;/);
  });

  test("content taller than the cap scrolls inside the tooltip", async function (assert) {
    await render(
      <template>
        <DTooltip @inline={{true}} @label="label">
          <div>
            <div class="first-line">first line</div>
            <div style="height: 4000px"></div>
            <div class="last-line">last line</div>
          </div>
        </DTooltip>
      </template>
    );
    await hover();

    const content = find(".fk-d-tooltip__inner-content");
    const scrollport = content.getBoundingClientRect();

    assert.true(
      content.clientHeight <= Math.ceil(window.innerHeight * 0.6),
      "the content is capped to a fraction of the viewport"
    );
    assert.true(
      content.scrollHeight > content.clientHeight,
      "the overflowing content is scrollable rather than clipped"
    );
    assert.true(
      find(".first-line").getBoundingClientRect().top >= scrollport.top,
      "the top of the content is reachable rather than centred out of view"
    );

    content.scrollTop = content.scrollHeight;

    assert.true(
      find(".last-line").getBoundingClientRect().bottom <=
        scrollport.bottom + 1,
      "the bottom of the content is reachable"
    );
  });

  test("applies position", async function (assert) {
    await render(
      <template><DTooltip @inline={{true}} @label="label" /></template>
    );
    await hover();

    assert.dom(".fk-d-tooltip__content").hasAttribute("style", /left: /);
    assert.dom(".fk-d-tooltip__content").hasAttribute("style", /top: /);
  });

  test("a tooltip can be closed by identifier", async function (assert) {
    await render(
      <template>
        <DTooltip
          @identifier="test"
          @inline={{true}}
          @label="label"
        >test</DTooltip>
      </template>
    );
    await hover();

    await getOwner(this).lookup("service:tooltip").close("test");

    assert.dom(".fk-d-tooltip__content.test-content").doesNotExist();
  });

  test("a tooltip is triggered/untriggered by click on mobile", async function (assert) {
    forceMobile();

    await render(
      <template><DTooltip @inline={{true}} @label="label" /></template>
    );
    await click(".fk-d-tooltip__trigger");

    assert.dom(".fk-d-tooltip__content").exists();

    await click(".fk-d-tooltip__trigger");

    assert.dom(".fk-d-tooltip__content").doesNotExist();
  });

  test("a tooltip is triggered/untriggered by click on desktop", async function (assert) {
    await render(
      <template><DTooltip @inline={{true}} @label="label" /></template>
    );
    await click(".fk-d-tooltip__trigger");

    assert.dom(".fk-d-tooltip__content").exists();

    await click(".fk-d-tooltip__trigger");

    assert.dom(".fk-d-tooltip__content").doesNotExist();
  });

  test("a tooltip is triggered/untriggered by hover on desktop", async function (assert) {
    await render(
      <template><DTooltip @inline={{true}} @label="label" /></template>
    );

    await hover();

    assert.dom(".fk-d-tooltip__content").exists();

    await leave();

    assert.dom(".fk-d-tooltip__content").doesNotExist();
  });

  test("traps pointerdown, mousedown, and touchend inside the tooltip body", async function (assert) {
    const received = { pointerdown: 0, mousedown: 0, touchend: 0 };
    const listeners = {};
    for (const name of Object.keys(received)) {
      listeners[name] = () => received[name]++;
      document.addEventListener(name, listeners[name]);
    }

    let innerClicked = false;
    const handleInnerClick = () => (innerClicked = true);

    try {
      await render(
        <template>
          <DTooltip @inline={{true}} @label="trigger">
            <:content>
              <button
                class="inner-link"
                type="button"
                {{on "click" handleInnerClick}}
              >link</button>
            </:content>
          </DTooltip>
        </template>
      );

      await hover();

      await triggerEvent(".inner-link", "pointerdown");
      await triggerEvent(".inner-link", "mousedown");
      await triggerEvent(".inner-link", "touchend");

      assert.strictEqual(
        received.pointerdown,
        0,
        "pointerdown does not bubble out of the tooltip body"
      );
      assert.strictEqual(
        received.mousedown,
        0,
        "mousedown does not bubble out of the tooltip body"
      );
      assert.strictEqual(
        received.touchend,
        0,
        "touchend does not bubble out of the tooltip body"
      );

      await click(".inner-link");
      assert.true(innerClicked, "the inner control still receives its click");
    } finally {
      for (const name of Object.keys(received)) {
        document.removeEventListener(name, listeners[name]);
      }
    }
  });

  test("@hoverGracePeriod keeps the tooltip open while the pointer crosses to the content", async function (assert) {
    await render(
      <template>
        <DTooltip
          @hoverGracePeriod={{150}}
          @inline={{true}}
          @label="label"
        ><:content>content</:content></DTooltip>
      </template>
    );

    await hover();
    assert.dom(".fk-d-tooltip__content").exists();

    const trigger = document.querySelector(".fk-d-tooltip__trigger");
    const content = document.querySelector(".fk-d-tooltip__content");
    // The two events must dispatch synchronously so the close timer
    // started by pointerleave can be cancelled by pointerenter on the
    // content before settled() advances the runloop.
    trigger.dispatchEvent(new PointerEvent("pointerleave"));
    content.dispatchEvent(new PointerEvent("pointerenter"));
    await settled();

    assert.dom(".fk-d-tooltip__content").exists();
  });

  test("@hoverGracePeriod closes after the grace period when the pointer leaves entirely", async function (assert) {
    await render(
      <template>
        <DTooltip @hoverGracePeriod={{150}} @inline={{true}} @label="label" />
      </template>
    );

    await hover();
    await leave();

    assert.dom(".fk-d-tooltip__content").doesNotExist();
  });

  test("@hoverGracePeriod cancels the pending close when re-entering the trigger", async function (assert) {
    await render(
      <template>
        <DTooltip
          @hoverGracePeriod={{150}}
          @inline={{true}}
          @label="label"
        ><:content>content</:content></DTooltip>
      </template>
    );

    await hover();

    const trigger = document.querySelector(".fk-d-tooltip__trigger");
    trigger.dispatchEvent(new PointerEvent("pointerleave"));
    trigger.dispatchEvent(new PointerEvent("pointerenter"));
    await settled();

    assert.dom(".fk-d-tooltip__content").exists();
  });

  test("@hoverGracePeriod closes after the grace period when the pointer leaves the content", async function (assert) {
    await render(
      <template>
        <DTooltip
          @hoverGracePeriod={{150}}
          @inline={{true}}
          @label="label"
        ><:content>content</:content></DTooltip>
      </template>
    );

    await hover();
    await triggerEvent(".fk-d-tooltip__content", "pointerleave");

    assert.dom(".fk-d-tooltip__content").doesNotExist();
  });

  test("@hoverGracePeriod keeps the tooltip open while focus is inside the content", async function (assert) {
    await render(
      <template>
        <DTooltip @hoverGracePeriod={{150}} @inline={{true}} @label="label">
          <:content>
            <button class="focusable" type="button">click</button>
          </:content>
        </DTooltip>
      </template>
    );

    await hover();
    await triggerEvent(".focusable", "focusin");
    await triggerEvent(".fk-d-tooltip__trigger", "pointerleave");

    assert
      .dom(".fk-d-tooltip__content")
      .exists("stays open while focus is inside");

    await triggerEvent(".focusable", "focusout");

    assert
      .dom(".fk-d-tooltip__content")
      .doesNotExist("closes after focus leaves and grace elapses");
  });

  test("@hoverGracePeriod releases its focus lock when the tooltip closes", async function (assert) {
    this.api = null;
    this.onRegisterApi = (api) => (this.api = api);

    await render(
      <template>
        <DTooltip
          @hoverGracePeriod={{10}}
          @inline={{true}}
          @label="label"
          @onRegisterApi={{this.onRegisterApi}}
        >
          <:content>
            <button class="focusable" type="button">click</button>
          </:content>
        </DTooltip>
      </template>
    );

    await hover();
    await triggerEvent(".focusable", "focusin");
    await this.api.close();

    await hover();
    await leave();

    assert
      .dom(".fk-d-tooltip__content")
      .doesNotExist("a reopened tooltip can close after its trigger is left");
  });

  test("default hoverGracePeriod (0) keeps immediate close behavior", async function (assert) {
    await render(
      <template><DTooltip @inline={{true}} @label="label" /></template>
    );
    await hover();
    assert.dom(".fk-d-tooltip__content").exists();
    await leave();
    assert.dom(".fk-d-tooltip__content").doesNotExist();
  });

  test("@portalOutletElement", async function (assert) {
    const portalOutletElement = tracked(null);
    const setPortalOutletElement = (element) => {
      portalOutletElement.value = element;
    };

    await render(
      <template>
        <div
          id="custom-tooltip-portal"
          {{didInsert setPortalOutletElement}}
        ></div>
        {{#if portalOutletElement.value}}
          <DTooltip
            @content="content"
            @inline={{false}}
            @label="label"
            @portalOutletElement={{portalOutletElement.value}}
          />
        {{/if}}
      </template>
    );

    await click(".fk-d-tooltip__trigger");

    assert
      .dom("#custom-tooltip-portal .fk-d-tooltip__content")
      .exists("tooltip renders in custom portal outlet");
  });

  // A service tooltip can be re-anchored while open by assigning a new trigger; the
  // host must keep rendering the same float rather than tearing it down and mounting
  // a fresh one, or the move replays the open animation and drops any transition.
  test("re-anchoring a service tooltip keeps its element", async function (assert) {
    await render(
      <template>
        <DTooltips />
        <span id="first">first</span>
        <span id="second">second</span>
      </template>
    );
    const tooltip = getOwner(this).lookup("service:tooltip");

    const instance = await tooltip.show(document.querySelector("#first"), {
      content: "moving",
    });
    const before = document.querySelector(".fk-d-tooltip__content");
    assert.dom(before).exists();

    instance.trigger = document.querySelector("#second");
    await settled();

    assert.strictEqual(
      document.querySelector(".fk-d-tooltip__content"),
      before,
      "the float element survives the move"
    );
  });

  test("re-anchoring a service tooltip releases Escape on teardown", async function (assert) {
    let receivedEscape = false;
    const receiveKey = () => (receivedEscape = true);
    await render(
      <template>
        <DTooltips />
        <span id="first">first</span>
        <span id="second">second</span>
      </template>
    );
    const tooltip = this.owner.lookup("service:tooltip");
    const instance = await tooltip.show(find("#first"), { content: "first" });
    instance.trigger = find("#second");
    instance.options = { ...instance.options, content: "second" };
    await settled();
    assert.dom(".fk-d-tooltip__content").hasText("second", "content updates");

    await clearRender();
    await render(<template><input {{on "keydown" receiveKey}} /></template>);
    await triggerKeyEvent("input", "keydown", "Escape");
    assert.true(
      receivedEscape,
      "the removed tooltip no longer consumes Escape"
    );
  });

  test("a service tooltip can toggle Escape dismissal while open", async function (assert) {
    let receivedKeys = 0;
    const receiveKey = () => receivedKeys++;
    await render(
      <template>
        <DTooltips />
        <input {{on "keydown" receiveKey}} />
      </template>
    );
    const tooltip = this.owner.lookup("service:tooltip");
    const instance = await tooltip.show(find("input"), {
      content: "content",
      closeOnEscape: false,
    });

    await triggerKeyEvent("input", "keydown", "Escape");
    assert.strictEqual(
      receivedKeys,
      1,
      "Escape reaches the input when disabled"
    );
    assert.dom(".fk-d-tooltip__content").exists("the tooltip remains open");

    instance.options = { ...instance.options, closeOnEscape: true };
    await settled();
    await triggerKeyEvent("input", "keydown", "Enter");
    assert.strictEqual(receivedKeys, 2, "other keys still reach the input");
    instance.options = { ...instance.options, closeOnEscape: false };
    await settled();
    await triggerKeyEvent("input", "keydown", "Escape");
    assert.strictEqual(
      receivedKeys,
      3,
      "disabling removes the active listener"
    );
    assert.dom(".fk-d-tooltip__content").exists("disabling does not close it");

    instance.options = { ...instance.options, closeOnEscape: true };
    await settled();
    await triggerKeyEvent("input", "keydown", "Escape");
    assert
      .dom(".fk-d-tooltip__content")
      .doesNotExist("Escape closes it once enabled");
    assert.strictEqual(receivedKeys, 3, "the dismissing Escape is consumed");
    await triggerKeyEvent("input", "keydown", "Escape");
    assert.strictEqual(receivedKeys, 4, "closing releases Escape to the input");
  });

  test("closing an unregistered tooltip does not probe the registry", async function (assert) {
    const tooltip = getOwner(this).lookup("service:tooltip");
    const instance = new DTooltipInstance(getOwner(this));
    let probes = 0;

    // A tracked set strongly retains any absent key passed to `has()`, and
    // nothing else exposes that retention, so the probe itself is asserted.
    tooltip.registeredTooltips = new Proxy(tooltip.registeredTooltips, {
      get(target, prop, receiver) {
        if (prop === "has") {
          probes++;
        }
        return Reflect.get(target, prop, receiver);
      },
    });

    await tooltip.close(instance);

    assert.strictEqual(
      probes,
      0,
      "the registry is not probed for an absent tooltip"
    );
  });
});
