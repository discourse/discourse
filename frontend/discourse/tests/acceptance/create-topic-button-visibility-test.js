import { visit } from "@ember/test-helpers";
import { test } from "qunit";
import DiscoveryFixtures from "discourse/tests/fixtures/discovery-fixtures";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

acceptance(
  "Create Topic button visibility - hide_disabled_create_topic_button",
  function (needs) {
    needs.user();
    needs.pretender((server, helper) => {
      server.get("/c/writable-category/7/l/latest.json", () => {
        return helper.response(
          DiscoveryFixtures["/latest_can_create_topic.json"]
        );
      });
      [
        "/c/read-only-category/8",
        "/c/private-read-only/9",
        "/c/private-writable/10",
        "/c/private-parent/11",
        "/c/private-grandparent/13",
      ].forEach((path) => {
        server.get(`${path}/l/latest.json`, () => {
          return helper.response(
            DiscoveryFixtures["/latest_can_create_topic.json"]
          );
        });
      });
    });
    needs.site({
      categories: [
        {
          id: 7,
          name: "writable category",
          slug: "writable-category",
          permission: 1,
        },
        {
          id: 8,
          name: "read only category",
          slug: "read-only-category",
          permission: null,
        },
        {
          id: 9,
          name: "private read only",
          slug: "private-read-only",
          permission: null,
          read_restricted: true,
        },
        {
          id: 10,
          name: "private writable",
          slug: "private-writable",
          permission: 1,
          read_restricted: true,
        },
        {
          id: 11,
          name: "private parent",
          slug: "private-parent",
          permission: null,
          read_restricted: true,
        },
        {
          id: 12,
          name: "writable child",
          slug: "writable-child",
          permission: 1,
          parent_category_id: 11,
        },
        {
          id: 13,
          name: "private grandparent",
          slug: "private-grandparent",
          permission: null,
          read_restricted: true,
        },
        {
          id: 14,
          name: "read only child",
          slug: "read-only-child",
          permission: null,
          read_restricted: true,
          parent_category_id: 13,
        },
        {
          id: 15,
          name: "writable grandchild",
          slug: "writable-grandchild",
          permission: 1,
          read_restricted: true,
          parent_category_id: 14,
        },
      ],
    });

    test("shows the button on writable categories when setting is enabled", async function (assert) {
      this.siteSettings.hide_disabled_create_topic_button = true;

      await visit("/c/writable-category");

      assert.dom("#create-topic").exists();
    });

    test("hides the button on read-only categories when setting is enabled", async function (assert) {
      this.siteSettings.hide_disabled_create_topic_button = true;

      await visit("/c/read-only-category");

      assert.dom("#create-topic").doesNotExist();
    });

    test("shows the button on read-only categories when setting is disabled", async function (assert) {
      this.siteSettings.hide_disabled_create_topic_button = false;

      await visit("/c/read-only-category");

      assert.dom("#create-topic").exists();
    });

    test("hides the button on private read-only categories even when the setting is disabled", async function (assert) {
      this.siteSettings.hide_disabled_create_topic_button = false;
      this.siteSettings.allow_uncategorized_topics = true;

      await visit("/c/private-read-only");

      assert.dom("#create-topic").doesNotExist();
    });

    test("shows the button on writable private categories when the setting is disabled", async function (assert) {
      this.siteSettings.hide_disabled_create_topic_button = false;
      this.siteSettings.allow_uncategorized_topics = true;

      await visit("/c/private-writable");

      assert.dom("#create-topic").exists();
    });

    test("shows the button on private read-only categories with a writable default subcategory", async function (assert) {
      this.siteSettings.hide_disabled_create_topic_button = false;
      this.siteSettings.default_subcategory_on_read_only_category = true;

      await visit("/c/private-parent");

      assert.dom("#create-topic").exists();
    });

    test("shows the button on private read-only categories with a writable subcategory when default_subcategory_on_read_only_category is disabled", async function (assert) {
      this.siteSettings.hide_disabled_create_topic_button = false;
      this.siteSettings.default_subcategory_on_read_only_category = false;

      await visit("/c/private-parent");

      assert.dom("#create-topic").exists();
    });

    test("shows the button on private read-only categories with a writable nested subcategory", async function (assert) {
      this.siteSettings.hide_disabled_create_topic_button = false;
      this.siteSettings.default_subcategory_on_read_only_category = false;

      await visit("/c/private-grandparent");

      assert.dom("#create-topic").exists();
    });
  }
);
