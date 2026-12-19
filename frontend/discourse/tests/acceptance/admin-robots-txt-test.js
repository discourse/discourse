import { click, fillIn, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

acceptance("Admin | Robots.txt", function (needs) {
  let overridden, requests;

  needs.user({ admin: true });
  needs.hooks.beforeEach(() => {
    overridden = false;
    requests = [];
  });
  needs.pretender((server, helper) => {
    server.get("/admin/customize/robots", () =>
      helper.response({ robots_txt: "User-agent: *", overridden })
    );
    // The page saves to a path relative to the document.
    server.put("*path", (request) => {
      requests.push(["PUT", request.requestBody]);
      return helper.response({ robots_txt: "Disallow: /", overridden: true });
    });
    server.delete("*path", () => {
      requests.push(["DELETE"]);
      return helper.response({ robots_txt: "User-agent: *" });
    });
  });

  // parity: robots-txt.edit
  test("saves an override of the default robots.txt", async function (assert) {
    await visit("/admin/customize/robots");

    assert.dom(".robots-txt-input").hasValue("User-agent: *");
    assert.dom(".robots-txt-edit .overridden").doesNotExist();
    assert.dom(".robots-txt-edit .btn-default").isDisabled("nothing to reset");

    await fillIn(".robots-txt-input", "Disallow: /");
    await click(".robots-txt-edit .btn-primary");

    assert.deepEqual(requests, [["PUT", "robots_txt=Disallow%3A+%2F"]]);
    assert.dom(".robots-txt-edit .overridden").exists();
  });

  // parity: robots-txt.reset
  test("resets an override to the default", async function (assert) {
    overridden = true;
    await visit("/admin/customize/robots");

    assert.dom(".robots-txt-edit .overridden").exists();

    await click(".robots-txt-edit .btn-default");

    assert.deepEqual(requests, [["DELETE"]]);
    assert.dom(".robots-txt-input").hasValue("User-agent: *");
    assert.dom(".robots-txt-edit .overridden").doesNotExist();
  });
});
