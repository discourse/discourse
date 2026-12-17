import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import EmptyTopicFilter from "discourse/components/empty-topic-filter";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import { i18n } from "discourse-i18n";

module("Integration | Component | EmptyTopicFilter", function (hooks) {
  setupRenderingTest(hooks);

  test("renders empty state with CTA when viewing topics with available replies", async function (assert) {
    this.currentUser.unified_new_enabled = true;
    const trackingCounts = { newReplies: 5, newTopics: 0 };
    const newListSubset = "topics";
    let actionCalled = false;
    const changeNewListSubset = () => {
      actionCalled = true;
    };

    await render(
      <template>
        <EmptyTopicFilter
          @changeNewListSubset={{changeNewListSubset}}
          @newFilter={{true}}
          @newListSubset={{newListSubset}}
          @trackingCounts={{trackingCounts}}
        />
      </template>
    );

    assert.dom(".empty-state__cta button").exists("CTA button is rendered");
    assert
      .dom(".empty-state__cta button")
      .hasText(/replies/i, "CTA suggests browsing replies");

    await click(".empty-state__cta button");
    assert.true(actionCalled, "action is called when button is clicked");
  });

  test("renders empty state with CTA when viewing replies with available topics", async function (assert) {
    this.currentUser.unified_new_enabled = true;
    const trackingCounts = { newReplies: 0, newTopics: 5 };
    const newListSubset = "replies";
    let actionCalled = false;
    const changeNewListSubset = () => {
      actionCalled = true;
    };

    await render(
      <template>
        <EmptyTopicFilter
          @changeNewListSubset={{changeNewListSubset}}
          @newFilter={{true}}
          @newListSubset={{newListSubset}}
          @trackingCounts={{trackingCounts}}
        />
      </template>
    );

    assert.dom(".empty-state__cta button").exists("CTA button is rendered");
    assert
      .dom(".empty-state__cta button")
      .hasText(/topics/i, "CTA suggests browsing topics");

    await click(".empty-state__cta button");
    assert.true(actionCalled, "action is called when button is clicked");
  });

  test("renders empty state with discovery.latest link when no alternative content available", async function (assert) {
    this.currentUser.unified_new_enabled = true;
    this.trackingCounts = { newReplies: 0, newTopics: 0 };
    this.newListSubset = "topics";
    this.changeNewListSubset = () => {};

    await render(
      <template>
        <EmptyTopicFilter
          @changeNewListSubset={{this.changeNewListSubset}}
          @newFilter={{true}}
          @newListSubset={{this.newListSubset}}
          @trackingCounts={{this.trackingCounts}}
        />
      </template>
    );

    assert.dom(".empty-state__cta button").exists("CTA button is rendered");
    assert
      .dom(".empty-state__cta button")
      .hasText(/latest/i, "CTA links to latest topics");
  });

  test("renders empty state with discovery.latest link when unified_new_view is disabled", async function (assert) {
    this.currentUser.unified_new_enabled = false;
    this.trackingCounts = { newReplies: 5, newTopics: 0 };
    this.newListSubset = "topics";
    this.changeNewListSubset = () => {};

    await render(
      <template>
        <EmptyTopicFilter
          @changeNewListSubset={{this.changeNewListSubset}}
          @newFilter={{true}}
          @newListSubset={{this.newListSubset}}
          @trackingCounts={{this.trackingCounts}}
        />
      </template>
    );

    assert.dom(".empty-state__cta button").exists("CTA button is rendered");
    assert
      .dom(".empty-state__cta button")
      .hasText(/latest/i, "CTA links to latest topics");
  });

  test("renders empty state for unread filter", async function (assert) {
    this.currentUser.unified_new_enabled = false;

    await render(
      <template><EmptyTopicFilter @unreadFilter={{true}} /></template>
    );

    assert.dom(".empty-state").exists("empty state is rendered");
    assert.dom(".empty-state__cta button").exists("CTA button is rendered");
  });

  test("renders new education text when newFilter is true", async function (assert) {
    await render(
      <template>
        <EmptyTopicFilter @newFilter={{true}} @unreadFilter={{false}} />
      </template>
    );

    assert
      .dom(".empty-state__title")
      .hasText(i18n("topics.none.education.new"));
  });

  test("renders unified_new education text when newFilter is true and unified_new_enabled", async function (assert) {
    this.currentUser.unified_new_enabled = true;

    await render(
      <template>
        <EmptyTopicFilter @newFilter={{true}} @unreadFilter={{false}} />
      </template>
    );

    assert
      .dom(".empty-state__title")
      .hasText(i18n("topics.none.education.unified_new"));
  });

  test("renders unread education text when unreadFilter is true", async function (assert) {
    await render(
      <template>
        <EmptyTopicFilter @newFilter={{false}} @unreadFilter={{true}} />
      </template>
    );

    assert
      .dom(".empty-state__title")
      .hasText(i18n("topics.none.education.unread"));
  });

  test("renders generic education text when neither newFilter nor unreadFilter is true", async function (assert) {
    await render(
      <template>
        <EmptyTopicFilter @newFilter={{false}} @unreadFilter={{false}} />
      </template>
    );

    assert
      .dom(".empty-state__title")
      .hasText(i18n("topics.none.education.generic"));
  });

  test("announces its message when the list is empty", async function (assert) {
    const announce = sinon.spy(this.owner.lookup("service:a11y"), "announce");

    await render(<template><EmptyTopicFilter @newFilter={{true}} /></template>);

    assert.true(
      announce.calledWith(i18n("topics.none.education.new"), "polite"),
      "the message on screen is also announced"
    );
  });
});
