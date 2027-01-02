import { trackedObject } from "@ember/reactive/collections";
import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import AdminLoadedContent from "discourse/admin/components/admin-loaded-content";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

const noop = async () => {};

const refuse = (message) => {
  throw { jqXHR: { status: 422, responseJSON: { errors: [message] } } };
};

module("Integration | Component | AdminLoadedContent", function (hooks) {
  setupRenderingTest(hooks);

  test("says why it can't load, and tries again", async function (assert) {
    const page = trackedObject({ data: null });
    let fail = true;
    const load = async () => {
      if (fail) {
        refuse("Busy");
      }
      page.data = "Loaded";
    };

    await render(
      <template>
        <AdminLoadedContent @load={{load}} @loaded={{page.data}}>
          <p class="content">{{page.data}}</p>
        </AdminLoadedContent>
      </template>
    );

    assert.dom(".admin-load-error").includesText("Busy");
    assert.dom(".spinner").doesNotExist();
    assert.dom(".content").doesNotExist();

    fail = false;
    await click(".admin-load-error .btn-primary");

    assert.dom(".admin-load-error").doesNotExist();
    assert.dom(".content").hasText("Loaded");
  });

  test("an empty list is loaded", async function (assert) {
    await render(
      <template>
        <AdminLoadedContent @load={{noop}} @loaded={{array}}>
          <p class="content">None yet</p>
        </AdminLoadedContent>
      </template>
    );

    assert.dom(".content").exists();
  });

  test("keeps the page when a reload fails", async function (assert) {
    const alert = sinon.stub(this.owner.lookup("service:dialog"), "alert");
    const page = trackedObject({ data: null });
    let fail = false;
    const load = async () => {
      if (fail) {
        refuse("Busy");
      }
      page.data = "Loaded";
    };

    await render(
      <template>
        <AdminLoadedContent @load={{load}} @loaded={{page.data}} as |reload|>
          <button class="reload" type="button" {{on "click" reload}}>
            {{page.data}}
          </button>
        </AdminLoadedContent>
      </template>
    );
    fail = true;
    await click(".reload");

    assert.true(alert.calledOnce);
    assert.dom(".reload").hasText("Loaded");
  });
});
