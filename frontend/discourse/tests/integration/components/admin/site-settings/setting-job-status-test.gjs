import { tracked } from "@glimmer/tracking";
import { render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import JobStatus from "discourse/admin/components/site-settings/job-status";
import SiteSettingJobStatus from "discourse/admin/components/site-settings/setting-job-status";
import SiteSetting from "discourse/admin/models/site-setting";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import { publishToMessageBus } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

module("Integration | Component | SiteSettingJobStatus", function (hooks) {
  setupRenderingTest(hooks);

  test("the status display shows the status and progress it's given", async function (assert) {
    const status = tracked(null);
    const progress = tracked(null);

    await render(
      <template>
        <JobStatus @progress={{progress.value}} @status={{status.value}} />
      </template>
    );
    assert.dom(".job").doesNotExist("nothing without a job");

    status.value = "enqueued";
    progress.value = "10/100";
    await settled();
    assert
      .dom(".job.desc.site-setting .alert")
      .hasText(i18n("admin.site_settings.job_status.enqueued"));
    assert.dom(".job .progress").hasText("10/100");

    status.value = "completed";
    progress.value = null;
    await settled();
    assert
      .dom(".job .success")
      .hasText(i18n("admin.site_settings.job_status.completed"));
    assert.dom(".job .progress").doesNotExist();
  });

  test("follows the setting's job and keeps its progress on the setting", async function (assert) {
    const setting = SiteSetting.create({
      setting: "default_tags_muted",
      type: "tag_list",
      value: "",
    });
    const channel = "/site_setting/default_tags_muted/process";

    await render(
      <template><SiteSettingJobStatus @setting={{setting}} /></template>
    );
    assert.dom(".job").doesNotExist();
    assert.false(setting.jobRunning);

    await publishToMessageBus(channel, { status: "enqueued", progress: "3/9" });
    assert
      .dom(".job .alert")
      .hasText(i18n("admin.site_settings.job_status.enqueued"));
    assert.dom(".job .progress").hasText("3/9");
    assert.true(setting.jobRunning, "the setting knows the job runs");

    await publishToMessageBus(channel, { status: "completed" });
    assert
      .dom(".job .success")
      .hasText(i18n("admin.site_settings.job_status.completed"));
    assert.false(setting.jobRunning);
  });

  test("a setting without a job doesn't follow one", async function (assert) {
    const setting = SiteSetting.create({
      setting: "title",
      type: "string",
      value: "",
    });

    await render(
      <template><SiteSettingJobStatus @setting={{setting}} /></template>
    );
    await publishToMessageBus("/site_setting/title/process", {
      status: "enqueued",
    });

    assert.false(setting.hasJob);
    assert.dom(".job").doesNotExist();
    assert.strictEqual(setting.jobStatus, null);
  });
});
