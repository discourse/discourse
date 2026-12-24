import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import { allLevels } from "discourse/lib/notification-levels";
import DropdownSelectBox from "discourse/select-kit/components/dropdown-select-box";
import NotificationsButton from "discourse/select-kit/components/notifications-button";
import NotificationsButtonRow from "discourse/select-kit/components/notifications-button/notifications-button-row";
import TagNotificationsButton from "discourse/select-kit/components/tag-notifications-button";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import DeprecationCounter from "discourse/tests/helpers/deprecation-counter";
import {
  disableRaiseOnDeprecation,
  enableRaiseOnDeprecation,
} from "discourse/tests/helpers/raise-on-deprecation";
import selectKit, {
  setDefaultState,
} from "discourse/tests/helpers/select-kit-helper";

/** Whether a logged deprecation with this id links to the upgrade topic on Meta. */
function linksUpgradeTopic(id) {
  // eslint-disable-next-line no-console
  return console.warn
    .getCalls()
    .some(
      ({ args }) =>
        String(args[0]).includes(`[deprecation id: ${id}]`) &&
        String(args[0]).includes(
          "[info: https://meta.discourse.org/t/-/420984]"
        )
    );
}

const DEPRECATION_ID = "discourse.legacy-select.select-kit-render";

/** A dropdown of its own that borrows the retired row, as some themes do. */
class LevelsDropdown extends DropdownSelectBox {
  content = allLevels;
  nameProperty = "key";

  modifyComponentForRow() {
    return NotificationsButtonRow;
  }
}

module(
  "Integration | Component | SelectKit | NotificationsButton",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      this.subject = selectKit();
      disableRaiseOnDeprecation();
      // the deprecations below are expected, keep them out of the test output
      // and out of the counter
      sinon.stub(console, "warn");
      this.counterStub = sinon.stub(
        DeprecationCounter.prototype,
        "incrementCount"
      );
    });

    hooks.afterEach(function () {
      enableRaiseOnDeprecation();
    });

    test("default", async function (assert) {
      this.value = 1;
      setDefaultState(this, 1, { i18nPrefix: "pre", i18nPostfix: "post" });

      await render(
        <template>
          <NotificationsButton
            @options={{hash
              i18nPrefix=this.i18nPrefix
              i18nPostfix=this.i18nPostfix
            }}
            @value={{this.value}}
          />
        </template>
      );

      assert.true(!!this.subject.header().value());

      assert.true(
        this.subject
          .header()
          .label()
          .includes(`${this.i18nPrefix}.regular${this.i18nPostfix}`),
        "shows the regular choice when value is not set"
      );

      assert
        .dom(this.subject.header().icon())
        .hasClass("d-icon-d-regular", "shows the correct icon");
    });

    test("rendering it is deprecated, once however often it renders", async function (assert) {
      await render(
        <template>
          <NotificationsButton @value={{1}} />
          <NotificationsButton @value={{2}} />
        </template>
      );

      assert.strictEqual(
        this.counterStub.withArgs(DEPRECATION_ID).callCount,
        1
      );
      assert.true(linksUpgradeTopic(DEPRECATION_ID));
    });

    test("rendering a subclass is deprecated", async function (assert) {
      await render(
        <template><TagNotificationsButton @value={{1}} /></template>
      );

      assert.true(this.counterStub.calledWith(DEPRECATION_ID));
    });

    test("rendering its row in another dropdown is deprecated", async function (assert) {
      await render(<template><LevelsDropdown @value={{1}} /></template>);

      assert.false(
        this.counterStub.calledWith(DEPRECATION_ID),
        "the dropdown itself isn't retired"
      );

      await selectKit(".select-kit").expand();

      assert.true(this.counterStub.calledWith(DEPRECATION_ID));
    });
  }
);
