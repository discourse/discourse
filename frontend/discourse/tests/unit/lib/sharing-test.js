import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import Sharing from "discourse/lib/sharing";

module("Unit | Utility | sharing", function (hooks) {
  setupTest(hooks);

  hooks.beforeEach(function () {
    Sharing._reset();
  });

  hooks.afterEach(function () {
    Sharing._reset();
  });

  test("addSource", function (assert) {
    const sharingSettings = "facebook|twitter";

    assert.blank(Sharing.activeSources(sharingSettings));

    Sharing.addSource({
      id: "facebook",
    });

    assert.strictEqual(Sharing.activeSources(sharingSettings).length, 1);
  });

  test("addSharingId", function (assert) {
    const sharingSettings = "";

    assert.blank(Sharing.activeSources(sharingSettings));

    Sharing.addSource({
      id: "new-source",
    });

    assert.blank(
      Sharing.activeSources(sharingSettings),
      "it doesn’t activate a source not in settings"
    );

    Sharing.addSharingId("new-source");

    assert.strictEqual(
      Sharing.activeSources(sharingSettings).length,
      1,
      "it adds sharing id to existing sharing settings"
    );

    const privateContext = true;

    Sharing.addSource({
      id: "another-source",
    });
    Sharing.addSharingId("another-source");

    assert.true(
      Sharing.activeSources(sharingSettings, privateContext).every(
        (source) => source.disabled
      ),
      "it returns regular sources with a disabled flag in a private context"
    );

    assert.strictEqual(
      Sharing.activeSources(sharingSettings, privateContext, true).length,
      0,
      "it hides regular sources in a private context when hideDisallowed is set"
    );

    Sharing.addSource({
      id: "a-private-friendly-source",
      showInPrivateContext: true,
    });
    Sharing.addSharingId("a-private-friendly-source");

    assert.strictEqual(
      Sharing.activeSources(sharingSettings, privateContext).length,
      3,
      "it keeps all sources available when they can be shown disabled"
    );

    assert.strictEqual(
      Sharing.activeSources(sharingSettings, privateContext, true).length,
      1,
      "it keeps only private-friendly sources when hideDisallowed is set"
    );

    assert.strictEqual(
      Sharing.activeSources(sharingSettings, privateContext).at(-1).disabled,
      undefined,
      "it does not mark private-friendly sources as disabled"
    );
  });
});
