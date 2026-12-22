import { render, settled, waitUntil } from "@ember/test-helpers";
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

    test("the top scrollbar keeps its room when nothing overflows", async function (assert) {
      await render(
        <template>
          <div style="width: 300px">
            <HorizontalScrollSyncWrapper>
              <div style="width: 100px; height: 5000px"></div>
            </HorizontalScrollSyncWrapper>
          </div>
        </template>
      );

      assert
        .dom(".horizontal-scroll-sync__fake-content")
        .hasStyle({ height: "12px" });
    });

    module("new navigation on", function (nestedHooks) {
      nestedHooks.beforeEach(function () {
        this.siteSettings.admin_new_navigation = true;
      });

      test("the top scrollbar takes no room when nothing overflows", async function (assert) {
        await render(
          <template>
            <div style="width: 300px">
              <HorizontalScrollSyncWrapper>
                <div style="width: 100px; height: 5000px"></div>
              </HorizontalScrollSyncWrapper>
            </div>
          </template>
        );

        assert
          .dom(".horizontal-scroll-sync__fake-content")
          .hasStyle({ height: "0px" });
      });

      test("the top scrollbar shows when the content is wider", async function (assert) {
        await render(
          <template>
            <div style="width: 300px">
              <HorizontalScrollSyncWrapper>
                <div style="width: 1000px; height: 5000px"></div>
              </HorizontalScrollSyncWrapper>
            </div>
          </template>
        );

        assert
          .dom(".horizontal-scroll-sync__fake-content")
          .hasStyle({ height: "12px", width: "1000px" });
      });

      test("the top scrollbar hides when the content's own scrollbar is in view", async function (assert) {
        await render(
          <template>
            <div style="width: 300px">
              <HorizontalScrollSyncWrapper>
                <div style="width: 1000px; height: 50px"></div>
              </HorizontalScrollSyncWrapper>
            </div>
          </template>
        );
        const fake = document.querySelector(
          ".horizontal-scroll-sync__fake-content"
        );
        await waitUntil(() => fake.style.height === "0px", { timeout: 1000 });

        // a resize syncs the width again without bringing the scrollbar back
        document.querySelector(".horizontal-scroll-sync__content").style.width =
          "280px";
        await nextFrame();
        await settled();

        assert.dom(fake).hasStyle({ height: "0px" });
      });

      test("the top scrollbar shows once short content grows past the viewport", async function (assert) {
        await render(
          <template>
            <div style="width: 300px">
              <HorizontalScrollSyncWrapper>
                <div class="grows" style="width: 1000px; height: 50px"></div>
              </HorizontalScrollSyncWrapper>
            </div>
          </template>
        );
        const fake = document.querySelector(
          ".horizontal-scroll-sync__fake-content"
        );
        await waitUntil(() => fake.style.height === "0px", { timeout: 1000 });

        document.querySelector(".grows").style.height = "5000px";
        await waitUntil(() => fake.style.height === "12px", { timeout: 1000 });

        assert.dom(fake).hasStyle({ height: "12px" });
      });
    });
  }
);
