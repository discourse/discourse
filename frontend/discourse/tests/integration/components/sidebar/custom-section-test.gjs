import { getOwner } from "@ember/owner";
import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import CustomSection from "discourse/components/sidebar/common/custom-section";
import { setPrefix, withoutPrefix } from "discourse/lib/get-url";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

module("Integration | Component | Sidebar | CustomSection", function (hooks) {
  setupRenderingTest(hooks);

  function buildSection(values) {
    return {
      id: 1,
      title: "Links",
      slug: "links",
      public: false,
      links: values.map((value, index) => ({
        id: index + 1,
        name: value,
        value,
        icon: "link",
        external: false,
      })),
    };
  }

  // The test router is mounted at the root, whatever the prefix.
  function setSubfolder(owner, prefix) {
    const router = owner.lookup("service:router");
    const recognize = router.recognize.bind(router);

    setPrefix(prefix);
    sinon
      .stub(router, "recognize")
      .callsFake((url) => recognize(withoutPrefix(url)));
  }

  test("adds the subfolder to links to forum routes only", async function (assert) {
    setSubfolder(this.owner, "/forum");

    const section = buildSection([
      "/g?is_channel=true",
      "/forum/badges",
      "/shop/cart/items",
      "https://example.com/g",
    ]);

    await render(
      <template><CustomSection @sectionData={{section}} /></template>
    );

    assert
      .dom("[data-link-name='/g?is_channel=true']")
      .hasAttribute("href", "/forum/g?is_channel=true");
    assert
      .dom("[data-link-name='/forum/badges']")
      .hasAttribute(
        "href",
        "/forum/badges",
        "the subfolder is not added twice"
      );
    assert
      .dom("[data-link-name='/shop/cart/items']")
      .hasAttribute("href", "/shop/cart/items", "unknown paths stay as typed");
    assert
      .dom("[data-link-name='https://example.com/g']")
      .hasAttribute("href", "https://example.com/g");
  });

  test("highlights the current page with or without the subfolder", async function (assert) {
    setSubfolder(this.owner, "/forum");
    sinon
      .stub(getOwner(this).lookup("service:router"), "currentURL")
      .get(() => "/badges");

    for (const value of ["/badges", "/forum/badges"]) {
      const section = buildSection([value, "/g"]);

      await render(
        <template><CustomSection @sectionData={{section}} /></template>
      );

      assert
        .dom(`[data-link-name='${value}']`)
        .hasClass("exact-url-match", `${value} is highlighted`);
      assert
        .dom("[data-link-name='/g']")
        .doesNotHaveClass("exact-url-match", "other links are not highlighted");
    }
  });
});
