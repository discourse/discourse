import { destroy } from "@ember/destroyable";
import Evented from "@ember/object/evented";
import Service from "@ember/service";
import { settled } from "@ember/test-helpers";
import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import routePreview from "discourse/instance-initializers/route-preview";
import { lookup } from "discourse/lib/service";
import ElementClassesService from "discourse/services/element-classes";

class FakeRouter extends Service.extend(Evented) {}

module("Unit | Instance Initializer | route-preview", function (hooks) {
  setupTest(hooks);

  hooks.beforeEach(function () {
    this.owner.unregister("service:router");
    this.owner.register("service:router", FakeRouter);
    this.router = this.owner.lookup("service:router");

    document.querySelector("#qunit-fixture").innerHTML = `
      <section data-discourse-route-preview data-html-classes="preview-html" data-body-classes="preview-body shared"></section>
    `;
    document.documentElement.classList.add("preview-html");
    document.body.classList.add("preview-body", "shared");
  });

  hooks.afterEach(function () {
    document.documentElement.classList.remove("preview-html");
    document.body.classList.remove("preview-body", "shared");
  });

  test("removes the preview and its classes after the first route renders", async function (assert) {
    routePreview.initialize(this.owner);

    this.router.trigger("routeDidChange", { isIntermediate: true });
    await settled();
    assert
      .dom("[data-discourse-route-preview]", document)
      .exists("waits for the route");

    this.router.trigger("routeDidChange", {});
    await settled();
    assert.dom("[data-discourse-route-preview]", document).doesNotExist();
    assert.dom(document.documentElement).doesNotHaveClass("preview-html");
    assert.dom(document.body).doesNotHaveClass("preview-body");
  });

  test("keeps classes the app also renders", async function (assert) {
    const elementClasses = lookup(this.owner, ElementClassesService);
    const helper = {};
    elementClasses.registerClasses(helper, document.body, ["shared"]);

    routePreview.initialize(this.owner);
    this.router.trigger("routeDidChange", {});
    await settled();

    assert.dom(document.body).hasClass("shared");
    destroy(helper);
  });
});
