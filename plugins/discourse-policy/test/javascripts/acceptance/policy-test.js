import { click, fillIn, find, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { cloneJSON } from "discourse/lib/object";
import postFixtures from "discourse/tests/fixtures/post";
import topicFixtures from "discourse/tests/fixtures/topic";
import pretender, {
  parsePostData,
  response,
} from "discourse/tests/helpers/create-pretender";
import {
  acceptance,
  currentUser,
  updateCurrentUser,
} from "discourse/tests/helpers/qunit-helpers";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import { i18n } from "discourse-i18n";

acceptance("post", function (needs) {
  needs.user();

  needs.settings({
    policy_enabled: true,
  });

  needs.pretender((server, helper) => {
    const topic = cloneJSON(topicFixtures["/t/130.json"]);
    const post = cloneJSON(postFixtures["/posts/18"]);

    post.topic_id = topic.id;
    post.policy_can_accept = true;
    post.policy_stats = true;
    post.policy_accepted_by_count = 0;
    post.policy_not_accepted_by_count = 1;
    const member = currentUser().getProperties(
      "id",
      "username",
      "avatar_template"
    );
    post.policy_not_accepted_by = [member];
    post.cooked = `<div class=\"policy\" data-group=\"everyone\" data-version=\"1\">\n<p>test</p>\n</div>`;

    topic.post_stream = {
      posts: [post],
      stream: [post.id],
    };

    server.get("/t/130.json", () => helper.response(topic));
    let accepted = false;
    server.put("/policy/accept", () => {
      accepted = true;
      return helper.response(200, {});
    });
    server.put("/policy/unaccept", () => {
      accepted = false;
      return helper.response(200, {});
    });
    server.get(`/posts/${post.id}.json`, () =>
      helper.response({
        ...post,
        policy_can_accept: !accepted,
        policy_can_revoke: accepted,
        policy_accepted: accepted,
        policy_accepted_by: accepted ? [member] : [],
        policy_accepted_by_count: accepted ? 1 : 0,
        policy_not_accepted_by: accepted ? [] : [member],
        policy_not_accepted_by_count: accepted ? 0 : 1,
      })
    );
  });

  test("insert a policy", async function (assert) {
    updateCurrentUser({ can_create_policy: true });
    await visit("/t/-/130");
    await click(".actions .edit");

    await fillIn("textarea.d-editor-input", "");

    await click(".toolbar-menu__options-trigger");
    await click(`button[title="${i18n("discourse_policy.builder.attach")}"]`);
    await selectKit(".group-chooser").expand();
    await selectKit(".group-chooser").fillInFilter("staff");
    await selectKit(".group-chooser").selectRowByValue("staff");
    await selectKit(".group-chooser").collapse();

    await selectKit(".combo-box").expand();
    await selectKit(".combo-box").selectRowByIndex(0);

    await click(".d-modal__footer .btn-primary");

    let raw = document.querySelector("textarea.d-editor-input").value;

    assert.strictEqual(
      raw.trim(),
      '[policy groups="staff" version="1" reminder="daily"]\nI accept this policy\n[/policy]'
    );
  });

  test("edit email preferences", async function (assert) {
    let savedData;
    pretender.put("/u/eviltrout.json", (request) => {
      savedData = parsePostData(request.requestBody);
      return response({ user: {} });
    });

    await visit(`/u/eviltrout/preferences/emails`);
    assert.dom("#user_policy_email_frequency").exists();

    const dropdown = selectKit("#user_policy_email_frequency");
    await dropdown.expand();
    await dropdown.selectRowByValue("never");

    await click(".save-changes");

    assert.strictEqual(
      savedData.policy_email_frequency,
      "never",
      "policy_email_frequency is included in saved data"
    );
  });

  test("edit policy - staff", async function (assert) {
    await visit("/t/-/130");
    await click(".edit-policy-settings-btn");

    assert.dom(".policy-builder").exists();
    await selectKit(".group-chooser").expand();
    await selectKit(".group-chooser").selectRowByName("admins");
    await selectKit(".group-chooser").selectRowByName("moderators");
    await selectKit(".group-chooser").collapse();

    await assert.strictEqual(
      selectKit(".group-chooser").header().value(),
      "admins,moderators"
    );
  });

  test("edit policy - not staff", async function (assert) {
    updateCurrentUser({ moderator: false, admin: false });
    await visit("/t/-/130");

    assert.dom(".edit-policy-settings-btn").doesNotExist();
  });

  test("edit policy - not staff, post owner", async function (assert) {
    updateCurrentUser({ moderator: false, admin: false, id: 1 });
    await visit("/t/-/130");

    assert.dom(".edit-policy-settings-btn").exists();
  });

  test("accept a policy without shifting the post footer", async function (assert) {
    await visit("/t/-/130");

    const footer = find(".policy-footer");
    const heightBeforeAccepting = footer.getBoundingClientRect().height;

    await click(".btn-accept-policy");

    assert.dom(".btn-revoke-policy").exists("the policy can now be revoked");
    assert.strictEqual(
      footer.getBoundingClientRect().height,
      heightBeforeAccepting,
      "accepting keeps the policy footer the same height"
    );
  });

  test("a policy below a quoted one is the one offered and edited", async function (assert) {
    updateCurrentUser({ can_create_policy: true });
    const topic = cloneJSON(topicFixtures["/t/130.json"]);
    const post = {
      ...cloneJSON(postFixtures["/posts/18"]),
      topic_id: topic.id,
      policy_can_accept: true,
      cooked: `<blockquote><div class="policy" data-group="everyone">Quoted</div></blockquote><div class="policy" data-groups="staff">Real</div>`,
      raw: "> [policy group=everyone]\n> Quoted\n> [/policy]\n\n[POLICY groups=staff tag-index=0]\nReal\n[/policy]",
    };
    topic.post_stream = { posts: [post], stream: [post.id] };
    pretender.get("/t/130.json", () => response(topic));
    pretender.get(`/posts/${post.id}`, () => response(post));
    let savedRaw;
    pretender.put(`/posts/${post.id}`, (request) => {
      savedRaw = parsePostData(request.requestBody).post.raw;
      return response({ post });
    });

    await visit("/t/-/130");

    assert.dom("blockquote .btn-accept-policy").doesNotExist();
    assert.dom(".cooked > .policy .btn-accept-policy").exists();

    await click(".edit-policy-settings-btn");
    await fillIn(".policy-builder input[name='version']", "2");
    await click(".policy-builder .btn-primary");

    assert.strictEqual(
      savedRaw,
      '> [policy group=everyone]\n> Quoted\n> [/policy]\n\n[policy groups="staff" version="2" accept="Accept policy" revoke="Revoke policy"]\nReal\n[/policy]'
    );
  });

  test("revoke a policy", async function (assert) {
    await visit("/t/-/130");
    await click(".btn-accept-policy");
    await click(".btn-revoke-policy");

    assert.dom(".btn-accept-policy").exists();
  });
});

acceptance("Policy email preferences | new select controls", function (needs) {
  needs.user();
  needs.settings({ policy_enabled: true, enable_new_select_controls: true });

  let savedData;
  needs.pretender((server, helper) => {
    server.put("/u/eviltrout.json", (request) => {
      savedData = helper.parsePostData(request.requestBody);
      return helper.response({ user: {} });
    });
  });

  test("names the policy email frequency with its caption and saves the pick", async function (assert) {
    await visit("/u/eviltrout/preferences/emails");

    assert
      .dom("#user_policy_email_frequency")
      .hasAria("labelledby", "user_policy_email_frequency_label");

    await dSelect(".policy-setting .d-select").select("always");
    await click(".save-changes");

    assert.strictEqual(savedData.policy_email_frequency, "always");
  });
});
