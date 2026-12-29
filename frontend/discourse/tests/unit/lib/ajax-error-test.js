import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import { popupAjaxError } from "discourse/lib/ajax-error";

module("Unit | Lib | ajax-error", function (hooks) {
  setupTest(hooks);

  test("popupAjaxError sanitizes the server message", function (assert) {
    popupAjaxError({
      responseJSON: {
        errors: ['<a href="/t/1">Another topic</a><form></form>'],
      },
    });

    assert.true(
      this.owner
        .lookup("service:dialog")
        .message.toHTML()
        .endsWith('<a href="/t/1">Another topic</a>'),
      "links are kept and other markup is removed"
    );
  });
});
