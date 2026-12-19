import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import ProblemCheckItem from "discourse/admin/components/problem-check-item";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

module("Integration | Component | ProblemCheckItem", function (hooks) {
  setupRenderingTest(hooks);

  test("calls @onChange after a check is ignored or watched", async function (assert) {
    pretender.put("/admin/problem_checks/1/ignore.json", () =>
      response({ success: "OK" })
    );
    pretender.put("/admin/problem_checks/2/watch.json", () =>
      response({ success: "OK" })
    );
    const onChange = sinon.spy();
    const watched = { id: 1, status: "passing", ignored: false };
    const ignored = { id: 2, status: "failing", ignored: true };

    await render(
      <template>
        <table>
          <tbody>
            <ProblemCheckItem @onChange={{onChange}} @tracker={{watched}} />
            <ProblemCheckItem @onChange={{onChange}} @tracker={{ignored}} />
          </tbody>
        </table>
      </template>
    );

    await click("tr.--passing .btn");

    assert.true(onChange.calledOnce, "after ignoring");

    await click("tr.--failing .btn");

    assert.true(onChange.calledTwice, "after watching");
  });
});
