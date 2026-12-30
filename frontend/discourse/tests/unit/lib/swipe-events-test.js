import { module, test } from "qunit";
import sinon from "sinon";
import SwipeEvents, {
  shouldDeferSwipeToContent,
} from "discourse/lib/swipe-events";

function swipeState(direction, target) {
  return {
    direction,
    originalEvent: { target },
    goingDown: () => direction === "down",
    goingUp: () => direction === "up",
  };
}

module("Unit | Lib | swipe-events | shouldDeferSwipeToContent", function () {
  // real elements so getComputedStyle and scroll metrics behave like the browser
  function build() {
    const container = document.createElement("div");
    const scroller = document.createElement("div");
    scroller.style.overflowY = "scroll";
    scroller.style.height = "50px";
    const content = document.createElement("div");
    content.style.height = "500px";
    scroller.appendChild(content);
    container.appendChild(scroller);
    document.getElementById("ember-testing").appendChild(container);
    return { container, scroller, cleanup: () => container.remove() };
  }

  test("horizontal swipes are always deferred", function (assert) {
    const { container, cleanup } = build();
    assert.true(
      shouldDeferSwipeToContent(swipeState("left", container), container)
    );
    assert.true(
      shouldDeferSwipeToContent(swipeState("right", container), container)
    );
    cleanup();
  });

  test("swipe down defers when the content is scrolled away from the top", function (assert) {
    const { container, scroller, cleanup } = build();
    scroller.scrollTop = 30;

    assert.true(
      shouldDeferSwipeToContent(swipeState("down", scroller), container)
    );
    cleanup();
  });

  test("swipe down does not defer at the top edge", function (assert) {
    const { container, scroller, cleanup } = build();
    scroller.scrollTop = 0;

    assert.false(
      shouldDeferSwipeToContent(swipeState("down", scroller), container)
    );
    cleanup();
  });

  test("swipe up defers while there is room to scroll down", function (assert) {
    const { container, scroller, cleanup } = build();
    scroller.scrollTop = 0;

    assert.true(
      shouldDeferSwipeToContent(swipeState("up", scroller), container)
    );
    cleanup();
  });

  test("does not defer when nothing between target and container scrolls", function (assert) {
    const container = document.createElement("div");
    const child = document.createElement("div");
    container.appendChild(child);
    document.getElementById("ember-testing").appendChild(container);

    assert.false(
      shouldDeferSwipeToContent(swipeState("down", child), container)
    );
    container.remove();
  });
});

module("Unit | Lib | swipe-events | SwipeEvents", function () {
  test("emits swipestart with finite velocity and epoch timestamp within the same millisecond", function (assert) {
    const fixedNow = 1_700_000_000_000;
    const dateNowStub = sinon.stub(Date, "now").returns(fixedNow);
    const element = document.createElement("div");
    const swipeEvents = new SwipeEvents(element);
    const swipeStartEvents = [];

    element.addEventListener("swipestart", (event) => {
      swipeStartEvents.push(event.detail);
    });

    try {
      swipeEvents.touchStart({ touches: [{ clientX: 0, clientY: 0 }] });
      swipeEvents.touchMove({
        touches: [{ clientX: 0, clientY: 20 }],
        stopPropagation() {},
      });
      swipeEvents.touchMove({
        touches: [{ clientX: 0, clientY: 35 }],
        stopPropagation() {},
      });
      swipeEvents.touchEnd({ touches: [], stopPropagation() {} });
    } finally {
      dateNowStub.restore();
    }

    assert.strictEqual(swipeStartEvents.length, 1, "emits swipestart");
    assert.strictEqual(
      swipeStartEvents[0].timestamp,
      fixedNow,
      "preserves the epoch timestamp"
    );
    assert.true(
      Number.isFinite(swipeStartEvents[0].velocityY),
      "computes a finite swipestart velocity"
    );
    assert.strictEqual(
      swipeStartEvents[0].velocityY,
      20,
      "clamps zero millisecond delta to 1ms"
    );
    assert.strictEqual(
      swipeEvents.swipeState.deltaY,
      35,
      "updates deltaY on subsequent same millisecond moves"
    );
    assert.strictEqual(
      swipeEvents.swipeState.velocityY,
      15,
      "computes exact finite velocity on subsequent same millisecond moves"
    );
    assert.strictEqual(
      swipeEvents.swipeState.timestamp,
      fixedNow,
      "preserves the epoch timestamp on subsequent moves"
    );
  });
});
