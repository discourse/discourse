import { render, waitUntil } from "@ember/test-helpers";
import { module, test } from "qunit";
import HorizontalScrollSyncWrapper from "discourse/components/horizontal-scroll-sync-wrapper";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

const nextFrame = () =>
  new Promise((resolve) => requestAnimationFrame(resolve));

module(
  "Integration | Component | HorizontalScrollSyncWrapper",
  function (hooks) {
    setupRenderingTest(hooks);

    // parity: email.logs.top-scrollbar-after-load
    // parity: users.list.top-scrollbar-after-load
    test("shows the top scrollbar when rows arrive after the first render", async function (assert) {
      await render(
        <template>
          <div style="width: 300px">
            <HorizontalScrollSyncWrapper>
              <div class="rows" style="width: 100px; height: 50px"></div>
            </HorizontalScrollSyncWrapper>
          </div>
        </template>
      );
      // let the first intersection and resize callbacks run on the short list
      await nextFrame();
      await nextFrame();

      const rows = document.querySelector(".rows");
      rows.style.width = "1000px";
      rows.style.height = "5000px";
      const fake = document.querySelector(
        ".horizontal-scroll-sync__fake-content"
      );
      await waitUntil(() => fake.style.width === "1000px", { timeout: 1000 });

      assert.dom(fake).hasStyle({ height: "12px", width: "1000px" });
    });
  }
);
