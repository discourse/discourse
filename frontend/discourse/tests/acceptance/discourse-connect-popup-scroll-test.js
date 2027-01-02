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
    document.dispatchEvent(new Event("wheel"));
    sessionStorage.removeItem(SCROLL_KEY);
  });

  async function prepareRestoration(owner) {
    await visit("/about");
    const scroll = sinon.stub(window, "scrollTo");
    sinon.stub(document.documentElement, "scrollHeight").get(() => 20000);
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
    return scroll;
  }

  for (const [suffix, post] of [
    ["", 1],
    ["/2", 2],
  ]) {
    test(`multi-post topic leaves positioning to post ${post}`, async function (assert) {
      const scroll = await prepareRestoration(this.owner);
      const jump = sinon.spy(DiscourseURL, "jumpToPost");
      await visit(`/t/internationalization-localization/280${suffix}`);
      assert.true(jump.calledWith(post), "core positions the requested post");
      assert.false(
        scroll.calledWith(0, 13741),
        "saved pixels do not override it"
      );
    });
  }

  for (const path of ["/t/single-post/130", "/latest"]) {
    test(`${path} restores the saved position`, async function (assert) {
      const scroll = await prepareRestoration(this.owner);
      await visit(path);
      assert.true(scroll.calledWith(0, 13741));
    });
  }
});
