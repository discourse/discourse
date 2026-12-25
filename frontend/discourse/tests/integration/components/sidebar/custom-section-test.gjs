import { getOwner } from "@ember/owner";
import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import CustomSection from "discourse/components/sidebar/common/custom-section";
import { setPrefix } from "discourse/lib/get-url";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

module("Integration | Component | Sidebar | CustomSection", function (hooks) {
  setupRenderingTest(hooks);

  test("highlights the current page with or without the subfolder", async function (assert) {
    setPrefix("/forum");
    sinon
      .stub(getOwner(this).lookup("service:router"), "currentURL")
      .get(() => "/leaderboard");

    for (const value of ["/leaderboard", "/forum/leaderboard"]) {
      const section = {
        id: 1,
        title: "Links",
        slug: "links",
        public: false,
        links: [value, "/forum/map"].map((url, index) => ({
          id: index + 1,
          name: url,
          value: url,
          icon: "link",
          external: false,
        })),
      };

      await render(
        <template><CustomSection @sectionData={{section}} /></template>
      );

      assert
        .dom(`[data-link-name='${value}']`)
        .hasClass("exact-url-match", `${value} is highlighted`)
        .hasAttribute("href", value, "the link keeps its address");
      assert
        .dom("[data-link-name='/forum/map']")
        .doesNotHaveClass("exact-url-match", "other links are not highlighted");
    }
  });
});
