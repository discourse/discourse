import { visit } from "@ember/test-helpers";
import { test } from "qunit";
import { withPluginApi } from "discourse/lib/plugin-api";
import { setupPluginFeatures } from "discourse/tests/helpers/admin-ia-helpers";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

const ChatActions = <template>
  <@actions.Primary class="test-chat-action" @translatedLabel="Export" />
</template>;

acceptance("Admin - plugin header actions on feature tabs", function (needs) {
  needs.user({ admin: true });
  setupPluginFeatures(needs.hooks);
  needs.pretender((server, helper) => {
    server.get("/admin/config/site_settings.json", () =>
      helper.response({ site_settings: [] })
    );
  });

  test("a plugin's feature shows its header actions on in-place tabs", async function (assert) {
    withPluginApi((api) =>
      api.registerPluginHeaderActionComponent("chat", ChatActions)
    );

    await visit("/admin/features/spaces/chat/settings");

    assert.dom(".test-chat-action").exists({ count: 1 });
  });
});
