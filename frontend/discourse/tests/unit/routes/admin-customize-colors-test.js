import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";

module("Unit | Route | admin-customize-colors", function (hooks) {
  setupTest(hooks);

  // parity: color-palettes.pbc.legacy-urls
  test("old palette URLs go to the palette config pages", function (assert) {
    const router = this.owner.lookup("service:router");
    const replaceWith = sinon.stub(router, "replaceWith");
    const transition = (params = {}) => ({
      abort: sinon.stub(),
      to: { params },
    });

    const list = transition();
    this.owner.lookup("route:adminCustomize.colors").beforeModel(list);
    assert.true(list.abort.called, "stops at /admin/customize/colors");
    assert.true(
      replaceWith.calledWith("adminConfig.colorPalettes"),
      "goes to the palettes list"
    );

    const show = transition({ scheme_id: "3" });
    this.owner.lookup("route:adminCustomize.colors-show").beforeModel(show);
    assert.true(
      replaceWith.calledWith("adminConfig.colorPalettes.show", "3"),
      "goes to the same palette's page"
    );
  });
});
