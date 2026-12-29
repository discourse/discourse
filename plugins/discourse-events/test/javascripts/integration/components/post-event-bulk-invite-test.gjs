import { click, render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import ModalContainer from "discourse/components/modal-container";
import loadAccessibleName from "discourse/lib/load-accessible-name";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import { i18n } from "discourse-i18n";
import PostEventBulkInvite from "discourse/plugins/discourse-events/discourse/components/modal/post-event-bulk-invite";

module(
  "Integration | Component | Modal | PostEventBulkInvite",
  function (hooks) {
    setupRenderingTest(hooks);

    test("with the new select controls, a public event invites the picked username with the picked attendance", async function (assert) {
      this.siteSettings.enable_new_select_controls = true;
      pretender.get("/u/search/users", () =>
        response({
          users: [
            { username: "bob", name: "Bob", avatar_template: "/a/{size}" },
          ],
        })
      );
      let body;
      pretender.post(
        "/discourse-post-event/events/7/bulk-invite.json",
        (request) => {
          body = JSON.parse(request.requestBody);
          return response({ success: true });
        }
      );
      const model = { event: { id: 7, isPublic: true } };

      await render(<template><ModalContainer /></template>);
      this.owner.lookup("service:modal").show(PostEventBulkInvite, { model });
      await settled();
      const identifier = dSelect(".bulk-invite-identifier");
      await identifier.search("bo");
      await identifier.selectByName("bob");

      const attendance = ".bulk-invite-attendance .d-select";
      assert
        .dSelect(attendance)
        .hasLabel(i18n("discourse_post_event.models.invitee.status.going"));
      const accessibleName = await loadAccessibleName();
      assert.true(
        accessibleName(document.querySelector(attendance)).startsWith(
          i18n("discourse_post_event.bulk_invite_modal.attendance_label")
        ),
        "the hidden field title names it"
      );
      await dSelect(attendance).select("not_going");

      await click(".send-bulk-invites");

      assert.deepEqual(body.invitees, [
        { identifier: "bob", attendance: "not_going" },
      ]);
    });

    test("with the new select controls, a private event invites the picked group", async function (assert) {
      this.siteSettings.enable_new_select_controls = true;
      let body;
      pretender.post(
        "/discourse-post-event/events/7/bulk-invite.json",
        (request) => {
          body = JSON.parse(request.requestBody);
          return response({ success: true });
        }
      );
      const model = { event: { id: 7, isPrivate: true } };

      await render(<template><ModalContainer /></template>);
      this.owner.lookup("service:modal").show(PostEventBulkInvite, { model });
      await settled();
      const identifier = dSelect(".bulk-invite-identifier");
      await identifier.open();
      assert
        .dSelect(identifier)
        .hasNoOption("staff", "automatic groups aren't offered");
      await identifier.select("custom_group");

      await click(".send-bulk-invites");

      assert.deepEqual(body.invitees, [
        { identifier: "custom_group", attendance: "going" },
      ]);
    });
  }
);
