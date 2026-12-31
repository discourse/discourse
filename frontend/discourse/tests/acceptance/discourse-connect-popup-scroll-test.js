import { visit } from "@ember/test-helpers";
import { test } from "qunit";
import sinon from "sinon";
import initializer from "discourse/instance-initializers/discourse-connect-popup-scroll";
import DiscourseURL from "discourse/lib/url";
import { SCROLL_KEY } from "discourse/services/discourse-connect-login-popup";
import topicFixtures from "discourse/tests/fixtures/topic";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

acceptance("DiscourseConnect popup scroll restoration", function (needs) {
  needs.user();
  needs.settings({
    enable_discourse_connect: true,
    discourse_connect_login_popup: true,
  });
  needs.pretender((server, helper) => {
    server.get("/t/280/2.json", () =>
      helper.response(topicFixtures["/t/280/1.json"])
    );
  });

  needs.hooks.afterEach(() => {
    sessionStorage.removeItem(SCROLL_KEY);
    sinon.restore();
  });

  async function prepareRestoration(owner) {
    await visit("/about");
    const scroll = sinon.stub(window, "scrollTo");
    const observe = sinon.spy(ResizeObserver.prototype, "observe");
    sessionStorage.setItem(
      SCROLL_KEY,
      JSON.stringify({
        url: window.location.href,
        x: 0,
        y: 13741,
        at: Date.now(),
      })
    );
    initializer.initialize(owner);
    return { scroll, observe };
  }

  for (const suffix of ["", "/2"]) {
    test(`multi-post topic${suffix || " without a post number"} leaves positioning to core`, async function (assert) {
      const { scroll, observe } = await prepareRestoration(this.owner);
      const jump = sinon.spy(DiscourseURL, "jumpToPost");
      await visit(`/t/internationalization-localization/280${suffix}`);

      assert.strictEqual(
        this.owner.lookup("service:router").currentRouteName,
        suffix ? "topic.fromParamsNear" : "topic.fromParams",
        "visits the real topic route"
      );
      assert.true(
        jump.calledWith(suffix ? 2 : 1),
        "core positions the requested post"
      );
      assert.false(
        scroll.calledWith(0, 13741),
        "the saved pixel offset is not replayed"
      );
      assert.false(
        observe.calledWith(document.body),
        "no resize restoration is started"
      );
    });
  }

  for (const path of ["/t/single-post/130", "/latest"]) {
    test(`${path} retains pixel restoration`, async function (assert) {
      const { scroll, observe } = await prepareRestoration(this.owner);
      sinon.stub(document.documentElement, "scrollHeight").get(() => 20000);
      await visit(path);

      assert.true(
        scroll.calledWith(0, 13741),
        "the saved pixel offset is restored"
      );
      assert.true(
        observe.calledWith(document.body),
        "async resizing can retry restoration"
      );
      document.dispatchEvent(new Event("wheel"));
    });
  }
});
