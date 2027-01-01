import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import LiveDashboard from "discourse/plugins/live/admin/components/live-dashboard";

module("Integration | Component | live-dashboard", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    pretender.get("/admin/plugins/live/livekit/status.json", () =>
      response({})
    );
  });

  test("links each user to their admin page", async function (assert) {
    const model = {
      overview: { total_sessions: 1 },
      rooms: [],
      users: [
        {
          user_id: 7,
          username: "Eviltrout",
          avatar_template: "/letter_avatar_proxy/v4/letter/e/f0a364/{size}.png",
        },
      ],
    };
    const controller = {};

    await render(
      <template>
        <LiveDashboard @controller={{controller}} @model={{model}} />
      </template>
    );

    assert
      .dom(".live-dashboard__user-cell")
      .hasAttribute("href", "/admin/users/7/Eviltrout");
  });
});
