import { click, fillIn, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

acceptance("Live | Admin rooms", function (needs) {
  needs.user({ admin: true });
  needs.settings({ live_enabled: true, chat_enabled: false });

  let rooms = [];
  let endedRoomIds = [];

  needs.hooks.beforeEach(() => {
    rooms = [];
    endedRoomIds = [];
  });

  needs.pretender((server, helper) => {
    server.get("/admin/plugins/live.json", () =>
      helper.response({
        id: "live",
        name: "live",
        enabled: true,
        has_settings: true,
        humanized_name: "Live",
        admin_route: {
          label: "live.admin.title",
          location: "live",
          use_new_show_route: true,
        },
      })
    );

    server.get("/live/rooms.json", () => helper.response({ rooms: [] }));

    server.get("/admin/plugins/live/rooms.json", () =>
      helper.response({ rooms })
    );

    server.post("/admin/plugins/live/rooms.json", (request) => {
      const room = {
        ...JSON.parse(request.requestBody).room,
        id: 42,
        member_count: 0,
        created_at: new Date().toISOString(),
      };
      rooms.push(room);
      return helper.response(201, { room });
    });

    server.post("/admin/plugins/live/rooms/:id/end_call", (request) => {
      endedRoomIds.push(request.params.id);
      return helper.response({});
    });
  });

  // parity: plugin-live.rooms.new
  test("room name links to the edit page after creating a room", async function (assert) {
    await visit("/admin/plugins/live/live-rooms");
    await click(".live-admin__create-btn");
    await fillIn("input[name='name']", "Lounge");
    await click(".form-kit__button.btn-primary");

    assert
      .dom(".live-rooms__name-link")
      .hasAttribute("href", "/admin/plugins/live/live-rooms/42");
  });

  // parity: plugin-live.rooms.end-call.ui
  test("ends a live call from the rooms list after confirming", async function (assert) {
    rooms = [
      {
        id: 7,
        name: "Lounge",
        live_participant_count: 2,
        member_count: 0,
        created_at: new Date().toISOString(),
      },
    ];

    await visit("/admin/plugins/live/live-rooms");
    await click(".live-rooms__end-call");
    await click(".dialog-footer .btn-primary");

    assert.deepEqual(endedRoomIds, ["7"], "asks the server to end the call");
    assert
      .dom(".live-rooms__end-call")
      .doesNotExist("hides the control once the call is over");
  });
});
