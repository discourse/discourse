import { getOwner } from "@ember/owner";
import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, {
  parsePostData,
  response,
} from "discourse/tests/helpers/create-pretender";
import dSelect from "discourse/tests/helpers/d-select-helper";
import formKit from "discourse/tests/helpers/form-kit-helper";
import { i18n } from "discourse-i18n";
import ChatIncomingWebhookEditForm from "discourse/plugins/chat/admin/components/chat-incoming-webhook-edit-form";
import ChatFabricators from "discourse/plugins/chat/discourse/lib/fabricators";

const CHANNEL = "[data-name='chat_channel_id'] .d-select";

module("Component | <ChatIncomingWebhookEditForm />", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.siteSettings.enable_new_select_controls = true;

    const fabricators = new ChatFabricators(getOwner(this));
    this.channels = [
      fabricators.channel({ id: 11, title: "Night rides" }),
      fabricators.channel({ id: 22, title: "Telescopes" }),
    ];
  });

  test("a new webhook asks for a channel", async function (assert) {
    await render(
      <template>
        <ChatIncomingWebhookEditForm @chatChannels={{this.channels}} />
      </template>
    );

    assert.dSelect(CHANNEL).hasNoSelection();
    assert
      .dom(`${CHANNEL} [role='combobox']`)
      .hasAttribute("placeholder", i18n("chat.channel_select.placeholder"))
      .hasAttribute("aria-required", "true");

    await dSelect(CHANNEL).open();
    assert.dom("[role='option'].--none").doesNotExist("none can't be saved");
    await dSelect(CHANNEL).close();

    await formKit().submit();
    assert.form().field("chat_channel_id").hasError("Required");
  });

  test("saves the picked channel", async function (assert) {
    let payload;
    pretender.put("/admin/plugins/chat/hooks/7", (request) => {
      payload = parsePostData(request.requestBody);
      return response({});
    });
    const webhook = {
      id: 7,
      name: "Ride alerts",
      chat_channel: this.channels[0],
    };

    await render(
      <template>
        <ChatIncomingWebhookEditForm
          @chatChannels={{this.channels}}
          @webhook={{webhook}}
        />
      </template>
    );

    assert.dSelect(CHANNEL).hasValue("11");
    assert.dom(`${CHANNEL} .chat-channel-name`).hasText("Night rides");
    assert
      .dom(`${CHANNEL} .chat-channel-icon`)
      .exists("the held channel keeps its icon");

    await dSelect(CHANNEL).search("telesc");
    assert.dSelect(CHANNEL).hasOptions(["22"]);
    await dSelect(CHANNEL).select(22);
    await formKit().submit();

    assert.strictEqual(payload.chat_channel_id, "22");
  });
});
