import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminConfigAreasVideoProviders from "discourse/admin/components/admin-config-areas/video-providers";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { i18n } from "discourse-i18n";

module(
  "Integration | Component | AdminConfigAreas | VideoProviders",
  function (hooks) {
    setupRenderingTest(hooks);

    test("lists seeded and custom providers, runs Test Connection, and hides delete on seeded", async function (assert) {
      pretender.post("/admin/config/video/providers/2/test", () =>
        response({
          ok: true,
          latency_ms: 42,
          message: "Connected to remote transcoder (42ms)",
        })
      );

      this.model = {
        stats: {
          total_assets: 12,
          ready_assets: 10,
          processing_assets: 1,
          failed_assets: 1,
        },
        video_providers: [
          {
            id: -1,
            name: "Official Discourse Hosting",
            adapter: "aws_mediaconvert",
            storage_mode: "discourse_store",
            is_default: true,
            seeded: true,
            source_retention_policy: "delete_after_days",
            source_retention_days: 7,
            assets_count: 10,
          },
          {
            id: 2,
            name: "Self-Hosted FFmpeg",
            adapter: "remote_transcoder",
            storage_mode: "discourse_store",
            is_default: false,
            seeded: false,
            source_retention_policy: "keep_forever",
            assets_count: 2,
          },
        ],
      };

      await render(
        <template>
          <AdminConfigAreasVideoProviders @model={{this.model}} />
        </template>
      );

      assert.dom(".admin-video-providers__row").exists({ count: 2 });
      assert
        .dom(".admin-video-providers__stats .d-stat-tile__value")
        .exists({ count: 4 }, "each count has a tile");
      assert
        .dom('[data-provider-id="-1"] .admin-video-providers__badge.--seeded')
        .exists();
      assert
        .dom('[data-provider-id="-1"]')
        .includesText(
          i18n("admin.config.video.adapters.aws_mediaconvert"),
          "the service is named, not its identifier"
        );
      assert
        .dom('[data-provider-id="-1"]')
        .includesText(
          i18n("admin.config.video.retention.delete_after_days", { count: 7 }),
          "the retention policy is spelled out"
        );
      assert
        .dom('[data-provider-id="2"]')
        .includesText(
          i18n("admin.config.video.retention.keep_forever"),
          "a policy without a number of days reads on its own"
        );
      assert
        .dom('[data-provider-id="-1"] .admin-video-providers__delete-btn')
        .doesNotExist("seeded provider cannot be deleted");
      assert
        .dom('[data-provider-id="2"] .admin-video-providers__delete-btn')
        .exists();

      await click('[data-provider-id="2"] .admin-video-providers__test-btn');
      assert
        .dom('[data-provider-id="2"] .admin-video-providers__test-result.is-ok')
        .includesText("Connected to remote transcoder (42ms)");
    });

    test("shows whether videos go to a provider, and switches it", async function (assert) {
      const requests = [];
      pretender.put(
        "/admin/site_settings/video_platform_enabled",
        (request) => {
          requests.push(request.requestBody);
          return response({});
        }
      );
      this.siteSettings.video_platform_enabled = false;
      const model = { stats: {}, video_providers: [] };

      await render(
        <template><AdminConfigAreasVideoProviders @model={{model}} /></template>
      );

      assert
        .dom(".admin-video-providers__enabled")
        .hasAria("checked", "false", "the switch shows the setting is off");
      assert
        .dom(".admin-video-providers__status-hint")
        .exists("what being off means is spelled out");

      await click(".admin-video-providers__enabled");

      assert.deepEqual(
        requests,
        ["video_platform_enabled=true"],
        "the setting is saved"
      );
      assert
        .dom(".admin-video-providers__enabled")
        .hasAria("checked", "true", "the switch shows the setting is on");
      assert
        .dom(".admin-video-providers__status-hint")
        .doesNotExist("the hint is gone");
    });
  }
);
