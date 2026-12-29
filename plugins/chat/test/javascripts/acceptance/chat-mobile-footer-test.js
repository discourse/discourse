import { click, settled, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { AUTO_GROUPS } from "discourse/lib/constants";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

const publicChatLink = ".sidebar-section-link[data-link-name='public-chat']";

acceptance("Chat | Mobile footer for visitors", function (needs) {
  needs.mobileView();
  needs.settings({
    chat_enabled: true,
    enable_public_channels: true,
    chat_allowed_groups: String(AUTO_GROUPS.anonymous_users.id),
    mobile_footer_navigation: true,
    mobile_footer_navigation_tabs: "main|chat",
  });

  test("offers a Menu link when the public Chat tab is removed", async function (assert) {
    await visit("/latest");
    await click(".mobile-tab-bar__menu");

    assert
      .dom(publicChatLink)
      .doesNotExist("the visible Chat tab handles navigation");

    this.owner.lookup("service:site-settings").mobile_footer_navigation_tabs =
      "main";
    await settled();

    assert
      .dom(publicChatLink)
      .hasAttribute("href", "/chat", "the Menu links to public Chat");
  });
});
