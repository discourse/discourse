import { tracked } from "@glimmer/tracking";
import { click, find, render, rerender, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import MemberOnboarding from "discourse/components/member-onboarding";
import MemberOnboardingChecklist from "discourse/components/member-onboarding-checklist";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import stubIntersectionObserver from "discourse/tests/helpers/stub-intersection-observer";

function buildChecklist(overrides = {}) {
  return {
    items: [
      {
        id: 1,
        title: "Complete your profile",
        description: "Tell the community about yourself.",
        link_type: "profile",
        url: "/my/preferences/profile",
        button_text: "Complete profile",
      },
      {
        id: 2,
        title: "Read the guidelines",
        description: null,
        link_type: "custom",
        url: "/guidelines",
        button_text: "Read guidelines",
      },
    ],
    completed_ids: [],
    minimized: false,
    dismissed: false,
    ...overrides,
  };
}

module("Integration | Component | MemberOnboardingChecklist", function (hooks) {
  setupRenderingTest(hooks);

  test("a delayed impression cannot undo a member's edit", async function (assert) {
    const observations = stubIntersectionObserver();
    const impression = Promise.withResolvers();
    const request = sinon.stub(window, "fetch").returns(impression.promise);
    this.session.set("csrfToken", "test-token");
    this.currentUser.set(
      "member_onboarding_checklist",
      buildChecklist({ seen: false })
    );
    pretender.put("/member-onboarding/checklist.json", () =>
      response(buildChecklist({ seen: true, completed_ids: [1] }))
    );

    await render(<template><MemberOnboarding /></template>);
    await observations[0].trigger();
    assert.true(
      request.calledOnce,
      "the visible checklist records one impression"
    );
    await click(".onboarding-step:first-child .onboarding-step__toggle");
    impression.resolve(
      new Response(JSON.stringify(buildChecklist({ seen: true })))
    );
    await settled();

    assert
      .dom(".onboarding-step:first-child .onboarding-step__toggle")
      .hasAria("pressed", "true", "the newer completion remains visible");
  });

  test("shows each item with its progress and link", async function (assert) {
    const checklist = buildChecklist({ completed_ids: [1] });

    await render(
      <template>
        <MemberOnboardingChecklist @checklist={{checklist}} />
      </template>
    );

    assert
      .dom(".member-onboarding-checklist__progress")
      .includesText("1 of 2 complete", "the header counts completed items");
    assert
      .dom(".onboarding-step")
      .exists({ count: 2 }, "every item gets a row");
    assert
      .dom(".onboarding-step:nth-child(1) .onboarding-step__toggle")
      .hasAria("pressed", "true", "a completed item is pressed");
    assert
      .dom(".onboarding-step:nth-child(2) .onboarding-step__toggle")
      .hasAria("pressed", "false", "an open item is not");
    assert
      .dom(".onboarding-step:nth-child(1) .onboarding-step__action a")
      .hasAttribute("href", "/my/preferences/profile", "the action links out")
      .hasText("Complete profile", "with the item's button text");
  });

  test("leaves out the description of an item that has none", async function (assert) {
    const checklist = buildChecklist();

    await render(
      <template>
        <MemberOnboardingChecklist @checklist={{checklist}} />
      </template>
    );

    assert
      .dom(".onboarding-step:nth-child(1) .onboarding-step__description")
      .hasText("Tell the community about yourself.", "a description is shown");
    assert
      .dom(".onboarding-step:nth-child(2) .onboarding-step__description")
      .doesNotExist("no empty element stands in for a missing one");
  });

  test("opens links in a new tab on request", async function (assert) {
    const checklist = buildChecklist();

    await render(
      <template>
        <MemberOnboardingChecklist
          @checklist={{checklist}}
          @openLinksInNewTab={{true}}
        />
      </template>
    );

    assert
      .dom(".onboarding-step:nth-child(1) .onboarding-step__action a")
      .hasAttribute("target", "_blank", "the link opens a new tab")
      .hasAttribute("rel", "noopener noreferrer", "without an opener");
  });

  test("reports a toggled item and shows the saved state", async function (assert) {
    const checklist = tracked(buildChecklist());
    const changes = [];
    const onChange = (change) => {
      changes.push(change);
      checklist.value = buildChecklist({ completed_ids: [1] });
      return checklist.value;
    };

    await render(
      <template>
        <MemberOnboardingChecklist
          @checklist={{checklist.value}}
          @onChange={{onChange}}
        />
      </template>
    );
    await click(".onboarding-step:nth-child(1) .onboarding-step__toggle");

    assert.deepEqual(
      changes,
      [{ item_id: 1, completed: true }],
      "the change names the item and its new state"
    );
    assert
      .dom(".member-onboarding-checklist__progress")
      .includesText("1 of 2 complete", "the progress follows the saved list");
  });

  test("hides the items while minimized", async function (assert) {
    const checklist = tracked(buildChecklist({ minimized: true }));
    const onChange = (change) => {
      checklist.value = buildChecklist(change);
      return checklist.value;
    };

    await render(
      <template>
        <MemberOnboardingChecklist
          @checklist={{checklist.value}}
          @onChange={{onChange}}
        />
      </template>
    );

    assert.dom(".onboarding-step").doesNotExist("the items are hidden");
    assert
      .dom(".btn-minimize")
      .hasAria("expanded", "false", "the toggle says so");

    await click(".btn-minimize");

    assert
      .dom(".onboarding-step")
      .exists({ count: 2 }, "expanding brings the items back");
    assert
      .dom(".btn-minimize")
      .hasAria("expanded", "true", "and the toggle follows");
  });

  test("celebrates the last item instead of listing the items", async function (assert) {
    const checklist = tracked(buildChecklist({ completed_ids: [1] }));
    const onChange = () => {
      checklist.value = buildChecklist({
        completed_ids: [1, 2],
        dismissed: true,
      });
      return checklist.value;
    };

    await render(
      <template>
        <MemberOnboardingChecklist
          @checklist={{checklist.value}}
          @onChange={{onChange}}
        />
      </template>
    );
    await click(".onboarding-step:nth-child(2) .onboarding-step__toggle");

    assert
      .dom(".member-onboarding-checklist__celebration")
      .exists("the completion message replaces the list");
    assert.dom(".onboarding-step").doesNotExist("the items are gone");
  });

  test("resetting the preview cancels a dismissal in progress", async function (assert) {
    const checklist = tracked(buildChecklist({ completed_ids: [1] }));
    const onChange = () => {
      checklist.value = buildChecklist({
        completed_ids: [1, 2],
        dismissed: true,
      });
      return checklist.value;
    };

    await render(
      <template>
        <MemberOnboardingChecklist
          @checklist={{checklist.value}}
          @onChange={{onChange}}
        />
      </template>
    );
    await click(".onboarding-step:last-child .onboarding-step__toggle");
    await click(".member-onboarding-checklist__close");
    const root = find(".member-onboarding-checklist");
    const [fade] = root.getAnimations();
    fade.pause();
    checklist.value = buildChecklist();
    await rerender();

    assert.strictEqual(
      fade.playState,
      "idle",
      "the old animation no longer affects the preview"
    );
    assert
      .dom(".onboarding-step")
      .exists({ count: 2 }, "the reset checklist is visible");
  });

  test("renders nothing once dismissed", async function (assert) {
    const checklist = buildChecklist({ dismissed: true });

    await render(
      <template>
        <MemberOnboardingChecklist @checklist={{checklist}} />
      </template>
    );

    assert.dom(".member-onboarding-checklist").doesNotExist();
  });
});
