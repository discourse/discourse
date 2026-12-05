import { render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import { _resetOutletLayoutsForTesting } from "discourse/blocks/block-outlet";
import WelcomeBannerBlock from "discourse/blocks/builtin/welcome-banner";
import WelcomeBanner from "discourse/components/welcome-banner";
import { setupS3CDN } from "discourse/lib/get-url";
import { withPluginApi } from "discourse/lib/plugin-api";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import { i18n } from "discourse-i18n";

module(
  "Integration | Component | WelcomeBanner | Logged in user",
  function (hooks) {
    setupRenderingTest(hooks, { stubRouter: true });

    hooks.afterEach(function () {
      _resetOutletLayoutsForTesting();
    });

    test("hides when enable_welcome_banner is false", async function (assert) {
      this.siteSettings.enable_welcome_banner = false;
      await render(<template><WelcomeBanner /></template>);
      assert.dom(".welcome-banner").doesNotExist("banner is not rendered");
    });

    test("applies the welcome_banner_location CSS class", async function (assert) {
      this.siteSettings.welcome_banner_location = "above_topic_content";
      await render(<template><WelcomeBanner /></template>);
      assert.dom(".welcome-banner.--location-above-topic-content").exists();

      this.siteSettings.welcome_banner_location = "below_site_header";
      await render(<template><WelcomeBanner /></template>);
      assert.dom(".welcome-banner.--location-below-site-header").exists();
    });

    test("renders only at the location matching welcome_banner_location", async function (assert) {
      this.siteSettings.welcome_banner_location = "above_topic_content";
      await render(
        <template>
          <WelcomeBanner @location="above_topic_content" />
          <WelcomeBanner @location="below_site_header" />
        </template>
      );

      assert.dom(".welcome-banner").exists({ count: 1 }, "renders once");
      assert.dom(".welcome-banner.--location-above-topic-content").exists();
    });

    test("renders without @location regardless of welcome_banner_location", async function (assert) {
      this.siteSettings.welcome_banner_location = "below_site_header";
      await render(<template><WelcomeBanner /></template>);

      assert
        .dom(".welcome-banner")
        .exists(
          "a consumer placing the banner itself is not gated on location"
        );
    });

    test("welcome-banner-location value transformer moves the banner", async function (assert) {
      const warnStub = sinon.stub(console, "warn");

      withPluginApi((api) => {
        api.registerValueTransformer(
          "welcome-banner-location",
          () => "discovery-above"
        );
      });

      this.siteSettings.welcome_banner_location = "above_topic_content";
      await render(
        <template>
          <WelcomeBanner @location="above_topic_content" />
          <WelcomeBanner @location="discovery-above" />
        </template>
      );

      assert.dom(".welcome-banner").exists({ count: 1 }, "renders once");
      assert
        .dom(".welcome-banner.--location-discovery-above")
        .exists("renders at the transformed location");
      assert.false(
        warnStub.called,
        "does not warn when a render point claims the location"
      );
    });

    test("warns when no render point claims the effective location", async function (assert) {
      const warnStub = sinon.stub(console, "warn");

      withPluginApi((api) => {
        api.registerValueTransformer(
          "welcome-banner-location",
          () => "nowhere-in-particular"
        );
      });

      await render(
        <template><WelcomeBanner @location="above_topic_content" /></template>
      );

      assert.dom(".welcome-banner").doesNotExist("banner is not rendered");
      assert.true(
        warnStub.args
          .flat()
          .join(" ")
          .includes('no render point for location "nowhere-in-particular"'),
        "warns that the location is unclaimed"
      );
    });

    test("serves welcome_banner_image through the S3 CDN", async function (assert) {
      setupS3CDN(
        "//test.s3-us-west-1.amazonaws.com/site",
        "https://s3-cdn.example.com/site"
      );
      this.siteSettings.welcome_banner_image =
        "//test.s3-us-west-1.amazonaws.com/site/original/1X/banner.png";

      await render(<template><WelcomeBanner /></template>);

      assert
        .dom(".welcome-banner__wrap")
        .hasAttribute(
          "style",
          "background-image:url(https://s3-cdn.example.com/site/original/1X/banner.png);"
        );
    });

    test("shows the logged in user message with the user's username", async function (assert) {
      this.currentUser.previous_visit_at = new Date("2025-01-01");
      await render(<template><WelcomeBanner /></template>);

      assert.dom(".welcome-banner").containsText(
        i18n("welcome_banner.header.logged_in_members", {
          preferred_display_name: "eviltrout",
        }),
        "banner contains the correct message for logged in users with username"
      );
    });

    test("shows the logged in user message with the user's display name", async function (assert) {
      this.currentUser.previous_visit_at = new Date("2025-01-01");
      this.siteSettings.display_name_on_posts = true;
      this.siteSettings.prioritize_username_in_ux = false;

      await render(<template><WelcomeBanner /></template>);

      assert.dom(".welcome-banner").containsText(
        i18n("welcome_banner.header.logged_in_members", {
          preferred_display_name: "Robin Ward",
        }),
        "banner contains the correct message for logged in users with username"
      );

      this.currentUser.name = "<input type='text'></input>Robin Ward";
      await render(<template><WelcomeBanner /></template>);

      assert.dom(".welcome-banner").containsText(
        i18n("welcome_banner.header.logged_in_members", {
          preferred_display_name: "Robin Ward",
        }),
        "banner contains the correct message for logged in users with username"
      );
      assert.dom(".welcome-banner .welcome-banner__title input").doesNotExist();
    });

    test("shows the new member message for users without previous_visit_at", async function (assert) {
      this.currentUser.previous_visit_at = null;
      await render(<template><WelcomeBanner /></template>);

      assert.dom(".welcome-banner").containsText(
        i18n("welcome_banner.header.new_members", {
          preferred_display_name: "eviltrout",
        }),
        "banner contains the correct message for new users"
      );
    });

    test("stands down on the custom homepage while its layout places the welcome banner block", async function (assert) {
      withPluginApi((api) =>
        api.renderBlocks("homepage-blocks", [
          { block: "layout", children: [{ block: WelcomeBannerBlock }] },
        ])
      );
      this.siteSettings.welcome_banner_page_visibility = "all_pages";
      this.owner.lookup("service:router").currentRouteName = "discovery.custom";
      await render(<template><WelcomeBanner /></template>);
      assert
        .dom(".welcome-banner")
        .doesNotExist("the setting-driven banner is replaced");

      _resetOutletLayoutsForTesting();
      await settled();
      assert
        .dom(".welcome-banner")
        .exists("it comes back once no layout places the block");
    });

    test("stays on other pages even when the homepage layout places the welcome banner block", async function (assert) {
      withPluginApi((api) =>
        api.renderBlocks("homepage-blocks", [
          { block: "layout", children: [{ block: WelcomeBannerBlock }] },
        ])
      );
      await render(<template><WelcomeBanner /></template>);
      assert
        .dom(".welcome-banner")
        .exists("other routes keep the setting-driven banner");
    });

    test("stays on the custom homepage when a different outlet places the welcome banner block", async function (assert) {
      withPluginApi((api) =>
        api.renderBlocks("hero-blocks", [
          { block: "layout", children: [{ block: WelcomeBannerBlock }] },
        ])
      );
      this.siteSettings.welcome_banner_page_visibility = "all_pages";
      this.owner.lookup("service:router").currentRouteName = "discovery.custom";
      await render(<template><WelcomeBanner /></template>);
      assert
        .dom(".welcome-banner")
        .exists("only the homepage layout replaces the banner");
    });

    test("uses the welcome_banner.search_placeholder translation for placeholder", async function (assert) {
      await render(<template><WelcomeBanner /></template>);

      assert
        .dom("#welcome-banner-search-input")
        .hasAttribute(
          "placeholder",
          i18n("welcome_banner.search_placeholder"),
          "search input uses the welcome_banner.search_placeholder translation as placeholder"
        );
    });
  }
);

module(
  "Integration | Component | WelcomeBanner | Anonymous user",
  function (hooks) {
    setupRenderingTest(hooks, { anonymous: true, stubRouter: true });

    test("shows the anonymous user message with the site name", async function (assert) {
      this.siteSettings.title = "Test Banner Site";

      await render(<template><WelcomeBanner /></template>);

      assert
        .dom(".welcome-banner")
        .exists("banner is rendered for anonymous users");
      assert.dom(".welcome-banner").containsText(
        i18n("welcome_banner.header.anonymous_members", {
          site_name: "Test Banner Site",
        }),
        "banner contains the correct message for anonymous users"
      );
    });
  }
);
