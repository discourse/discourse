import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeatureWatchedWords from "discourse/admin/components/admin-feature-watched-words";
import { setPrefix } from "discourse/lib/get-url";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

module("Integration | Component | AdminFeatureWatchedWords", function (hooks) {
  setupRenderingTest(hooks);

  test("the download link keeps the site's subfolder", async function (assert) {
    const words = () =>
      response({
        actions: ["require_approval"],
        words: [],
        compiled_regular_expressions: {},
      });
    pretender.get("/admin/customize/watched_words.json", words);
    pretender.get("/forum/admin/customize/watched_words.json", words);
    setPrefix("/forum");
    const tab = { id: "require-approval", name: "Require approval" };

    await render(
      <template><AdminFeatureWatchedWords @tab={{tab}} /></template>
    );

    assert
      .dom(".download-link")
      .hasAttribute(
        "href",
        "/forum/admin/customize/watched_words/action/require_approval/download"
      );
  });
});
