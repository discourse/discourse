import { setupTest } from "ember-qunit";
import sinon from "sinon";
import Controller from "discourse/float-kit/components/d-sheet/controller";
import DimensionCalculator from "discourse/float-kit/components/d-sheet/dimensions-calculator";
import { sheetDimensions } from "discourse/tests/helpers/d-sheet-animation";

export function setupSheetControllerTest(hooks) {
  setupTest(hooks);
  const controllers = [];

  hooks.afterEach(function () {
    for (const controller of controllers) {
      controller.cleanup();
    }
    controllers.length = 0;
    sinon.restore();
  });

  function createController() {
    const controller = new Controller();
    controllers.push(controller);
    return controller;
  }

  function openController(controller = createController()) {
    controller.open();
    controller.finishOpening();
    return controller;
  }

  function openSteppableController() {
    const controller = createController();
    controller.detents = ["25vh", "50vh"];
    openController(controller);
    controller.setSegment([1, 1]);
    return controller;
  }

  return { createController, openController, openSteppableController };
}

export function stubLayout(controller, dimensions = sheetDimensions()) {
  controller.view = document.createElement("div");
  controller.content = document.createElement("div");
  controller.contentWrapper = document.createElement("div");
  controller.scrollContainer = document.createElement("div");
  sinon
    .stub(DimensionCalculator.prototype, "calculateDimensions")
    .returns(dimensions);
  return dimensions;
}
