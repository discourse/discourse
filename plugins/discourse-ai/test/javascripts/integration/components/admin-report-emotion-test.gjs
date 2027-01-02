import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import AdminReportEmotion from "discourse/plugins/discourse-ai/discourse/components/admin-report-emotion";

module("Integration | Component | AdminReportEmotion", function (hooks) {
  setupRenderingTest(hooks);

  // parity: plugin-ai.pbc.sentiment-report
  test("shows the emotion's counts linking to posts ordered by it", async function (assert) {
    const model = {
      type: "emotion_joy",
      title: "Joy",
      todayCount: 1,
      yesterdayCount: 2,
      lastSevenDaysCount: 3,
      lastThirtyDaysCount: 4,
    };

    await render(<template><AdminReportEmotion @model={{model}} /></template>);

    assert.dom(".admin-report-counters .title").hasText("Joy");
    assert.dom(".today-count").hasText("1");
    assert.dom(".yesterday-count").hasText("2");
    assert.dom(".sevendays-count").hasText("3");
    assert.dom(".thirty-days-count").hasText("4");
    assert
      .dom(".today-count a")
      .hasAttribute(
        "href",
        `/filter?q=activity-after%3A${moment().format("YYYY-MM-DD")}%20order%3Aemotion_joy`,
        "links to today's posts ordered by the emotion"
      );
  });
});
