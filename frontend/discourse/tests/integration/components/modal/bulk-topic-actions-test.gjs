import { getOwner } from "@ember/owner";
import { click, render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import BulkTopicActions from "discourse/components/modal/bulk-topic-actions";
import ModalContainer from "discourse/components/modal-container";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, {
  middlewareRateLimit,
  response,
} from "discourse/tests/helpers/create-pretender";
import { i18n } from "discourse-i18n";

const CHUNK_SIZE = 30;
const TOPIC_COUNT = 2 * CHUNK_SIZE + 1;

function withoutMarkup(key, count) {
  return i18n(key, { count }).replace(/<\/?b>/g, "");
}

async function runWithErrors(owner, errors) {
  pretender.put("/topics/bulk", () => response({ topic_ids: [1], errors }));

  await render(<template><ModalContainer /></template>);

  owner.lookup("service:modal").show(BulkTopicActions, {
    model: {
      action: "reset-bump-dates",
      title: "Reset bump dates",
      showFooter: true,
      bulkSelectHelper: {
        selected: [{ id: 1 }, { id: 2 }],
        toggleBulkSelect: () => {},
      },
    },
  });
  await settled();

  await click("#bulk-topics-confirm");
}

module(
  "Integration | Component | Modal | bulk-topic-actions",
  function (hooks) {
    setupRenderingTest(hooks);

    test("reports what a partially applied bulk action did and did not change", async function (assert) {
      const selected = Array.from({ length: TOPIC_COUNT }, (_, i) => ({
        id: i + 1,
      }));

      let requestCount = 0;
      pretender.put("/topics/bulk", () => {
        requestCount++;
        if (requestCount === 1) {
          return response({
            topic_ids: selected.slice(0, CHUNK_SIZE).map((topic) => topic.id),
          });
        }
        return middlewareRateLimit(60);
      });

      await render(<template><ModalContainer /></template>);

      getOwner(this)
        .lookup("service:modal")
        .show(BulkTopicActions, {
          model: {
            action: "reset-bump-dates",
            title: "Reset bump dates",
            showFooter: true,
            bulkSelectHelper: { selected, toggleBulkSelect: () => {} },
          },
        });
      await settled();

      await click("#bulk-topics-confirm");

      assert.strictEqual(
        requestCount,
        2,
        "it stops sending chunks after the first failure"
      );
      assert
        .dom(".topic-bulk-actions-modal__errors")
        .includesText(
          withoutMarkup("topics.bulk.completed_count", CHUNK_SIZE),
          "the applied topics are reported"
        );
      assert
        .dom(".topic-bulk-actions-modal__errors")
        .includesText(
          withoutMarkup("topics.bulk.not_completed", CHUNK_SIZE),
          "the failed topics are reported"
        );
      assert
        .dom(".topic-bulk-actions-modal__errors")
        .includesText(
          withoutMarkup(
            "topics.bulk.skipped_count",
            TOPIC_COUNT - 2 * CHUNK_SIZE
          ),
          "the topics that were never tried are reported"
        );
    });

    test("renders links in server error messages", async function (assert) {
      await runWithErrors(getOwner(this), {
        "This title has already been used by <a href='/t/recipe/437'>another topic</a>.": 1,
      });

      assert
        .dom(".topic-bulk-actions-modal__errors li a[href='/t/recipe/437']")
        .hasText("another topic", "the link is rendered");
      assert
        .dom(".topic-bulk-actions-modal__errors li")
        .doesNotIncludeText("<a", "the markup is not shown as text");
    });

    test("sanitizes server error messages", async function (assert) {
      await runWithErrors(getOwner(this), {
        "<img src=x onerror='window.__bulkXss=1'><script>window.__bulkXss=1</script><a href='javascript:alert(1)' onclick='alert(1)'>bad</a><iframe src='/'></iframe>": 1,
      });

      assert.dom(".topic-bulk-actions-modal__errors li").exists();
      assert
        .dom(".topic-bulk-actions-modal__errors script")
        .doesNotExist("scripts are removed");
      assert
        .dom(".topic-bulk-actions-modal__errors iframe")
        .doesNotExist("iframes are removed");
      assert
        .dom(".topic-bulk-actions-modal__errors [onerror]")
        .doesNotExist("event handlers are removed");
      assert
        .dom(".topic-bulk-actions-modal__errors [onclick]")
        .doesNotExist("event handlers are removed");
      assert
        .dom(".topic-bulk-actions-modal__errors a[href^='javascript']")
        .doesNotExist("script links are removed");
      assert.strictEqual(window.__bulkXss, undefined, "nothing ran");
    });
  }
);
