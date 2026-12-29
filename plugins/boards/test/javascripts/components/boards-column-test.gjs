import { getOwner } from "@ember/owner";
import { find, findAll, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import BoardsColumn, {
  dropIndicatorInsertBefore,
} from "discourse/plugins/boards/discourse/components/boards-column";
import BoardsFabricators from "discourse/plugins/boards/discourse/lib/fabricators";

function cardSelector(cardId) {
  return `.discourse-boards-card[data-card-id="${cardId}"]`;
}

function daysAgoISO(days) {
  return new Date(Date.now() - days * 24 * 60 * 60 * 1000).toISOString();
}

module("Integration | Component | BoardsColumn", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.fabricators = new BoardsFabricators(getOwner(this));
    this.board = this.fabricators.board({
      id: 1,
      can_write: false,
      can_manage: false,
    });

    this.oldCard = this.fabricators.card({
      id: 101,
      title: "Old card",
      column_id: 10,
    });
    this.oldCard.recency_at = daysAgoISO(8);

    this.recentCard = this.fabricators.card({
      id: 102,
      title: "Recent card",
      column_id: 10,
    });
    this.recentCard.recency_at = daysAgoISO(1);

    this.column = this.fabricators.column({ id: 10, title: "Recent" });
    this.column.default_sort = "recency";
    this.column.cards = [this.oldCard, this.recentCard];

    this.renderColumn = async () => {
      await render(
        <template>
          <BoardsColumn
            @board={{this.board}}
            @column={{this.column}}
            @linkedCardId={{this.linkedCardId}}
            @linkHighlightCardId={{this.linkHighlightCardId}}
          />
        </template>
      );
    };
  });

  test("hides cards outside the recency window", async function (assert) {
    await this.renderColumn();

    assert.dom(cardSelector(102)).exists("the recent card renders");
    assert.dom(cardSelector(101)).doesNotExist("the old card is filtered out");
    assert
      .dom(".discourse-boards-column__show-all")
      .exists("the hidden card is reachable behind the show-all button");
  });

  test("keeps the deep-linked card rendered once its highlight has faded", async function (assert) {
    // The pulse highlight clears itself when its animation ends; the card it
    // pointed at has to stay on the board after that.
    this.linkedCardId = 101;
    this.linkHighlightCardId = null;

    await this.renderColumn();

    assert
      .dom(cardSelector(101))
      .exists("the deep-linked card still bypasses the recency window")
      .doesNotHaveClass(
        "discourse-boards-card--link-highlighted",
        "the faded pulse highlight is not reapplied"
      );
  });

  test("pulses the deep-linked card while its highlight is active", async function (assert) {
    this.linkedCardId = 101;
    this.linkHighlightCardId = 101;

    await this.renderColumn();

    assert
      .dom(cardSelector(101))
      .hasClass(
        "discourse-boards-card--link-highlighted",
        "the linked card is highlighted"
      );
    assert
      .dom(cardSelector(102))
      .doesNotHaveClass(
        "discourse-boards-card--link-highlighted",
        "other cards are left alone"
      );
  });
});

module(
  "Integration | Component | BoardsColumn | dropIndicatorInsertBefore",
  function (hooks) {
    setupRenderingTest(hooks);

    // Stacked rows of equal height. The test container may be scaled, so
    // positions are given in rows: a card's midpoint is half a row into it.
    async function renderStack(rows) {
      await render(
        <template>
          <div class="stack">
            {{#each rows as |row|}}
              {{#if (eq row "indicator")}}
                <div class="indicator" style="height: 100px"></div>
              {{else}}
                <div class="card" data-id={{row}} style="height: 100px"></div>
              {{/if}}
            {{/each}}
          </div>
        </template>
      );

      const stackElement = find(".stack");
      return {
        top: stackElement.getBoundingClientRect().top,
        rowHeight:
          stackElement.firstElementChild.getBoundingClientRect().height,
        cards: findAll(".card"),
        indicator: find(".indicator"),
      };
    }

    function placement(stack, draggedTopInRows) {
      const draggedTop = stack.top + draggedTopInRows * stack.rowHeight;
      const insertBefore = dropIndicatorInsertBefore(
        stack.cards,
        stack.indicator,
        draggedTop,
        draggedTop + stack.rowHeight
      );
      return insertBefore?.dataset.id ?? "end";
    }

    test("entering a column opens the gap before the first card the dragged card's top hasn't passed halfway", async function (assert) {
      const stack = await renderStack(["a", "b", "c"]);

      assert.strictEqual(placement(stack, 0.4), "a", "above a's midpoint");
      assert.strictEqual(placement(stack, 0.6), "b", "past a's midpoint");
      assert.strictEqual(placement(stack, 2.6), "end", "past every midpoint");
    });

    test("the gap opened entering a column stays put on the next move", async function (assert) {
      // The dragged card's middle is past a's, but its top isn't.
      const entering = await renderStack(["a", "b"]);
      const entered = placement(entering, 0.3);

      const placed = await renderStack(["indicator", "a", "b"]);

      assert.strictEqual(entered, "a", "the gap opens before a");
      assert.strictEqual(
        placement(placed, 0.3),
        "a",
        "the same position leaves it there"
      );
    });

    test("a card above the gap moves down once the dragged card's top covers half of it", async function (assert) {
      const stack = await renderStack(["a", "indicator", "b"]);

      assert.strictEqual(placement(stack, 0.51), "b", "a stays put");
      assert.strictEqual(placement(stack, 0.49), "a", "the gap moves above a");
    });

    test("a card below the gap moves up once the dragged card's bottom covers half of it", async function (assert) {
      // b fills the third row, so its midpoint is 2.5 rows down.
      const stack = await renderStack(["a", "indicator", "b", "c"]);

      assert.strictEqual(placement(stack, 1.49), "b", "b stays put");
      assert.strictEqual(placement(stack, 1.51), "c", "the gap moves below b");
    });

    test("measures cards where they will settle, not mid-slide", async function (assert) {
      const stack = await renderStack(["a", "indicator", "b"]);
      stack.cards[0].style.transform = "translateY(80%)";

      assert.strictEqual(
        placement(stack, 0.51),
        "b",
        "a's slide does not move its midpoint"
      );
    });
  }
);
