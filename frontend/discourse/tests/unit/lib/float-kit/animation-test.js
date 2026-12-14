import { module, test } from "qunit";
import {
  createCubicBezierEasing,
  generateAnimationConfig,
  parseCubicBezier,
} from "discourse/float-kit/components/d-sheet/animation";

module("Unit | Lib | float-kit | animation", function () {
  test("custom easing curves preserve their endpoints and delay", function (assert) {
    const config = generateAnimationConfig({
      animationConfig: {
        easing: "cubic-bezier(0.42, 0, 0.58, 1)",
        duration: 4,
        delay: 50,
      },
    });

    assert.strictEqual(config.delay, 50);
    assert.strictEqual(config.duration, 4);
    assert.deepEqual(
      config.progressValuesArray.map((value) => Math.round(value * 100)),
      [0, 13, 50, 87, 100]
    );
    assert.deepEqual(
      config.progressValuesArray,
      generateAnimationConfig({
        animationConfig: { easing: "ease-in-out", duration: 4 },
      }).progressValuesArray
    );
  });

  test("malformed curves fall back to ease and invalid x coordinates throw", function (assert) {
    const easing = "cubic-bezier(0, bad, 1, 1)";
    assert.strictEqual(parseCubicBezier(easing), null);
    assert.deepEqual(
      generateAnimationConfig({ animationConfig: { easing, duration: 3 } }),
      generateAnimationConfig({
        animationConfig: { easing: "ease", duration: 3 },
      })
    );
    assert.throws(() => createCubicBezierEasing(-1, 0, 1, 1), /bezier x/);
  });

  test("a spring already at its destination has no frames", function (assert) {
    const config = generateAnimationConfig({ origin: 20, destination: 20 });
    assert.deepEqual(config.progressValuesArray, []);
    assert.strictEqual(config.duration, 0);
  });
});
