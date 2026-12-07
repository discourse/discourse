import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminVideoProviderForm from "discourse/admin/components/admin-video-provider-form";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import formKit from "discourse/tests/helpers/form-kit-helper";

const ADAPTERS = [
  {
    name: "remote_transcoder",
    storage_mode: "discourse_store",
    config_schema: [
      { key: "worker_url", type: "url", required: true },
      { key: "max_height", type: "integer", default: 1080 },
      { key: "video_codecs", type: "array", default: ["h264"] },
      { key: "storyboard_enabled", type: "boolean", default: true },
    ],
    credential_fields: [{ key: "shared_secret", required: true, secret: true }],
  },
  {
    name: "from_a_plugin",
    storage_mode: "provider_managed",
    config_schema: [
      {
        key: "plugin_tier",
        type: "string",
        required: true,
        default: "small",
        choices: ["small", "big"],
      },
    ],
    credential_fields: [],
  },
];

function provider(attrs = {}) {
  return {
    id: 7,
    name: "Homelab",
    adapter: "remote_transcoder",
    enabled: true,
    is_default: false,
    seeded: false,
    config: {
      worker_url: "https://worker.example.com",
      video_codecs: ["h264", "av1"],
      storyboard_enabled: false,
    },
    configured_credential_keys: ["shared_secret"],
    source_retention_policy: "keep_forever",
    source_retention_days: null,
    backup_to_store: false,
    credit_allocation: { monthly_encoded_minutes: 500 },
    ...attrs,
  };
}

module("Integration | Component | AdminVideoProviderForm", function (hooks) {
  setupRenderingTest(hooks, { stubRouter: true });

  test("the webhook address is shown for a service that sends webhooks", async function (assert) {
    const adapters = [
      { ...ADAPTERS[0], capabilities: { webhooks: true } },
      { ...ADAPTERS[1], capabilities: { webhooks: false } },
    ];
    const model = provider({
      webhook_url: "https://forum.example.com/videos/webhooks/7",
    });

    await render(
      <template>
        <AdminVideoProviderForm @adapters={{adapters}} @provider={{model}} />
      </template>
    );

    assert
      .dom(".admin-video-provider-form__webhook-url code")
      .hasText(
        "https://forum.example.com/videos/webhooks/7",
        "its address is there to be copied"
      );

    await formKit().field("adapter").select("from_a_plugin");

    assert
      .dom(".admin-video-provider-form__webhook-url")
      .doesNotExist("a service that sends none is shown no address");
  });

  test("saved config is shown in the control that fits its type", async function (assert) {
    const model = provider();

    await render(
      <template>
        <AdminVideoProviderForm @adapters={{ADAPTERS}} @provider={{model}} />
      </template>
    );

    assert
      .form()
      .field("config.video_codecs")
      .hasValue("h264, av1", "an array is shown as a comma-separated list");
    assert
      .form()
      .field("config.storyboard_enabled")
      .hasValue(false, "a boolean saved as false is unchecked");
    assert
      .form()
      .field("config.max_height")
      .hasValue("1080", "a setting never saved shows the adapter's default");
  });

  test("submitting sends typed values and a zero allowance", async function (assert) {
    const model = provider();
    let payload;
    let destination;
    this.owner.lookup("service:router").transitionTo = (route) =>
      (destination = route);
    pretender.put("/admin/config/video/providers/7", (request) => {
      payload = JSON.parse(request.requestBody).video_provider;
      return response({ video_provider: model });
    });

    await render(
      <template>
        <AdminVideoProviderForm @adapters={{ADAPTERS}} @provider={{model}} />
      </template>
    );
    await formKit().field("monthly_encoded_minutes").fillIn("0");
    await formKit().submit();

    assert.false(
      payload.config.storyboard_enabled,
      "a boolean stays a boolean"
    );
    assert.deepEqual(
      payload.credit_allocation,
      { monthly_encoded_minutes: 0 },
      "an allowance of zero is sent so a previous one can be lifted"
    );
    assert.deepEqual(
      payload.credentials,
      {},
      "a stored credential left blank is not sent"
    );
    assert.strictEqual(
      destination,
      "adminConfig.video.index",
      "the admin is taken back to the list of providers"
    );
  });

  test("a stored credential is optional and a missing one is required", async function (assert) {
    const model = provider({ configured_credential_keys: [] });

    await render(
      <template>
        <AdminVideoProviderForm @adapters={{ADAPTERS}} @provider={{model}} />
      </template>
    );
    await formKit().submit();

    assert
      .form()
      .hasErrors(
        { "Shared secret": "Required" },
        "the missing credential blocks the save"
      );
  });

  test("a provider managed by the hosting keeps its service and credentials", async function (assert) {
    const model = provider({ id: -1, seeded: true });

    await render(
      <template>
        <AdminVideoProviderForm @adapters={{ADAPTERS}} @provider={{model}} />
      </template>
    );

    assert.form().field("adapter").isDisabled("the service cannot be changed");
    assert
      .form()
      .field("credentials.shared_secret")
      .doesNotExist("credentials are not editable");
    assert.form().field("config.worker_url").exists("config stays editable");
  });

  test("settings without a translation fall back to their key", async function (assert) {
    const model = provider();

    await render(
      <template>
        <AdminVideoProviderForm @adapters={{ADAPTERS}} @provider={{model}} />
      </template>
    );
    await formKit().field("adapter").select("from_a_plugin");

    assert
      .form()
      .field("config.plugin_tier")
      .hasTitle("plugin_tier", "the setting's key is its title");
    assert.deepEqual(
      formKit().field("config.plugin_tier").options(),
      ["small", "big"],
      "the choices are offered"
    );
    assert
      .form()
      .field("config.worker_url")
      .doesNotExist("the previous service's settings are gone");
  });
});
