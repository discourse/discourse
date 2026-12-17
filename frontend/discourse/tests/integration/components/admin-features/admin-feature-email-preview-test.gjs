import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeatureEmailPreview from "discourse/admin/components/admin-feature-email-preview";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

module("Integration | Component | AdminFeatureEmailPreview", function (hooks) {
  setupRenderingTest(hooks);

  test("previews the current user's digest", async function (assert) {
    pretender.get("/admin/email/preview-types.json", () =>
      response({ message_types: [], email_templates: [], branding_themes: [] })
    );
    pretender.get("/admin/email/preview.json", ({ queryParams }) => {
      assert.step(`${queryParams.email_type} ${queryParams.username}`);
      return response({
        html_content: "<p>Digest</p>",
        text_content: "Digest",
      });
    });

    await render(<template><AdminFeatureEmailPreview /></template>);
    assert.dom(".email-preview").exists();
    assert.verifySteps([`digest ${this.currentUser.username}`]);
  });
});
