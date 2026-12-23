import { click, currentURL, fillIn, find, visit } from "@ember/test-helpers";
import { test } from "qunit";
import sinon from "sinon";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

// What the server refuses is said on the page, and what was typed stays.
acceptance("Admin - Refused saves", function (needs) {
  const REASON = "Not like this";

  needs.user({ admin: true });
  needs.hooks.beforeEach(function () {
    this.saveAndCheck = async (assert, { url, form, field, value }) => {
      const input = `${form} [name=${field}]`;
      await visit(url);
      const page = currentURL();
      await fillIn(input, value);
      await click(find(input).form.querySelector("button[type=submit]"));

      assert.dom(".dialog-body").includesText(REASON);
      assert.strictEqual(currentURL(), page);
      assert.dom(input).hasValue(value);
    };
  });
  needs.pretender((server, helper) => {
    const refuse = () => helper.response(422, { errors: [REASON] });

    server.get("/admin/config/site_settings.json", () =>
      helper.response({
        site_settings: [
          "title",
          "site_description",
          "extended_site_description",
          "short_site_description",
          "about_banner_image",
          "community_owner",
          "contact_email",
          "contact_url",
          "site_contact_username",
          "site_contact_group_name",
          "company_name",
          "company_url",
          "about_page_extra_groups",
          "about_page_extra_groups_initial_members",
          "about_page_extra_groups_order",
          "about_page_extra_groups_show_description",
        ].map((setting) => ({ setting, value: "", choices: [] })),
      })
    );
    server.put("/admin/config/about.json", refuse);
    server.get("/admin/api/web_hooks", () =>
      helper.response({
        web_hooks: [],
        extras: {
          grouped_event_types: {},
          default_event_types: [],
          content_types: [{ id: 1, name: "application/json" }],
          delivery_statuses: [],
        },
      })
    );
    server.get("/admin/api/web_hooks/3", () =>
      helper.response({
        web_hook: {
          id: 3,
          payload_url: "https://example.com/hook",
          content_type: 1,
          secret: "",
          web_hook_event_types: [],
        },
      })
    );
    server.put("/admin/api/web_hooks/3", refuse);
    server.get("/admin/customize/embedding", () =>
      helper.response({
        embedding: {
          id: "default",
          embed_by_username: "eviltrout",
          embeddable_host_ids: [6],
        },
        embeddable_hosts: [{ id: 6, host: "blog.example.com" }],
        __rest_serializer: "1",
      })
    );
    server.put("/admin/customize/embedding", refuse);
    server.put("/admin/embeddable_hosts/6", refuse);
    server.get("/admin/config/user_fields/4", () =>
      helper.response({
        user_field: {
          id: 4,
          name: "Pronouns",
          description: "How to address you",
          field_type: "text",
          requirement: "optional",
        },
      })
    );
    server.put("/admin/config/user_fields/4", refuse);
    server.put("/admin/config/fonts.json", refuse);
    server.put("/admin/config/logo.json", refuse);
    server.put("/admin/site_settings/default_text_size/user_count.json", () =>
      helper.response({ user_count: 0 })
    );
  });

  // parity: about.save.refused
  test("About page", async function (assert) {
    for (const [section, field, value] of [
      ["general-settings", "name", "A new name"],
      ["contact-information", "contactEmail", "new@example.com"],
      ["your-organization", "companyName", "New Ltd"],
    ]) {
      await this.saveAndCheck(assert, {
        url: "/admin/config/about",
        form: `.admin-config-area-about__${section}-section`,
        field,
        value,
      });
      await click(".dialog-footer .btn-primary");
    }
  });

  // parity: webhooks.save.refused
  test("webhook", async function (assert) {
    await this.saveAndCheck(assert, {
      url: "/admin/api/web_hooks/3/edit",
      form: ".form-kit",
      field: "payload_url",
      value: "https://internal.example.com",
    });
  });

  // parity: embedding.save.refused
  test("embedding host, posts and crawler settings", async function (assert) {
    for (const [path, field, value] of [
      ["6", "host", "other.example.com"],
      ["posts_and_topics", "embed_post_limit", "7"],
      ["crawlers", "allowed_embed_selectors", "article"],
    ]) {
      await this.saveAndCheck(assert, {
        url: `/admin/customize/embedding/${path}`,
        form: ".form-kit",
        field,
        value,
      });
      await click(".dialog-footer .btn-primary");
    }
  });

  // parity: user-fields.save.refused
  test("user field", async function (assert) {
    await this.saveAndCheck(assert, {
      url: "/admin/config/user-fields/4/edit",
      form: ".form-kit",
      field: "name",
      value: "Name",
    });
  });

  // parity: fonts.save.refused
  // parity: logo.save.refused
  test("fonts and logos", async function (assert) {
    const toasts = this.owner.lookup("service:toasts");
    const errorToast = sinon.spy(toasts.error);
    sinon.replaceGetter(toasts, "error", () => errorToast);

    for (const page of ["fonts", "logo"]) {
      await visit(`/admin/config/${page}`);
      await click(`.admin-${page}-form button[type=submit]`);

      assert.strictEqual(errorToast.lastCall.args[0].data.message, REASON);
    }
    assert.true(errorToast.calledTwice);
  });
});
