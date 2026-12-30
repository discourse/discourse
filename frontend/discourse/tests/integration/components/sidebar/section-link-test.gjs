import { tracked } from "@glimmer/tracking";
import {
  click,
  find,
  render,
  rerender,
  settled,
  triggerEvent,
  waitUntil,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import Section from "discourse/components/sidebar/section";
import SectionLink from "discourse/components/sidebar/section-link";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

module("Integration | Component | Sidebar | SectionLink", function (hooks) {
  setupRenderingTest(hooks);

  function setTouch(owner, value) {
    sinon.stub(owner.lookup("service:capabilities"), "touch").get(() => value);
  }

  test("default class attribute for link", async function (assert) {
    const template = <template>
      <SectionLink @linkName="Test Meta" @route="discovery.latest" />
    </template>;

    await render(template);

    assert
      .dom("a")
      .hasAttribute(
        "class",
        "ember-view sidebar-section-link sidebar-row",
        "has the right class attribute for the link"
      );
  });

  test("custom class attribute for link", async function (assert) {
    const template = <template>
      <SectionLink
        @linkClass="123 abc"
        @linkName="Test Meta"
        @route="discovery.latest"
      />
    </template>;

    await render(template);

    assert
      .dom("a")
      .hasAttribute(
        "class",
        "ember-view sidebar-section-link sidebar-row 123 abc",
        "has the right class attribute for the link"
      );
  });

  test("a clipped label reveals updated text while its link keeps keyboard focus", async function (assert) {
    const title = tracked("Brief");
    await render(
      <template>
        <div style="width: 160px">
          <SectionLink
            @badgeText="2"
            @content={{title.value}}
            @hoverType="icon"
            @hoverValue="ellipsis-vertical"
            @route="discovery.latest"
          />
        </div>
      </template>
    );

    const link = find(".sidebar-section-link");
    const label = find(".sidebar-section-link-content-text");
    assert
      .dom(label)
      .doesNotHaveAttribute("data-d-scroll-overflow", "short text fits");
    assert.strictEqual(label.tabIndex, -1, "the text is outside the tab order");

    const rowHeight = link.offsetHeight;
    link.focus({ focusVisible: true });
    title.value = "Updated conversation title";
    await rerender();
    const reducedMotion = window.matchMedia(
      "(prefers-reduced-motion: reduce)"
    ).matches;
    const forcedColors = window.matchMedia("(forced-colors: active)").matches;
    const scrolls = !forcedColors && !reducedMotion;
    if (scrolls) {
      await waitUntil(() => label.hasAttribute("data-d-scroll-at-end"), {
        timeout: 5000,
      });
    }
    assert.true(
      label.scrollWidth > label.clientWidth,
      "the long name is clipped"
    );
    assert.strictEqual(link.offsetHeight, rowHeight, "the row stays one line");
    assert.strictEqual(
      getComputedStyle(label).textOverflow,
      forcedColors ? "ellipsis" : "clip"
    );
    assert.strictEqual(label.scrollLeft !== 0, scrolls);
    assert.dom(link).isFocused("the link stays focused during the reveal");
    assert
      .dom(".sidebar-section-link-content-badge")
      .hasText("2", "the badge stays outside the scrolling label");

    link.blur();
    assert.strictEqual(label.scrollLeft, 0, "leaving restores the start");
  });

  test("target attribute for link", async function (assert) {
    const template = <template>
      <SectionLink @href="https://discourse.org" @linkName="test" />
    </template>;
    await render(template);

    assert.dom("a").hasAttribute("target", "_self");
  });

  test("target attribute for link when user set external links in new tab", async function (assert) {
    this.currentUser.user_option.external_links_in_new_tab = true;
    const template = <template>
      <SectionLink @href="https://discourse.org" @linkName="test" />
    </template>;
    await render(template);

    assert.dom("a").hasAttribute("target", "_blank");
  });

  test("right-click follows the current hover action on a sidebar link", async function (assert) {
    setTouch(this.owner, false);
    const type = tracked("menu");
    const openMenu = (_event, onClose) => {
      assert.step("menu");
      onClose();
    };
    await render(
      <template>
        <SectionLink
          @hoverAction={{openMenu}}
          @hoverType={{type.value}}
          @hoverValue="gear"
          @linkName="test"
          @route="discovery.latest"
        />
      </template>
    );

    const rightClick = () =>
      find(".sidebar-section-link-content-text").dispatchEvent(
        new MouseEvent("contextmenu", { bubbles: true, cancelable: true })
      );

    assert
      .dom(".sidebar-section-hover-button .d-icon-gear")
      .exists("the menu uses its configured icon");
    assert.false(rightClick(), "the menu replaces the native menu");
    type.value = "icon";
    await rerender();
    assert.true(rightClick(), "a different hover action keeps the native menu");
    assert.verifySteps(["menu"], "only the menu action ran");
  });

  test("a hover callback controls the click event", async function (assert) {
    setTouch(this.owner, false);
    const hoverAction = (event, onClose) => {
      assert.false(
        event.defaultPrevented,
        "the callback receives an uncanceled click"
      );
      assert.false(event.cancelBubble, "the callback controls propagation");
      event.preventDefault();
      onClose();
    };

    await render(
      <template>
        <SectionLink
          @hoverAction={{hoverAction}}
          @hoverType="icon"
          @hoverValue="ellipsis-vertical"
          @href="/latest"
        />
      </template>
    );
    await triggerEvent(".sidebar-section-link", "contextmenu");
    await click(".sidebar-section-hover-button");
  });

  test("hover action is rendered on non-touch devices", async function (assert) {
    setTouch(this.owner, false);

    const template = <template>
      <SectionLink
        @hoverType="icon"
        @hoverValue="ellipsis-vertical"
        @linkName="test"
        @route="discovery.latest"
      />
    </template>;

    await render(template);

    assert.dom(".sidebar-section-hover-button").exists();

    await triggerEvent(".sidebar-section-link-wrapper", "mouseenter");

    assert.dom(".sidebar-section-link-wrapper").hasClass("--hovering");
  });

  test("a touch hold opens the sidebar link menu and consumes its release", async function (assert) {
    setTouch(this.owner, true);
    const openMenu = sinon.spy();

    await render(
      <template>
        <SectionLink
          @hoverAction={{openMenu}}
          @hoverType="menu"
          @hoverValue="gear"
          @route="discovery.latest"
        />
      </template>
    );

    const link = find(".sidebar-section-link");
    function dispatch(type, x = 0) {
      const event = new Event(type, { bubbles: true, cancelable: true });
      event.touches = [{ clientX: x, clientY: 0 }];
      return link.dispatchEvent(event);
    }

    dispatch("touchstart");
    assert.true(dispatch("touchend"), "ordinary taps can follow the link");
    dispatch("touchstart");
    dispatch("touchmove", 30);
    await settled();
    assert.true(
      openMenu.notCalled,
      "tapping and scrolling leave the menu closed"
    );

    dispatch("touchstart");
    dispatch("touchmove", 2);
    assert.false(
      dispatch("contextmenu"),
      "the browser link menu is suppressed"
    );
    await settled();
    assert.false(
      dispatch("contextmenu"),
      "the native menu stays suppressed after the hold fires"
    );
    assert.true(
      openMenu.calledOnce,
      "the hold and native contextmenu open the menu once"
    );
    assert.false(dispatch("touchend"), "releasing cannot activate the link");
    assert.true(openMenu.calledOnce, "release does not reopen the menu");
    assert.false(
      dispatch("contextmenu"),
      "a subsequent right-click opens the row menu"
    );
    assert.true(
      openMenu.calledTwice,
      "the independent right-click opens it once"
    );
  });

  test("a fired touch hold keeps the rest of the touch off what opened under it", async function (assert) {
    setTouch(this.owner, true);
    sinon
      .stub(this.owner.lookup("service:capabilities"), "isiOSPWA")
      .value(true);
    const openMenu = sinon.spy();
    const parentTouchMove = sinon.spy();
    const menuItemClick = sinon.spy();

    await render(
      <template>
        <div class="parent" {{on "touchmove" parentTouchMove}}>
          <SectionLink
            @hoverAction={{openMenu}}
            @hoverType="menu"
            @hoverValue="gear"
            @route="discovery.latest"
          />
        </div>
        <button class="menu-item" type="button" {{on "click" menuItemClick}}>
          item
        </button>
      </template>
    );

    const link = find(".sidebar-section-link");
    function dispatch(type, x = 0) {
      const event = new Event(type, { bubbles: true, cancelable: true });
      event.touches = [{ clientX: x, clientY: 0 }];
      return link.dispatchEvent(event);
    }

    dispatch("touchstart");
    await settled();

    dispatch("touchmove", 40);
    assert.true(parentTouchMove.notCalled, "ancestors don't see the drag");

    dispatch("touchend");

    find(".menu-item").click();
    assert.true(menuItemClick.notCalled, "the release's click is swallowed");

    find(".menu-item").click();
    assert.true(menuItemClick.calledOnce, "the next click goes through");
  });

  test("hover action is not rendered on touch devices with a narrow viewport", async function (assert) {
    setTouch(this.owner, true);
    sinon
      .stub(this.owner.lookup("service:capabilities"), "viewport")
      .value({ sm: false });

    const openMenu = () => assert.step("menu");
    const template = <template>
      <SectionLink
        @hoverAction={{openMenu}}
        @hoverType="menu"
        @hoverValue="ellipsis-vertical"
        @linkName="test"
        @route="discovery.latest"
      />
    </template>;

    await render(template);

    assert
      .dom(".sidebar-section-hover-button")
      .doesNotExist("does not clutter the narrow layout with a button");
    await triggerEvent(".sidebar-section-link", "contextmenu");
    assert.verifySteps(
      ["menu"],
      "the hidden action is available by right-click"
    );
  });

  test("hover action is rendered on touch devices with a wide viewport, without the hovering state", async function (assert) {
    setTouch(this.owner, true);

    const template = <template>
      <SectionLink
        @hoverType="icon"
        @hoverValue="ellipsis-vertical"
        @linkName="test"
        @route="discovery.latest"
      />
    </template>;

    await render(template);

    assert
      .dom(".sidebar-section-hover-button")
      .exists("the button is rendered without needing hover");

    await triggerEvent(".sidebar-section-link-wrapper", "mouseenter");

    assert
      .dom(".sidebar-section-link-wrapper")
      .doesNotHaveClass("--hovering", "emulated hover does not set the state");
  });

  test("the homepage preserves sidebar scrolling when active links render or reactivate", async function (assert) {
    sinon
      .stub(this.owner.lookup("service:router"), "currentURL")
      .get(() => "/");
    const active = tracked(true);

    await render(
      <template>
        <div
          class="sidebar-sections"
          style="height: 200px; overflow-y: auto; display: block"
        >
          <div style="height: 600px"></div>
          <SectionLink
            @href="/categories"
            @linkName="homepage"
            @scrollIntoView={{active.value}}
          />
          <div style="height: 600px"></div>
        </div>
      </template>
    );

    const scroller = find(".sidebar-sections");
    assert.strictEqual(scroller.scrollTop, 0, "a fresh load stays at the top");

    active.value = false;
    await rerender();
    scroller.scrollTop = 100;
    active.value = true;
    await rerender();

    assert.strictEqual(
      scroller.scrollTop,
      100,
      "reactivation preserves the existing scroll position"
    );
  });

  test("returning home reveals an active link above the visible area", async function (assert) {
    const currentURL = tracked("/categories");
    sinon
      .stub(this.owner.lookup("service:router"), "currentURL")
      .get(() => currentURL.value);

    await render(
      <template>
        <div
          class="sidebar-sections"
          style="height: 200px; overflow-y: auto; display: block"
        >
          <SectionLink
            @currentWhen={{true}}
            @href="/categories"
            @linkName="homepage"
            @scrollIntoView={{true}}
          />
          <div style="height: 1200px"></div>
        </div>
      </template>
    );

    const scroller = find(".sidebar-sections");
    scroller.scrollTop = 500;
    currentURL.value = "/";
    await rerender();

    assert.dom("a.active").exists("the homepage link stays highlighted");
    assert.true(scroller.scrollTop < 500, "returning home scrolls upward");
    assert.true(
      find(".sidebar-section-link-wrapper").getBoundingClientRect().top >=
        scroller.getBoundingClientRect().top - 1,
      "the active link is visible below the top edge"
    );

    scroller.scrollTop = 100;
    await rerender();

    assert.strictEqual(
      scroller.scrollTop,
      100,
      "manual scrolling is preserved"
    );
  });

  test("leaving the homepage reveals a link that stays active", async function (assert) {
    const currentURL = tracked("/");
    sinon
      .stub(this.owner.lookup("service:router"), "currentURL")
      .get(() => currentURL.value);

    await render(
      <template>
        <div
          class="sidebar-sections"
          style="height: 200px; overflow-y: auto; display: block"
        >
          <div style="height: 600px"></div>
          <SectionLink
            @currentWhen={{true}}
            @href="/categories"
            @linkName="homepage"
            @scrollIntoView={{true}}
          />
          <div style="height: 600px"></div>
        </div>
      </template>
    );

    const scroller = find(".sidebar-sections");
    assert.dom("a.active").exists("the homepage link is active");
    assert.strictEqual(scroller.scrollTop, 0, "home stays at the top");

    currentURL.value = "/categories";
    await rerender();

    assert.dom("a.active").exists("the same link remains active");
    assert.true(scroller.scrollTop > 0, "leaving home reveals the active link");

    currentURL.value = "/";
    await rerender();
    scroller.scrollTop = 100;
    await rerender();

    assert.strictEqual(scroller.scrollTop, 100, "home allows manual scrolling");

    currentURL.value = "/categories";
    await rerender();

    assert.true(
      scroller.scrollTop > 100,
      "leaving home reveals the link again"
    );
  });

  test("scrollIntoView keeps the link clear of what covers the end of the list", async function (assert) {
    await render(
      <template>
        <div
          class="scroller"
          style="position: relative; height: 100px; overflow-y: auto; scroll-padding-bottom: 40px"
        >
          <div style="height: 65px"></div>
          <SectionLink
            style="display: block; height: 30px"
            @href="/test"
            @linkName="test"
            @scrollIntoView={{true}}
          />
          <div style="height: 200px"></div>
        </div>
      </template>
    );

    assert.true(find(".scroller").scrollTop > 0);
  });

  test("scrollIntoView measures against the scrolling ancestor, not the window", async function (assert) {
    // A scroller shorter than the window, with the link pushed below its
    // visible area but still well inside the viewport.
    await render(
      <template>
        <div
          class="test-scroller"
          style="height: 300px; overflow-y: auto; position: relative"
        >
          <div style="height: 600px"></div>
          <SectionLink
            @linkName="target"
            @route="discovery.latest"
            @scrollIntoView={{true}}
          />
          {{! trailing content, so centring the row is actually reachable }}
          <div style="height: 600px"></div>
        </div>
      </template>
    );

    const scroller = document.querySelector(".test-scroller");
    const link = document.querySelector("[data-list-item-name='target']");

    assert.true(
      link.getBoundingClientRect().top < window.innerHeight,
      "precondition: the link is inside the viewport"
    );
    assert.true(
      scroller.scrollTop > 0,
      "the scroller was scrolled to bring the link into its own view"
    );

    const linkRect = link.getBoundingClientRect();
    const scrollerRect = scroller.getBoundingClientRect();

    assert.true(
      linkRect.top >= scrollerRect.top - 1,
      "the link's top is inside the scroller"
    );
    assert.true(
      linkRect.bottom <= scrollerRect.bottom + 1,
      "the link's bottom is inside the scroller"
    );

    // centring would have scrolled roughly half a container further; the row is
    // revealed near the edge instead, offset by its scroll-margin
    const centeredScrollTop =
      link.offsetTop - (scroller.clientHeight - link.offsetHeight) / 2;

    assert.true(
      scroller.scrollTop < centeredScrollTop,
      "the scroller moved less than centring the row would have"
    );
  });

  test("scrollIntoView accounts for an outer scroller too", async function (assert) {
    // Visible inside its nearest scroller, but clipped by the one outside it.
    await render(
      <template>
        <div
          class="test-outer"
          style="height: 100px; overflow-y: auto; position: relative"
        >
          <div style="height: 400px"></div>
          <div
            class="test-inner"
            style="height: 60px; overflow-y: auto; position: relative"
          >
            <SectionLink
              @linkName="target"
              @route="discovery.latest"
              @scrollIntoView={{true}}
            />
            {{! makes the inner scroller genuinely overflow }}
            <div style="height: 300px"></div>
          </div>
          <div style="height: 400px"></div>
        </div>
      </template>
    );

    const outer = document.querySelector(".test-outer");
    const link = document.querySelector("[data-list-item-name='target']");
    const linkRect = link.getBoundingClientRect();
    const outerRect = outer.getBoundingClientRect();

    assert.true(outer.scrollTop > 0, "the outer scroller moved");
    assert.true(
      linkRect.top >= outerRect.top - 1,
      "the link's top is inside the outer scroller"
    );
    assert.true(
      linkRect.bottom <= outerRect.bottom + 1,
      "the link's bottom is inside the outer scroller"
    );
  });

  test("scrollIntoView leaves an already visible link alone", async function (assert) {
    await render(
      <template>
        <div
          class="test-scroller"
          style="height: 300px; overflow-y: auto; position: relative"
        >
          <SectionLink
            @linkName="target"
            @route="discovery.latest"
            @scrollIntoView={{true}}
          />
          <div style="height: 400px"></div>
        </div>
      </template>
    );

    assert.strictEqual(
      document.querySelector(".test-scroller").scrollTop,
      0,
      "no scrolling happens when the link is already fully in view"
    );
  });
  test("moving an active destination between sections preserves the current scroll position", async function (assert) {
    const moved = tracked(false);

    await render(
      <template>
        <div
          class="sidebar-sections"
          style="height: 200px; overflow-y: auto; display: block"
        >
          <ul style="height: 600px; margin: 0">
            {{#unless moved.value}}
              <SectionLink
                @href="/latest"
                @linkName="original"
                @scrollIntoView={{true}}
              />
            {{/unless}}
          </ul>
          <ul style="height: 600px; margin: 0">
            {{#if moved.value}}
              <SectionLink
                @href="/latest"
                @linkName="moved"
                @scrollIntoView={{true}}
              />
            {{/if}}
          </ul>
        </div>
      </template>
    );
    const scroller = find(".sidebar-sections");
    scroller.scrollTop = 100;

    moved.value = true;
    await rerender();

    assert
      .dom('[data-list-item-name="moved"]')
      .exists("the destination moved into the other section");
    assert.strictEqual(
      scroller.scrollTop,
      100,
      "reinsertion does not reveal the moved link"
    );

    scroller.scrollTop = 300;
    moved.value = false;
    await rerender();

    assert.strictEqual(
      scroller.scrollTop,
      300,
      "rollback respects scrolling since the initial move"
    );
  });

  test("new destinations and reactivated links are still revealed", async function (assert) {
    const destinations = tracked(["/latest"]);
    const active = tracked(true);

    await render(
      <template>
        <div
          class="sidebar-sections"
          style="height: 200px; overflow-y: auto; display: block"
        >
          <div style="height: 600px"></div>
          <ul>
            {{#each destinations.value as |destination|}}
              <SectionLink
                @href={{destination}}
                @linkName="destination"
                @scrollIntoView={{active.value}}
              />
            {{/each}}
          </ul>
          <div style="height: 600px"></div>
        </div>
      </template>
    );
    const scroller = find(".sidebar-sections");
    assert.true(scroller.scrollTop > 0, "the initial active link is revealed");

    scroller.scrollTop = 0;
    destinations.value = ["/top"];
    await rerender();
    assert.true(scroller.scrollTop > 0, "a different destination is revealed");

    scroller.scrollTop = 0;
    destinations.value = ["/latest"];
    await rerender();
    assert.true(
      scroller.scrollTop > 0,
      "returning to a previous destination reveals it again"
    );

    active.value = false;
    await rerender();
    scroller.scrollTop = 0;
    active.value = true;
    await rerender();
    assert.true(
      scroller.scrollTop > 0,
      "reactivating an existing link reveals it"
    );
  });

  test("expanding a section reveals its previously revealed active link", async function (assert) {
    await render(
      <template>
        <div
          class="sidebar-sections"
          style="height: 200px; overflow-y: auto; display: block"
        >
          <Section
            @collapsable={{true}}
            @headerLinkText="Test"
            @sectionName="reveal-test"
          >
            <li style="height: 600px"></li>
            <SectionLink
              @href="/latest"
              @linkName="destination"
              @scrollIntoView={{true}}
            />
          </Section>
          <div style="height: 600px"></div>
        </div>
      </template>
    );
    const scroller = find(".sidebar-sections");
    assert.true(scroller.scrollTop > 0, "the initial link is revealed");

    await click(".sidebar-section-header-collapsable");
    assert
      .dom('[data-list-item-name="destination"]')
      .doesNotExist("collapsing removes the link");
    scroller.scrollTop = 0;
    await click(".sidebar-section-header-collapsable");

    assert.true(
      scroller.scrollTop > 0,
      "explicit expansion reveals the link again"
    );
  });
});
