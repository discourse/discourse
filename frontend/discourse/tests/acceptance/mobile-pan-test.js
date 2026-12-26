import { click, triggerEvent, visit } from "@ember/test-helpers";
import sinon from "sinon";
import { acceptance, chromeTest } from "discourse/tests/helpers/qunit-helpers";

async function triggerTouchAt(target, eventName, touch, timestamp) {
  const realNow = Date.now.bind(Date);
  let active = false;
  const onCapture = () => {
    active = true;
    queueMicrotask(() => {
      active = false;
    });
  };
  window.addEventListener(eventName, onCapture, { capture: true, once: true });
  const clock = sinon
    .stub(Date, "now")
    .callsFake(() => (active ? timestamp : realNow()));
  try {
    await triggerEvent(target, eventName, {
      touches: [touch],
      targetTouches: [touch],
    });
  } finally {
    window.removeEventListener(eventName, onCapture, { capture: true });
    active = false;
    clock.restore();
  }
}

async function triggerSwipeStart(touchTarget) {
  const emberTesting = document.querySelector("#ember-testing-container");
  emberTesting.scrollTop = 0;
  emberTesting.scrollLeft = 0;

  // Other tests are shown in a transformed viewport, and this is a multiple for the offsets
  let scale = parseFloat(
    window
      .getComputedStyle(document.querySelector("#ember-testing"))
      .transform.replace("matrix(", "") || 1
  );

  const touchStart = {
    touchTarget,
    timestamp: Date.now(),
    x:
      touchTarget.getBoundingClientRect().x +
      (scale * touchTarget.offsetWidth) / 2,
    y:
      touchTarget.getBoundingClientRect().y +
      (scale * touchTarget.offsetHeight) / 2,
  };
  const touch = new Touch({
    identifier: "test",
    target: touchTarget,
    clientX: touchStart.x,
    clientY: touchStart.y,
  });
  await triggerTouchAt(touchTarget, "touchstart", touch, touchStart.timestamp);
  return touchStart;
}

async function triggerSwipeMove(swipe) {
  swipe.timestamp += 16;
  const touch = new Touch({
    identifier: "test",
    target: swipe.touchTarget,
    clientX: swipe.x,
    clientY: swipe.y,
  });
  await triggerTouchAt(swipe.touchTarget, "touchmove", touch, swipe.timestamp);
}

async function triggerSwipeEnd(swipe) {
  swipe.timestamp += 16;
  const touch = new Touch({
    identifier: "test",
    target: swipe.touchTarget,
    clientX: swipe.x,
    clientY: swipe.y,
  });
  await triggerTouchAt(swipe.touchTarget, "touchend", touch, swipe.timestamp);
}

// new Touch() isn't available in Firefox, so this is skipped there
acceptance("Mobile - menu swipes", function (needs) {
  needs.mobileView();
  needs.user();

  chromeTest("swipe to close hamburger", async function (assert) {
    await visit("/");
    await click(".hamburger-dropdown button");

    assert.dom(document.documentElement).hasClass(/scroll-lock/);

    const touchTarget = document.querySelector(".panel-body");
    let swipe = await triggerSwipeStart(touchTarget);
    swipe.x -= 20;
    await triggerSwipeMove(swipe);
    await triggerSwipeEnd(swipe);

    assert
      .dom(".panel-body")
      .doesNotExist("it closes hamburger on a left swipe");
    assert.dom(document.documentElement).doesNotHaveClass(/scroll-lock/);
  });

  chromeTest(
    "swipe back and flick to re-open hamburger",
    async function (assert) {
      await visit("/");
      await click(".hamburger-dropdown button");

      const touchTarget = document.querySelector(".panel-body");
      let swipe = await triggerSwipeStart(touchTarget);
      swipe.x -= 100;
      await triggerSwipeMove(swipe);
      swipe.x += 20;
      await triggerSwipeMove(swipe);
      await triggerSwipeEnd(swipe);

      assert
        .dom(".panel-body")
        .exists({ count: 1 }, "it re-opens hamburger on a right swipe");
    }
  );

  chromeTest("swipe to user menu", async function (assert) {
    await visit("/");
    await click("#current-user button");

    assert.dom(document.documentElement).hasClass(/scroll-lock/);

    const touchTarget = document.querySelector(".panel-body");
    let swipe = await triggerSwipeStart(touchTarget);
    swipe.x += 20;
    await triggerSwipeMove(swipe);
    await triggerSwipeEnd(swipe);

    assert
      .dom(".panel-body")
      .doesNotExist("it closes user menu on a left swipe");

    assert.dom(document.documentElement).doesNotHaveClass(/scroll-lock/);
  });
});
