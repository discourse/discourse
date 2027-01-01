import { module, test } from "qunit";
import sinon from "sinon";
import { capabilities } from "discourse/services/capabilities";

module("Unit | Service | capabilities | WebKit", function () {
  test("an iOS web view can omit the Safari token", function (assert) {
    sinon.stub(capabilities, "isChromium").value(false);
    sinon.stub(capabilities, "isSafari").value(false);
    sinon.stub(capabilities, "isIOS").value(true);

    assert.true(capabilities.isWebKit, "the iOS web view uses WebKit");
  });

  test("Chromium takes precedence over a Safari token", function (assert) {
    sinon.stub(capabilities, "isChromium").value(true);
    sinon.stub(capabilities, "isSafari").value(true);
    sinon.stub(capabilities, "isIOS").value(false);

    assert.false(capabilities.isWebKit, "the engine is Chromium");
  });
});
