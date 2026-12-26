import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import AdminFlagsForm from "discourse/admin/components/admin-flags-form";
import PostActionType from "discourse/models/post-action-type";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import form from "discourse/tests/helpers/form-kit-helper";

module("Integration | Component | AdminFlagsForm", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.site = this.owner.lookup("service:site");
    this.site.set("valid_flag_applies_to_types", [
      "Post",
      "Topic",
      "Chat::Message",
    ]);
    this.site.set("post_action_types", [
      PostActionType.create({
        id: 3,
        name: "Off-Topic",
        name_key: "off_topic",
        is_flag: true,
        system: true,
      }),
    ]);
    this.transitionTo = sinon.stub(
      this.owner.lookup("service:router"),
      "transitionTo"
    );
  });

  // parity: flags.create.joins-post-action-types
  test("a created flag joins the site's flag types as a post action type", async function (assert) {
    pretender.post("/admin/config/flags", () =>
      response(200, {
        flag: {
          id: 2001,
          name: "Custom flag",
          name_key: "custom_custom_flag",
          description: "A custom flag",
          short_description: "",
          applies_to: ["Post"],
          position: 2,
          require_message: false,
          enabled: true,
          is_flag: true,
          is_used: false,
          auto_action_type: false,
          system: false,
        },
      })
    );

    await render(<template><AdminFlagsForm /></template>);

    await form().field("name").fillIn("Custom flag");
    await form().field("description").fillIn("A custom flag");
    await form().field("appliesTo").select("Post");
    await form().submit();

    const created = this.site.flagTypes.find((flag) => flag.id === 2001);
    assert.strictEqual(created?.name, "Custom flag", "the new flag is listed");
    assert.true(
      created instanceof PostActionType,
      "the new flag is a post action type, like the flags the site loaded"
    );
    assert.false(created.isIllegal);
  });

  for (const flagOn of [false, true]) {
    test(`sends the applies-to types picked as a list, new select controls ${flagOn ? "on" : "off"}`, async function (assert) {
      this.siteSettings.enable_new_select_controls = flagOn;
      let sent;
      pretender.post("/admin/config/flags", (request) => {
        sent = new URLSearchParams(request.requestBody).getAll("applies_to[]");
        return response(200, {
          flag: { id: 2002, name: "Custom flag", applies_to: sent },
        });
      });

      await render(<template><AdminFlagsForm /></template>);

      await form().field("name").fillIn("Custom flag");
      await form().field("description").fillIn("A custom flag");
      await form().field("appliesTo").select("Topic");
      await form().field("appliesTo").select("Chat::Message");
      await form().submit();

      assert.deepEqual(sent, ["Topic", "Chat::Message"]);
    });
  }

  // parity: flags.save.refused
  test("a refused flag says why and stays on the form", async function (assert) {
    const refuse = () => response(422, { errors: ["Name is taken"] });
    pretender.post("/admin/config/flags", refuse);
    pretender.put("/admin/config/flags/1001", refuse);
    const alert = sinon.stub(this.owner.lookup("service:dialog"), "alert");
    const flag = {
      id: 1001,
      name: "Rude",
      description: "It's rude",
      applies_to: ["Post"],
    };

    await render(<template><AdminFlagsForm /></template>);
    await form().field("name").fillIn("Off-Topic");
    await form().field("description").fillIn("A custom flag");
    await form().field("appliesTo").select("Post");
    await form().submit();
    assert.dom("[name=name]").hasValue("Off-Topic");

    await render(<template><AdminFlagsForm @flag={{flag}} /></template>);
    await form().field("name").fillIn("Off-Topic");
    await form().submit();
    assert.dom("[name=name]").hasValue("Off-Topic");

    assert.deepEqual(
      alert.args.map(([message]) => String(message.message ?? message)),
      Array(2).fill("An error occurred: Name is taken")
    );
    assert.true(this.transitionTo.notCalled);
  });
});
