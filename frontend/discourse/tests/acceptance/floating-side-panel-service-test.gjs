import { getOwner } from "@ember/owner";
import { click, settled, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import DFloatingSidePanel from "discourse/ui-kit/d-floating-side-panel";

const PANEL = ".d-floating-side-panel";

const TestPanel = <template>
  <DFloatingSidePanel @onClose={{@closePanel}} @title={{@model.title}} />
</template>;

acceptance("Floating side panel service", function () {
  test("shows a panel, replaces it and closes it", async function (assert) {
    await visit("/");
    const panels = getOwner(this).lookup("service:floating-side-panel");

    panels.show(TestPanel, { model: { title: "First" } });
    await settled();
    assert.dom(`${PANEL}__title`).hasText("First");

    panels.show(TestPanel, { model: { title: "Second" } });
    await settled();
    assert.dom(PANEL).exists({ count: 1 });
    assert.dom(`${PANEL}__title`).hasText("Second");

    await click(`${PANEL}__close`);
    assert.dom(PANEL).doesNotExist();
  });

  test("stays open within a topic and closes on another page", async function (assert) {
    await visit("/t/internationalization-localization/280");
    const panels = getOwner(this).lookup("service:floating-side-panel");

    panels.show(TestPanel, { model: { title: "Details" } });
    await settled();

    await visit("/t/internationalization-localization/280/3");
    assert.dom(PANEL).exists();

    await visit("/latest");
    assert.dom(PANEL).doesNotExist();
  });
});
