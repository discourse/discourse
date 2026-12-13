import { module, test } from "qunit";
import sinon from "sinon";
import DimensionCalculator from "discourse/float-kit/components/d-sheet/dimensions-calculator";
import { fixture } from "discourse/tests/helpers/qunit-helpers";

function elementWithHeight(height) {
  const element = document.createElement("div");
  element.style.height = `${height}px`;
  element.style.width = "40px";
  fixture().append(element);
  return element;
}

module("Unit | Lib | float-kit | dimensions-calculator", function (hooks) {
  let view;
  let calculator;

  hooks.beforeEach(function () {
    view = elementWithHeight(100);
    calculator = new DimensionCalculator({
      view,
      content: elementWithHeight(60),
      detentMarkers: [elementWithHeight(20), elementWithHeight(40)],
    });
  });

  hooks.afterEach(() => sinon.restore());

  test("measures all elements before publishing CSS dimensions", function (assert) {
    const reads = sinon.spy(window, "getComputedStyle");
    const writes = sinon.spy(view.style, "setProperty");

    calculator.calculateDimensions("bottom", "bottom");

    assert.true(reads.lastCall.calledBefore(writes.firstCall));
    const properties = writes.getCalls().map(({ args }) => args[0]);
    assert.strictEqual(
      new Set(properties).size,
      properties.length,
      "each CSS dimension is published once"
    );
  });

  test("preserves the WebKit small spacer mode on calculated dimensions", function (assert) {
    const dimensions = calculator.calculateDimensions("bottom", "bottom", {
      webkitSmallSpacerMode: true,
    });

    assert.true(dimensions.webkitSmallSpacerMode);
    assert.strictEqual(dimensions.frontSpacer.travelAxis.unitless, 1);
  });

  test.each(
    "centered tracks preserve the dismissal-disabled detent spacer",
    {
      automatic: { acceleration: "auto", padding: 10 },
      explicit: { acceleration: null, padding: 1 },
    },
    function (assert, { acceleration, padding }) {
      const dimensions = calculator.calculateDimensions("vertical", "center", {
        edgeAlignedNoOvershoot: true,
        snapOutAcceleration: "initial",
        snapToEndDetentsAcceleration: acceleration,
        swipeOutDisabledWithDetent: true,
      });

      assert.strictEqual(
        dimensions.frontSpacer.travelAxis.unitless,
        60 - 20 + padding,
        "the front spacer excludes the first detent"
      );
      assert.strictEqual(
        dimensions.backSpacer.travelAxis.unitless,
        100 + padding
      );
    }
  );

  test("centered travel uses both halves of the viewport around the sheet", function (assert) {
    const dimensions = calculator.calculateDimensions("vertical", "center", {
      snapOutAcceleration: "initial",
    });
    assert.strictEqual(dimensions.frontSpacer.travelAxis.unitless, 131);
    assert.strictEqual(dimensions.backSpacer.travelAxis.unitless, 131);
  });
});
