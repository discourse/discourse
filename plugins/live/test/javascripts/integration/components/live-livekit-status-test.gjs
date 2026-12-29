import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import LiveLivekitStatus from "discourse/plugins/live/admin/components/live-livekit-status";

const status = (overrides = {}) => ({
  configured: false,
  settings: {
    url_present: false,
    api_key_present: true,
    api_secret_present: true,
    policy: "enabled",
  },
  last_probe: null,
  rooms: [],
  ...overrides,
});

module("Integration | Component | LiveLivekitStatus", function (hooks) {
  setupRenderingTest(hooks);

  // parity: plugin-live.dashboard.livekit-status
  test("lists the missing LiveKit settings and re-probes on refresh", async function (assert) {
    pretender.get("/admin/plugins/live/livekit/status.json", () =>
      response(status())
    );
    pretender.post("/admin/plugins/live/livekit/probe.json", () =>
      response(
        status({
          configured: true,
          settings: {
            url_present: true,
            api_key_present: true,
            api_secret_present: true,
            policy: "enabled",
          },
          last_probe: { ok: true, checked_at: new Date().toISOString() },
        })
      )
    );

    await render(<template><LiveLivekitStatus /></template>);

    assert
      .dom(".live-livekit-status__check.--error")
      .includesText("live_livekit_url", "names the missing setting");

    await click(".live-livekit-status__refresh");

    assert
      .dom(".live-livekit-status__check.--error")
      .doesNotExist("configured after the probe");
    assert
      .dom(".live-livekit-status__checks")
      .includesText("Last connectivity check passed");
  });

  // parity: plugin-live.dashboard.livekit-status.ingress
  test("reports the ingress check", async function (assert) {
    const checks = [
      { ok: true, latency_ms: 12, active_count: 2 },
      { ok: false, error: "timeout" },
    ];
    pretender.get("/admin/plugins/live/livekit/status.json", () =>
      response(status({ configured: true, ingress_check: checks[0] }))
    );
    pretender.post("/admin/plugins/live/livekit/probe.json", () =>
      response(status({ configured: true, ingress_check: checks[1] }))
    );

    await render(<template><LiveLivekitStatus /></template>);

    assert
      .dom(".live-livekit-status__checks")
      .includesText("Ingress reachable in 12 ms — 2 active ingresses");

    await click(".live-livekit-status__refresh");

    assert
      .dom(".live-livekit-status__checks")
      .includesText("Ingress check failed: timeout");
  });

  // parity: plugin-live.dashboard.livekit-status.hidden
  test("stays hidden when LiveKit is untouched", async function (assert) {
    pretender.get("/admin/plugins/live/livekit/status.json", () =>
      response(
        status({
          settings: {
            url_present: false,
            api_key_present: false,
            api_secret_present: false,
            policy: "disabled",
          },
        })
      )
    );

    await render(<template><LiveLivekitStatus /></template>);

    assert.dom(".live-livekit-status").doesNotExist();
  });
});
