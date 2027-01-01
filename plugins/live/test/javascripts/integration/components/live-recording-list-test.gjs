import { click, findAll, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import LiveRecordingList from "discourse/plugins/live/admin/components/live-recording-list";

const recording = (id, attrs = {}) => ({
  id,
  room_name: `Room ${id}`,
  status: "complete",
  ...attrs,
});

module("Integration | Component | LiveRecordingList", function (hooks) {
  setupRenderingTest(hooks);

  // parity: plugin-live.recordings.load-more
  test("loads older recordings below the ones shown", async function (assert) {
    let offset;
    pretender.get("/admin/plugins/live/recordings.json", (request) => {
      offset = request.queryParams.offset;
      return response({ recordings: [recording(3)], has_more: false });
    });
    const model = {
      recordings: [
        recording(1, { duration_ms: 3725000 }),
        recording(2, { duration_ms: 65000 }),
      ],
      has_more: true,
      last_webhook_at: "2026-12-01T10:00:00Z",
    };

    await render(<template><LiveRecordingList @model={{model}} /></template>);
    assert.dom(".live-recordings__duration").exists({ count: 2 });
    assert.deepEqual(
      findAll(".live-recordings__duration").map((cell) =>
        cell.textContent.trim().split(/\s+/).at(-1)
      ),
      ["1:02:05", "1:05"]
    );

    await click(".live-recordings__load-more");

    assert.strictEqual(offset, "2");
    assert.dom(".live-recordings__room").exists({ count: 3 });
    assert.dom(".live-recordings__load-more").doesNotExist();
  });
});
