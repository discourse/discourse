import { getOwner } from "@ember/owner";
import { click, render, settled, triggerEvent } from "@ember/test-helpers";
import { module, test } from "qunit";
import ModalContainer from "discourse/components/modal-container";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import PollBreakdownModal from "discourse/plugins/poll/discourse/components/modal/poll-breakdown";

module("Poll | Component | PollBreakdownModal", function (hooks) {
  setupRenderingTest(hooks);

  test("uses the hover color for the highlighted option", async function (assert) {
    this.siteSettings.poll_groupable_user_fields = "occupation";
    pretender.get("/polls/grouped_poll_results.json", () =>
      response({ grouped_results: [] })
    );
    const model = {
      post: { id: 1, topic: { title: "A topic" } },
      poll: {
        name: "poll",
        title: "Favorite color",
        voters: 4,
        options: [
          { id: "a", html: "Red", votes: 1 },
          { id: "b", html: "Blue", votes: 3 },
        ],
      },
    };
    await render(<template><ModalContainer /></template>);
    getOwner(this).lookup("service:modal").show(PollBreakdownModal, { model });
    await settled();

    const swatch =
      ".poll-breakdown-option:nth-child(2) .poll-breakdown-option-color";
    const baseStyle = document.querySelector(swatch).getAttribute("style");

    await triggerEvent(".poll-breakdown-option:nth-child(2)", "mouseover");

    assert
      .dom(swatch)
      .hasAttribute("style", /^background: (?!undefined)\S+;$/, "has a color");
    assert.notStrictEqual(
      document.querySelector(swatch).getAttribute("style"),
      baseStyle,
      "differs from the base color"
    );
  });

  test("shows each option's share and switches to counts", async function (assert) {
    this.siteSettings.poll_groupable_user_fields = "occupation";
    pretender.get("/polls/grouped_poll_results.json", () =>
      response({ grouped_results: [] })
    );
    const model = {
      post: { id: 1, topic: { title: "A topic" } },
      poll: {
        name: "poll",
        title: "Favorite color",
        voters: 4,
        options: [
          { id: "a", html: "Red", votes: 1 },
          { id: "b", html: "Blue", votes: 3 },
        ],
      },
    };
    await render(<template><ModalContainer /></template>);
    getOwner(this).lookup("service:modal").show(PollBreakdownModal, { model });
    await settled();

    assert.dom(".poll-breakdown-title").hasText("Favorite color");
    assert
      .dom(".poll-breakdown-option:nth-child(2) .poll-breakdown-option-count")
      .hasText("75.0%", "shows percentages by default");

    await click(".modal-tab.count");

    assert
      .dom(".poll-breakdown-option:nth-child(2) .poll-breakdown-option-count")
      .hasText("3", "shows vote counts on the count tab");
  });

  test("with the new select controls, groups the votes by the picked field", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    this.siteSettings.poll_groupable_user_fields = "occupation|bike_type";
    const requested = [];
    pretender.get("/polls/grouped_poll_results.json", (request) => {
      requested.push(request.queryParams.user_field_name);
      return response({ grouped_results: [] });
    });
    const model = {
      post: { id: 1, topic: { title: "A topic" } },
      poll: {
        name: "poll",
        title: "Favorite color",
        voters: 1,
        options: [{ id: "a", html: "Red", votes: 1 }],
      },
    };
    await render(<template><ModalContainer /></template>);
    getOwner(this).lookup("service:modal").show(PollBreakdownModal, { model });
    await settled();

    const select = ".poll-breakdown-dropdown.d-select";
    assert.dSelect(select).hasLabel("occupation");
    assert
      .dom(`${select}[role='combobox']`)
      .hasAria(
        "labelledby",
        /^poll-breakdown-label/,
        "a short fixed list has no text field, and is named by its label"
      );

    await dSelect(select).select("bike_type");

    assert.dSelect(select).hasLabel("Bike type");
    assert.deepEqual(requested, ["occupation", "bike_type"]);
  });
});
