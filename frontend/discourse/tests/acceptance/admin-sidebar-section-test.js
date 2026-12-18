import { click, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { AUTO_GROUPS } from "discourse/lib/constants";
import { withPluginApi } from "discourse/lib/plugin-api";
import PreloadStore from "discourse/lib/preload-store";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import {
  acceptance,
  loggedInUser,
  publishToMessageBus,
} from "discourse/tests/helpers/qunit-helpers";
import I18n from "discourse-i18n";

acceptance("Admin Sidebar - Sections", function (needs) {
  needs.user({
    admin: true,
    visibleGroups: [AUTO_GROUPS.admins],
  });

  let _originalTestTranslations;

  needs.hooks.beforeEach(() => {
    _originalTestTranslations = I18n.translations[I18n.locale].js.test;

    I18n.translations[I18n.locale].js.test = {
      ...(_originalTestTranslations || {}),
      plugin_apple: "Apple plugin",
      plugin_monkey: "Monkey plugin",
      plugin_zebra: "Zebra plugin",
      plugin_discourse_prefix: "Discourse Banana plugin",
    };

    PreloadStore.store("visiblePlugins", [
      {
        name: "apple_plugin",
        humanized_name: "Apple plugin",
        enabled: true,
        description: "Apple plugin description",
        admin_route: {
          location: "apple",
          label: "test.plugin_zebra",
          full_location: "adminPlugins.show",
          use_new_show_route: true,
          enabled: true,
        },
      },
      {
        name: "monkey_plugin",
        humanized_name: "Monkey plugin",
        enabled: true,
        description: "Monkey plugin description",
        admin_route: {
          location: "monkey",
          label: "test.plugin_monkey",
          full_location: "adminPlugins.show",
          use_new_show_route: true,
          enabled: true,
        },
      },
      {
        name: "zebra_plugin",
        humanized_name: "Zebra plugin",
        enabled: true,
        description: "Zebra plugin description",
        admin_route: {
          location: "zebra",
          label: "test.plugin_apple",
          full_location: "adminPlugins.show",
          use_new_show_route: true,
          enabled: true,
        },
      },
      {
        name: "banana_plugin",
        humanized_name: "Banana plugin",
        enabled: true,
        description: "Banana plugin description",
        admin_route: {
          location: "banana",
          label: "test.plugin_discourse_prefix",
          full_location: "adminPlugins.show",
          use_new_show_route: true,
          enabled: true,
        },
      },
    ]);

    pretender.get("/admin/config/site_settings.json", () =>
      response({
        site_settings: [],
      })
    );
  });

  needs.hooks.afterEach(() => {
    if (_originalTestTranslations) {
      I18n.translations[I18n.locale].js.test = _originalTestTranslations;
    } else {
      delete I18n.translations[I18n.locale].js.test;
    }
  });

  test("review link is shown in root section and displays badge count", async function (assert) {
    await visit("/admin");

    assert
      .dom(
        ".sidebar-section[data-section-name='admin-root'] .sidebar-section-link[data-link-name='admin_review']"
      )
      .exists("review link is displayed in the root section");

    assert
      .dom(
        ".sidebar-section[data-section-name='admin-root'] .sidebar-section-link[data-link-name='admin_review'] .sidebar-section-link-content-badge"
      )
      .doesNotExist("badge is not shown when there are no pending reviewables");

    await publishToMessageBus(`/reviewable_counts/${loggedInUser().id}`, {
      reviewable_count: 42,
    });

    assert
      .dom(
        ".sidebar-section[data-section-name='admin-root'] .sidebar-section-link[data-link-name='admin_review'] .sidebar-section-link-content-badge"
      )
      .hasText("42 pending", "displays the pending reviewable count");
  });
});

acceptance("Admin Sidebar - Sections - Plugin API", function (needs) {
  needs.user({
    admin: true,
    visibleGroups: [AUTO_GROUPS.admins],
  });

  needs.hooks.beforeEach(() => {
    withPluginApi((api) => {
      api.addAdminSidebarSectionLink("root", {
        name: "test_section_link",
        label: "admin.plugins.title",
        route: "adminPlugins.index",
        icon: "gear",
      });

      api.addAdminSidebarSectionLink("root", {
        name: "test_section_link_no_route_or_href",
        label: "admin.plugins.title",
        icon: "gear",
      });

      api.addAdminSidebarSectionLink("root", {
        name: "test_section_link_no_label_or_text",
        route: "adminPlugins.index",
        icon: "gear",
      });

      api.addAdminSidebarSectionLink("root", {
        name: "test_section_link_invalid_label",
        label: "blahblah.i18n",
        route: "adminPlugins.index",
        icon: "gear",
      });

      api.addCommunitySectionLink(
        {
          name: "primary",
          route: "discovery.unread",
          title: "Link in primary",
          text: "Link in primary",
        },
        false
      );

      api.addCommunitySectionLink(
        {
          name: "secondary",
          route: "discovery.unread",
          title: "Link in secondary",
          text: "Link in secondary",
        },
        true
      );
    });
  });

  test("community section links are added to primary and secondary sections with the plugin API", async function (assert) {
    await visit("/");

    assert
      .dom(
        "#sidebar-section-content-community .sidebar-section-link[data-link-name='primary']"
      )
      .exists();
    assert
      .dom(
        "#sidebar-section-content-community .sidebar-section-link[data-link-name='secondary']"
      )
      .doesNotExist();

    await click(".sidebar-more-section-trigger");

    assert
      .dom(
        "sidebar-more-section-content .sidebar-section-link[data-link-name='primary']"
      )
      .doesNotExist();
    assert
      .dom(
        ".sidebar-more-section-content .sidebar-section-link[data-link-name='secondary']"
      )
      .exists();
  });
});
