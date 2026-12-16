import { visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import selectKit from "discourse/tests/helpers/select-kit-helper";

acceptance("New Message - Anonymous", function () {
  test("accessing new-message route when logged out", async function (assert) {
    await visit(
      "/new-message?username=charlie&title=message%20title&body=message%20body"
    );

    assert.dom(".login-fullpage").exists("shows the login page");
  });
});

acceptance("New Message - Authenticated", function (needs) {
  needs.user();
  needs.pretender((server, helper) => {
    server.get("/u/search/users", () =>
      helper.response({ users: [], groups: [{ name: "moderators" }] })
    );
    server.get("/groups/staff", () =>
      helper.response({ group: { id: 1, name: "staff" } })
    );
  });

  test("escapes the group name in the refusal dialog", async function (assert) {
    const groupname = "staff#<b>hello</b>";

    await visit(`/new-message?groupname=${encodeURIComponent(groupname)}`);

    assert.dom(".dialog-body").includesText(groupname);
  });

  test("hides the warning option for a group recipient", async function (assert) {
    await visit("/new-message");
    assert.dom("#private-message-users-header").isFocused();

    const privateMessageUsers = selectKit("#private-message-users");
    await privateMessageUsers.expand();
    await privateMessageUsers.fillInFilter("moder");
    await privateMessageUsers.selectRowByValue("moderators");

    assert.dom(".add-warning").doesNotExist();
  });

  test("accessing new-message route when logged in", async function (assert) {
    await visit(
      "/new-message?username=charlie,john&title=message%20title&body=message%20body"
    );

    assert.dom(".composer-fields").exists("opens the composer");
    assert
      .dom("#reply-title")
      .hasValue("message title", "pre-fills message title");
    assert
      .dom(".d-editor-input")
      .hasValue("message body", "pre-fills message body");

    const privateMessageUsers = selectKit("#private-message-users");
    assert.strictEqual(
      privateMessageUsers.header().value(),
      "charlie,john",
      "it selects correct username"
    );
  });
});

acceptance("New Message - Authenticated with Tags Enabled", function (needs) {
  needs.user();
  needs.site({ can_tag_topics: true, can_tag_pms: true });

  test("accessing new-message route with tags parameter when can_tag_pms is enabled", async function (assert) {
    await visit(
      "/new-message?username=tomtom&title=Help&body=Thisbody&tags=tag1,tag2"
    );

    assert.dom(".composer-fields").exists("opens the composer");
    assert.dom("#reply-title").hasValue("Help", "pre-fills message title");
    assert
      .dom(".d-editor-input")
      .hasValue("Thisbody", "pre-fills message body");

    const privateMessageUsers = selectKit("#private-message-users");
    assert.strictEqual(
      privateMessageUsers.header().value(),
      "tomtom",
      "it selects correct username"
    );

    const tags = selectKit(".mini-tag-chooser");
    assert.strictEqual(tags.header().value(), "tag1,tag2", "it pre-fills tags");
  });
});

acceptance("New Message - Authenticated with Tags Disabled", function (needs) {
  needs.user();
  needs.site({ can_tag_topics: true, can_tag_pms: false });

  test("accessing new-message route with tags parameter when can_tag_pms is disabled", async function (assert) {
    await visit(
      "/new-message?username=tomtom&title=Help&body=Thisbody&tags=tag1,tag2"
    );

    assert.dom(".composer-fields").exists("opens the composer");
    assert.dom("#reply-title").hasValue("Help", "pre-fills message title");
    assert
      .dom(".d-editor-input")
      .hasValue("Thisbody", "pre-fills message body");

    const privateMessageUsers = selectKit("#private-message-users");
    assert.strictEqual(
      privateMessageUsers.header().value(),
      "tomtom",
      "it selects correct username"
    );

    assert
      .dom(".mini-tag-chooser")
      .doesNotExist(
        "tags selector is not visible when can_tag_pms is disabled"
      );
  });
});
