import { getOwner } from "@ember/owner";
import { click, find, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import PinnedButton from "discourse/components/pinned-button";
import PinnedOptions from "discourse/components/pinned-options";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import { i18n } from "discourse-i18n";

module("Integration | Component | PinnedOptions", function (hooks) {
  setupRenderingTest(hooks);

  test("unpinning", async function (assert) {
    this.siteSettings.automatically_unpin_topics = false;

    const store = getOwner(this).lookup("service:store");
    this.topic = store.createRecord("topic", {
      id: 1234,
      title: "Qunit Test Topic",
      deleted_at: new Date(),
      pinned: true,
    });

    await render(
      <template>
        <PinnedOptions @topic={{this.topic}} @value={{this.topic.pinned}} />
      </template>
    );

    assert.dom(".pinned-options-trigger-btn .d-button-label").hasText("Pinned");

    await click(".pinned-options-trigger-btn");

    await click('[data-pinned-state="unpinned"]');

    assert.false(this.topic.pinned, "topic should be unpinned");
    assert.true(this.topic.unpinned, "topic should be marked as unpinned");
  });

  test("pinning", async function (assert) {
    this.siteSettings.automatically_unpin_topics = false;

    const store = getOwner(this).lookup("service:store");
    this.topic = store.createRecord("topic", {
      id: 1234,
      title: "Qunit Test Topic",
      deleted_at: new Date(),
      pinned: false,
      unpinned: true,
    });

    await render(
      <template>
        <PinnedOptions @topic={{this.topic}} @value={{this.topic.pinned}} />
      </template>
    );

    assert
      .dom(".pinned-options-trigger-btn .d-button-label")
      .hasText("Unpinned");

    await click(".pinned-options-trigger-btn");

    await click('[data-pinned-state="pinned"]');

    assert.true(this.topic.pinned, "topic is pinned");
    assert.false(this.topic.unpinned, "topic isn't unpinned");
  });
});

module(
  "Integration | Component | PinnedOptions - new select controls",
  function (hooks) {
    setupRenderingTest(hooks);

    const PIN = ".pinned-options-trigger-btn";

    hooks.beforeEach(function () {
      this.siteSettings.enable_new_select_controls = true;
      this.siteSettings.automatically_unpin_topics = false;

      this.buildTopic = (attrs) =>
        getOwner(this)
          .lookup("service:store")
          .createRecord("topic", {
            id: 1234,
            title: "Qunit Test Topic",
            ...attrs,
          });
    });

    test("pins and unpins", async function (assert) {
      const topic = this.buildTopic({ pinned: true });

      await render(
        <template>
          <PinnedOptions @topic={{topic}} @value={{topic.pinned}} />
        </template>
      );

      assert.dSelect(PIN).hasLabel("Pinned");
      assert
        .dom(PIN)
        .hasAria("label", new RegExp(i18n("topic_statuses.pin_label")));

      await dSelect(PIN).open();

      assert
        .dom(dSelect(PIN).optionElement("unpinned"))
        .includesText(i18n("topic_statuses.unpinned.help"));

      await dSelect(PIN).select("unpinned");

      assert.false(topic.pinned);
      assert.dom(`${PIN} .d-icon-thumbtack.unpinned`).exists();

      await dSelect(PIN).select("pinned");

      assert.true(topic.pinned);
    });

    test("names a topic pinned globally", async function (assert) {
      const topic = this.buildTopic({ pinned: true, pinned_globally: true });

      await render(
        <template>
          <PinnedOptions @topic={{topic}} @value={{topic.pinned}} />
        </template>
      );

      assert
        .dSelect(PIN)
        .hasLabel(i18n("topic_statuses.pinned_globally.title"));
    });

    test("keeps its label on one line beside a long reason", async function (assert) {
      const topic = this.buildTopic({ pinned: true, pinned_globally: true });

      await render(
        <template>
          <div id="topic-footer-buttons" style="width: 360px">
            <PinnedButton
              class="--alone"
              @pinned={{topic.pinned}}
              @topic={{topic}}
            />
            <PinnedButton
              class="--with-reason"
              @appendReason={{true}}
              @pinned={{topic.pinned}}
              @topic={{topic}}
            />
          </div>
        </template>
      );

      const alone = find(`.--alone ${PIN}`).getBoundingClientRect();
      const withReason = find(`.--with-reason ${PIN}`).getBoundingClientRect();
      assert.deepEqual(
        [withReason.width, withReason.height],
        [alone.width, alone.height],
        "the reason beside it doesn't squeeze the trigger"
      );
    });

    test("shows only its icon on a small screen", async function (assert) {
      sinon
        .stub(getOwner(this).lookup("service:capabilities"), "viewport")
        .value({ sm: false });
      const topic = this.buildTopic({ pinned: true });

      await render(
        <template>
          <PinnedButton @pinned={{topic.pinned}} @topic={{topic}} />
        </template>
      );

      assert.dom(PIN).hasNoText();
      assert.dom(`${PIN} .d-icon-thumbtack`).exists();
    });
  }
);
