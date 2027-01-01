import { settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import AnimationTravel from "discourse/float-kit/components/d-sheet/animation-travel";
import { travelToDetent } from "discourse/float-kit/components/d-sheet/travel";
import {
  FakeAnimation,
  sheetDimensions,
  stubAnimationFrames,
} from "discourse/tests/helpers/d-sheet-animation";

const animationConfig = { duration: 10, easing: "linear" };

function setupTravel() {
  const animations = [];
  const contentWrapper = document.createElement("div");
  const outlet = document.createElement("div");
  const view = document.createElement("div");

  contentWrapper.getBoundingClientRect = () => ({ left: 0, top: 60 });
  view.getBoundingClientRect = () => ({ left: 0, top: 0 });

  for (const target of [contentWrapper, outlet]) {
    target.animate = () => {
      const animation = new FakeAnimation();
      animations.push(animation);
      return animation;
    };
  }

  const sheet = {
    belowSheetsInStack: [],
    contentPlacement: "bottom",
    contentWrapper,
    dimensions: sheetDimensions(),
    scrollContainer: { scrollTo() {} },
    setSegment() {},
    tracks: "bottom",
    travelAnimations: [{ config: { opacity: [0, 1] }, target: outlet }],
    view,
  };

  return { animations, outlet, sheet };
}

module("Unit | Lib | float-kit | travel-cancellation", function (hooks) {
  hooks.afterEach(() => sinon.restore());

  test("cancellation owns queued frames and Web Animations", async function (assert) {
    const frames = stubAnimationFrames();
    const onTravelEnd = sinon.spy();
    const { animations, outlet, sheet } = setupTravel();
    const cancel = travelToDetent({
      ...sheet,
      animationConfig,
      currentDetent: 0,
      destinationDetent: 1,
      onTravelEnd,
    });

    frames.flush(0, 1);

    assert.strictEqual(animations.length, 2, "both animation channels start");
    assert.strictEqual(frames.size, 1, "the progress loop owns one frame");

    cancel();
    for (const animation of animations) {
      animation.finish();
    }
    await settled();

    assert.deepEqual(
      animations.map((animation) => animation.cancelCount),
      [1, 1],
      "content and outlet animations are cancelled"
    );
    assert.strictEqual(frames.size, 0, "the progress frame is cancelled");
    assert.strictEqual(
      outlet.style.opacity,
      "",
      "a cancelled outlet cannot persist its final keyframe"
    );
    assert.false(onTravelEnd.called, "cancelled travel does not report an end");
  });

  test("releasing an outlet prevents stale styles without stopping travel", async function (assert) {
    const frames = stubAnimationFrames();
    const { animations, outlet, sheet } = setupTravel();
    const lifetime = new AbortController();
    sheet.travelAnimations[0].signal = lifetime.signal;
    const onTravelEnd = sinon.spy();

    travelToDetent({
      ...sheet,
      animationConfig,
      currentDetent: 0,
      destinationDetent: 1,
      onTravelEnd,
    });
    frames.flush(0, 1);

    lifetime.abort();
    outlet.style.opacity = "0.25";
    for (const animation of animations) {
      animation.finish();
    }
    frames.flush(2, 20);
    await settled();

    assert.deepEqual(
      animations.map((animation) => animation.cancelCount),
      [0, 1],
      "only the released outlet stops"
    );
    assert.strictEqual(outlet.style.opacity, "0.25", "the new styles survive");
    assert.true(onTravelEnd.calledOnce, "the sheet finishes normally");
  });

  test("an instant finish can start a replacement that remains cancellable", function (assert) {
    const frames = stubAnimationFrames();
    const { animations, sheet } = setupTravel();
    const onTravelEnd = sinon.spy();
    const owner = new AnimationTravel({
      ...sheet,
      activeDetent: 0,
      currentSegment: [1, 1],
      onTravelEnd,
    });

    owner.animateToDetent(1, {
      animationConfig: { skip: true },
      onFinish() {
        owner.animateToDetent(1, { animationConfig });
      },
    });
    frames.flush(0, 1);

    assert.false(onTravelEnd.called, "the replaced travel stops at onFinish");
    owner.cancelActiveTravel();
    assert.deepEqual(
      animations.map((animation) => animation.cancelCount),
      [1, 1],
      "the replacement still owns both channels"
    );
    assert.strictEqual(frames.size, 0);
  });

  test("AnimationTravel cancels its owned travel", function (assert) {
    const frames = stubAnimationFrames();
    const { animations, sheet } = setupTravel();
    const animationTravel = new AnimationTravel({ ...sheet, activeDetent: 0 });

    animationTravel.animateToDetent(1, { animationConfig });
    frames.flush(0, 1);
    animationTravel.cancelActiveTravel();

    assert.deepEqual(
      animations.map((animation) => animation.cancelCount),
      [1, 1],
      "the travel owner cancels both Web Animations"
    );
    assert.strictEqual(frames.size, 0, "the owner cancels the progress frame");
  });
});
