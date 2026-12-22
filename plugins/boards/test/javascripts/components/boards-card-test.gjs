import { getOwner } from "@ember/owner";
import {
  click,
  render,
  settled,
  triggerEvent,
  triggerKeyEvent,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import DMenus from "discourse/float-kit/components/d-menus";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import { centerOf } from "discourse/tests/helpers/ui-kit/drag-and-drop-helper";
import BoardsCard from "discourse/plugins/boards/discourse/components/boards-card";
import BoardsFabricators from "discourse/plugins/boards/discourse/lib/fabricators";

module("Integration | Component | BoardsCard", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.fabricators = new BoardsFabricators(getOwner(this));
    this.card = this.fabricators.card();
    this.board = this.fabricators.board();
    this.card.board_id = this.board.id;
  });

  test("renders basic card", async function (assert) {
    await render(
      <template>
        <BoardsCard @board={{this.board}} @card={{this.card}} />
      </template>
    );
    assert.dom(".discourse-boards-card").exists();
    assert.dom(".discourse-boards-card__title").hasText(this.card.title);
  });

  test("renders a floater card's Unicode title", async function (assert) {
    this.card.title = "Launch :rocket:";
    this.card.unicode_title = "Launch 🚀";

    await render(
      <template>
        <BoardsCard @board={{this.board}} @card={{this.card}} />
      </template>
    );

    assert.dom(".discourse-boards-card__title").hasText("Launch 🚀");
  });

  test("renders stored inline onebox data for a floater card", async function (assert) {
    this.card.title = "https://github.com/discourse/discourse/pull/42462";
    this.card.inline_onebox_data = {
      url: this.card.title,
      title: "FEATURE: Add ProseMirror tab support",
      css_class: "--gh-status-approved",
    };

    await render(
      <template>
        <BoardsCard @board={{this.board}} @card={{this.card}} />
      </template>
    );

    assert
      .dom(".discourse-boards-card__title a.inline-onebox")
      .hasAttribute("href", this.card.title)
      .hasAttribute("target", "_blank")
      .hasClass("--gh-status-approved")
      .hasText("FEATURE: Add ProseMirror tab support");
  });

  test("renders a topic card's Unicode title", async function (assert) {
    this.card = this.fabricators.card({
      topic: {
        id: 42,
        title: "Topic :rocket:",
        unicode_title: "Topic 🚀",
      },
    });

    await render(
      <template>
        <BoardsCard @board={{this.board}} @card={{this.card}} />
      </template>
    );

    assert
      .dom(".discourse-boards-card__title.discourse-boards-card__title--topic")
      .hasText("Topic");
    assert
      .dom('.discourse-boards-card__title--topic img.emoji[title="rocket"]')
      .exists();
  });

  test("unescapes emoji shortcodes remaining in a topic card's Unicode title", async function (assert) {
    this.card = this.fabricators.card({
      topic: {
        id: 42,
        title: "Funny topic :joy:",
        unicode_title: "Funny topic :joy:",
      },
    });

    await render(
      <template>
        <BoardsCard @board={{this.board}} @card={{this.card}} />
      </template>
    );

    assert
      .dom('.discourse-boards-card__title--topic img.emoji[title="joy"]')
      .exists();
  });

  test("escapes topic card titles before unescaping emoji", async function (assert) {
    this.card = this.fabricators.card({
      topic: {
        id: 42,
        title: '<img src=x data-dangerous="true"> :joy:',
      },
    });

    await render(
      <template>
        <BoardsCard @board={{this.board}} @card={{this.card}} />
      </template>
    );

    assert.dom('[data-dangerous="true"]').doesNotExist();
    assert
      .dom('.discourse-boards-card__title--topic img.emoji[title="joy"]')
      .exists();
    assert
      .dom(".discourse-boards-card__title--topic")
      .includesText('<img src=x data-dangerous="true">');
  });

  test("suppresses column tags on floater cards", async function (assert) {
    this.card.tags = [
      { id: 1, name: "todo", slug: "todo" },
      { id: 2, name: "unrelated", slug: "unrelated" },
    ];
    this.columnTags = ["todo"];

    await render(
      <template>
        <BoardsCard
          @board={{this.board}}
          @card={{this.card}}
          @columnTags={{this.columnTags}}
        />
      </template>
    );

    assert.dom(".discourse-boards-card__tags").hasText("unrelated");
    assert.dom(".discourse-boards-card__tags").doesNotContainText("todo");
  });
});

module("Integration | Component | BoardsCard | Labels", function (hooks) {
  setupRenderingTest(hooks);

  const LABELS = ".discourse-boards-card__labels";
  const LABEL = `${LABELS} .discourse-boards-label`;

  hooks.beforeEach(function () {
    this.keyValueStore = this.owner.lookup("service:key-value-store");
    this.keyValueStore.removeItem("boards_labels_expanded");
    this.fabricators = new BoardsFabricators(getOwner(this));
    this.board = this.fabricators.board({
      show_tags: true,
      labels: [
        { tag_id: 1, tag_name: "urgent", color: "F87168", text: "Hot" },
        { tag_id: 2, tag_name: "Blocked", color: "FCA700", text: null },
      ],
    });
    this.topicCard = (tags) =>
      this.fabricators.card({ topic: { id: 42, title: "Ship it", tags } });
  });

  test("renders matching labels in board order with their color", async function (assert) {
    this.card = this.topicCard(["blocked", "other", "urgent"]);

    await render(
      <template>
        <BoardsCard @board={{this.board}} @card={{this.card}} />
      </template>
    );

    const labels = [...document.querySelectorAll(LABEL)];
    assert.deepEqual(
      labels.map((label) => label.textContent.trim()),
      ["Hot", "Blocked"],
      "follows the board's label order and falls back to the tag name"
    );
    assert
      .dom(labels[0])
      .hasAttribute("style", "--discourse-boards-label-color: #F87168")
      .hasAttribute("title", "Hot");
    assert.dom(labels[0]).doesNotHaveClass("discourse-tag");
  });

  test("hides labelled tags from the tags row and keeps the others", async function (assert) {
    this.card = this.topicCard(["urgent", "other"]);

    await render(
      <template>
        <BoardsCard @board={{this.board}} @card={{this.card}} />
      </template>
    );

    assert.dom(".discourse-boards-card__tags").hasText("other");
    assert.dom(".discourse-boards-card__tags").doesNotContainText("urgent");
  });

  test("shows labels when the board hides tags", async function (assert) {
    this.board.show_tags = false;
    this.card = this.topicCard(["urgent"]);

    await render(
      <template>
        <BoardsCard @board={{this.board}} @card={{this.card}} />
      </template>
    );

    assert.dom(LABEL).hasText("Hot");
    assert.dom(".discourse-boards-card__tags").doesNotExist();
  });

  test("labels floater cards from their own tags", async function (assert) {
    this.card = this.fabricators.card({
      tags: [
        { id: 2, name: "blocked", slug: "blocked" },
        { id: 3, name: "other", slug: "other" },
      ],
    });

    await render(
      <template>
        <BoardsCard @board={{this.board}} @card={{this.card}} />
      </template>
    );

    assert.dom(LABEL).hasText("Blocked");
    assert.dom(".discourse-boards-card__tags").hasText("other");
  });

  test("renders no labels row when no tag matches", async function (assert) {
    this.card = this.topicCard(["other"]);

    await render(
      <template>
        <BoardsCard @board={{this.board}} @card={{this.card}} />
      </template>
    );

    assert.dom(".discourse-boards-card__labels").doesNotExist();
  });

  test("renders label text literally", async function (assert) {
    this.board.labels = [
      { tag_id: 1, tag_name: "urgent", color: "F87168", text: "<b>Hot</b>" },
    ];
    this.card = this.topicCard(["urgent"]);

    await render(
      <template>
        <BoardsCard @board={{this.board}} @card={{this.card}} />
      </template>
    );

    assert.dom(`${LABEL} b`).doesNotExist();
    assert.dom(LABEL).hasText("<b>Hot</b>");
  });

  test("starts collapsed with the names kept for screen readers", async function (assert) {
    this.card = this.topicCard(["urgent"]);

    await render(
      <template>
        <BoardsCard @board={{this.board}} @card={{this.card}} />
      </template>
    );

    assert
      .dom(LABELS)
      .hasClass("discourse-boards-card__labels--collapsed")
      .hasAttribute("aria-expanded", "false");
    assert.dom(`${LABEL} .discourse-boards-label__text.sr-only`).hasText("Hot");
  });

  test("expands labels on every card with one click and remembers it", async function (assert) {
    this.firstCard = this.topicCard(["urgent"]);
    this.secondCard = this.fabricators.card({
      tags: [{ id: 2, name: "blocked", slug: "blocked" }],
    });

    await render(
      <template>
        <BoardsCard @board={{this.board}} @card={{this.firstCard}} />
        <BoardsCard @board={{this.board}} @card={{this.secondCard}} />
      </template>
    );
    await click(LABELS);

    assert
      .dom(`${LABELS}[aria-expanded="true"]`)
      .exists({ count: 2 }, "expands both cards");
    assert.dom(`${LABELS}--collapsed`).doesNotExist();
    assert.dom(`${LABEL} .sr-only`).doesNotExist();
    assert.strictEqual(
      this.keyValueStore.getItem("boards_labels_expanded"),
      "true"
    );

    await click(LABELS);

    assert.dom(`${LABELS}[aria-expanded="false"]`).exists({ count: 2 });
    assert.strictEqual(
      this.keyValueStore.getItem("boards_labels_expanded"),
      "false"
    );
  });

  test("starts expanded when the browser remembers it", async function (assert) {
    this.keyValueStore.setItem("boards_labels_expanded", "true");
    this.card = this.topicCard(["urgent"]);

    await render(
      <template>
        <BoardsCard @board={{this.board}} @card={{this.card}} />
      </template>
    );

    assert.dom(LABELS).hasAttribute("aria-expanded", "true");
  });

  test("toggling labels doesn't open the card", async function (assert) {
    this.card = this.fabricators.card({
      tags: [{ id: 2, name: "blocked", slug: "blocked" }],
    });
    this.onOpenCardDetail = sinon.stub().resolves();

    await render(
      <template>
        <BoardsCard
          @board={{this.board}}
          @card={{this.card}}
          @onOpenCardDetail={{this.onOpenCardDetail}}
        />
      </template>
    );
    await click(LABELS);

    assert.dom(LABELS).hasAttribute("aria-expanded", "true");
    assert.false(this.onOpenCardDetail.called);
  });

  test("leaves Enter on the labels to the button", async function (assert) {
    this.card = this.fabricators.card({
      tags: [{ id: 2, name: "blocked", slug: "blocked" }],
    });
    this.onOpenCardDetail = sinon.stub().resolves();

    await render(
      <template>
        <BoardsCard
          @board={{this.board}}
          @card={{this.card}}
          @onOpenCardDetail={{this.onOpenCardDetail}}
        />
      </template>
    );

    const enter = new KeyboardEvent("keydown", {
      key: "Enter",
      bubbles: true,
      cancelable: true,
    });
    document.querySelector(LABELS).dispatchEvent(enter);
    await settled();

    assert.false(
      enter.defaultPrevented,
      "the browser still activates the button"
    );
    assert.false(this.onOpenCardDetail.called, "the card stays closed");
  });

  test("keeps only Enter and Space on the labels from page shortcuts", async function (assert) {
    this.card = this.topicCard(["urgent"]);
    const reachedDocument = [];
    const recordKey = (event) => reachedDocument.push(event.key);

    await render(
      <template>
        <BoardsCard @board={{this.board}} @card={{this.card}} />
      </template>
    );

    document.addEventListener("keydown", recordKey);
    try {
      await triggerKeyEvent(LABELS, "keydown", "Enter");
      await triggerKeyEvent(LABELS, "keydown", " ");
      await triggerKeyEvent(LABELS, "keydown", "Escape");
    } finally {
      document.removeEventListener("keydown", recordKey);
    }

    assert.deepEqual(reachedDocument, ["Escape"]);
  });
});

module(
  "Integration | Component | BoardsCard | Discourse Assign",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      this.fabricators = new BoardsFabricators(getOwner(this));
      this.card = this.fabricators.card();
      this.board = this.fabricators.board();
      this.board.card_style = "detailed";
      this.card.board_id = this.board.id;
      this.currentUser.can_assign = true;
      this.siteSettings.assign_enabled = true;
    });

    test("does not render assign button when assign_enabled is false", async function (assert) {
      this.siteSettings.assign_enabled = false;
      await render(
        <template>
          <BoardsCard @board={{this.board}} @card={{this.card}} />
        </template>
      );
      assert.dom(".discourse-boards-card__assign-btn").doesNotExist();
    });

    test("renders assign button for a floating card", async function (assert) {
      this.card.card_type = "floater";
      await render(
        <template>
          <BoardsCard @board={{this.board}} @card={{this.card}} />
        </template>
      );
      assert.dom(".discourse-boards-card__assign-btn").exists();
    });

    test("renders assign button for a topic card", async function (assert) {
      const topic = this.fabricators.coreFabricators.topic();
      this.card.card_type = "topic";
      this.card.topic_id = topic.id;
      this.card.topic = topic;

      await render(
        <template>
          <BoardsCard @board={{this.board}} @card={{this.card}} />
        </template>
      );
      assert.dom(".discourse-boards-card__assign-btn").exists();
    });

    test("does not offer assignment on an archived board", async function (assert) {
      this.board.archived = true;
      this.card = this.fabricators.card({
        topic: { id: 42, title: "Archived work" },
      });
      await render(
        <template>
          <BoardsCard @board={{this.board}} @card={{this.card}} />
        </template>
      );
      assert
        .dom(".discourse-boards-card__assign-btn")
        .doesNotExist("archived topic cards cannot be assigned");
    });

    test("does not render assignment for a closed topic card", async function (assert) {
      const topic = this.fabricators.coreFabricators.topic();
      topic.closed = true;
      this.card.card_type = "topic";
      this.card.topic_id = topic.id;
      this.card.topic = topic;
      topic.closed = true;
      await render(
        <template>
          <BoardsCard @board={{this.board}} @card={{this.card}} />
        </template>
      );
      assert.dom(".discourse-boards-card__assign-btn").doesNotExist();
    });
  }
);

module("Integration | Component | BoardsCard | actions", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    const fabricators = new BoardsFabricators(getOwner(this));
    this.board = fabricators.board();
    this.card = fabricators.card({ board_id: this.board.id });
  });

  hooks.afterEach(function () {
    sinon.restore();
  });

  function setTouchFirst(owner, value) {
    sinon
      .stub(owner.lookup("service:capabilities"), "touchFirst")
      .get(() => value);
  }

  test("opens on right-click when the pointer can right-click", async function (assert) {
    setTouchFirst(this.owner, false);

    await render(
      <template>
        <BoardsCard @board={{this.board}} @card={{this.card}} />
        <DMenus />
      </template>
    );

    assert
      .dom(".discourse-boards-card__actions-trigger")
      .doesNotExist("there is no actions button");

    await triggerEvent(".discourse-boards-card", "contextmenu", {
      ...centerOf(".discourse-boards-card"),
    });

    assert
      .dom("[data-content][data-identifier='boards-card-actions']")
      .exists("right-clicking the card opens its actions");
  });

  test("leaves right-click alone on links inside the card", async function (assert) {
    setTouchFirst(this.owner, false);
    this.card.title = "https://example.com/spec";
    this.card.inline_onebox_data = { url: this.card.title, title: "The spec" };

    await render(
      <template>
        <BoardsCard @board={{this.board}} @card={{this.card}} />
        <DMenus />
      </template>
    );
    await triggerEvent(".discourse-boards-card__title a", "contextmenu");

    assert
      .dom("[data-content][data-identifier='boards-card-actions']")
      .doesNotExist("the browser's link menu is kept");
  });

  test("shows an actions button on touch-first devices", async function (assert) {
    setTouchFirst(this.owner, true);

    await render(
      <template>
        <BoardsCard @board={{this.board}} @card={{this.card}} />
        <DMenus />
      </template>
    );
    await click(".discourse-boards-card__actions-trigger");

    assert
      .dom("[data-content][data-identifier='boards-card-actions']")
      .exists("tapping the button opens the card's actions");
  });

  test("offers no actions on a read-only board", async function (assert) {
    setTouchFirst(this.owner, true);
    this.board.can_write = false;

    await render(
      <template>
        <BoardsCard @board={{this.board}} @card={{this.card}} />
        <DMenus />
      </template>
    );

    assert
      .dom(".discourse-boards-card__actions-trigger")
      .doesNotExist("there is no actions button");

    await triggerEvent(".discourse-boards-card", "contextmenu", {
      ...centerOf(".discourse-boards-card"),
    });

    assert
      .dom("[data-content][data-identifier='boards-card-actions']")
      .doesNotExist("right-clicking opens nothing");
  });
});
