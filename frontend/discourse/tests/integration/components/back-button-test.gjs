import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import BackButton from "discourse/components/back-button";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

module("Integration | Component | BackButton", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.owner.setupRouter();
  });

  test("@model passes one route model", async function (assert) {
    await render(
      <template><BackButton @model="bob" @route="user" /></template>
    );

    assert.dom(".back-button").hasAttribute("href", "/u/bob");
  });

  test("@models passes several route models", async function (assert) {
    await render(
      <template>
        <BackButton @models={{array 1 "bob"}} @route="adminUser.index" />
      </template>
    );

    assert.dom(".back-button").hasAttribute("href", "/admin/users/1/bob");
  });
});
