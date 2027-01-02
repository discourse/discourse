import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import TopicList from "discourse/components/topic-list/list";
import BulkSelectHelper from "discourse/lib/bulk-select-helper";
import { forceMobile } from "discourse/lib/mobile";
import { withPluginApi } from "discourse/lib/plugin-api";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

module("Integration | Component | TopicListItem", function (hooks) {
  setupRenderingTest(hooks);

  test("checkbox is rendered checked if topic is in selected array", async function (assert) {
    const store = this.owner.lookup("service:store");
    const topics = [
      store.createRecord("topic", { id: 24234 }),
      store.createRecord("topic", { id: 24235 }),
    ];

    const bulkSelectHelper = new BulkSelectHelper(this);
    bulkSelectHelper.toggleBulkSelect();
    bulkSelectHelper.selected.push(topics[0]);

    await render(
      <template>
        <TopicList
          @bulkSelectHelper={{bulkSelectHelper}}
          @canBulkSelect={{true}}
          @topics={{topics}}
        />
      </template>
    );

    const checkboxes = [...document.querySelectorAll("input.bulk-select")];
    assert.dom(checkboxes[0]).isChecked();
    assert.dom(checkboxes[1]).isNotChecked();
  });

  test("topic-list-item-class value transformer", async function (assert) {
    withPluginApi((api) => {
      api.registerValueTransformer(
        "topic-list-item-class",
        ({ value, context }) => {
          if (context.topic.get("foo")) {
            value.push("bar");
          }
          return value;
        }
      );
    });

    const store = this.owner.lookup("service:store");
    const topics = [
      store.createRecord("topic", { id: 1234, foo: true }),
      store.createRecord("topic", { id: 1235, foo: false }),
    ];

    await render(<template><TopicList @topics={{topics}} /></template>);

    assert.dom(".topic-list-item[data-topic-id='1234']").hasClass("bar");
    assert
      .dom(".topic-list-item[data-topic-id='1235']")
      .doesNotHaveClass("bar");
  });

  test("topic-list-item-class transformer receives category context", async function (assert) {
    withPluginApi((api) => {
      api.registerValueTransformer(
        "topic-list-item-class",
        ({ value, context }) => {
          value.push(`cat-${context.category?.id ?? "none"}`);
          return value;
        }
      );
    });

    const store = this.owner.lookup("service:store");
    this.owner.lookup("service:topic-tracking-state").filterCategory =
      store.createRecord("category", { id: 42 });
    const topics = [store.createRecord("topic", { id: 2024 })];

    await render(<template><TopicList @topics={{topics}} /></template>);

    assert.dom(".topic-list-item[data-topic-id='2024']").hasClass("cat-42");
  });

  test("shows unread-by-group-member indicator", async function (assert) {
    const store = this.owner.lookup("service:store");
    const topics = [
      store.createRecord("topic", { id: 1234 }),
      store.createRecord("topic", {
        id: 1235,
        unread_by_group_member: true,
      }),
      store.createRecord("topic", {
        id: 1236,
        unread_by_group_member: false,
      }),
    ];

    await render(<template><TopicList @topics={{topics}} /></template>);

    assert
      .dom(".badge.badge-notification.unread-indicator")
      .exists({ count: 1 });
    assert
      .dom(".topic-list-item[data-topic-id='1235'] .unread-indicator")
      .exists();
  });

  test("topic title is a heading in the mobile layout", async function (assert) {
    forceMobile();

    const store = this.owner.lookup("service:store");
    const topics = [
      store.createRecord("topic", {
        id: 1234,
        fancy_title: "Accessible topic",
        excerpt: "Pinned excerpt",
        pinned: true,
      }),
    ];

    await render(
      <template>
        <TopicList @expandAllPinned={{true}} @topics={{topics}} />
      </template>
    );

    assert
      .dom(".main-link [role='heading'][aria-level='2']")
      .hasText("Accessible topic");
    assert.dom(".main-link .topic-excerpt").exists();
    assert.dom("[role='heading'] .topic-excerpt").doesNotExist();
  });
});
