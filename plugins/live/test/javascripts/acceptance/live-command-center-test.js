import { fillIn, triggerKeyEvent, visit } from "@ember/test-helpers";
import { test } from "qunit";
import {
  acceptance,
  metaModifier,
} from "discourse/tests/helpers/qunit-helpers";

acceptance("Live | Command center", function (needs) {
  needs.user();
  needs.settings({ live_enabled: true, enable_command_center: true });

  needs.pretender((server, helper) => {
    server.get("/u/search/users", () =>
      helper.response({ users: [], groups: [] })
    );

    server.get("/live/rooms.json", () =>
      helper.response({
        rooms: [
          {
            id: 1,
            name: "Watercooler",
            slug: "watercooler",
            public: true,
            room_type: "open",
            active_participants: [
              {
                id: 2,
                username: "jane",
                name: "Jane",
                avatar_template: "/letter_avatar_proxy/v4/letter/j/{size}.png",
              },
            ],
          },
          {
            id: 2,
            name: "Town Hall",
            slug: "town-hall",
            public: true,
            room_type: "stage",
            active_participants: [],
          },
        ],
        can_create_room: false,
      })
    );
  });

  test("matches open and stage live rooms in main flow without broken navigation links", async function (assert) {
    await visit("/latest");
    await triggerKeyEvent(document, "keydown", "K", metaModifier);

    assert
      .dom('[data-group="navigation"] a[href="#"]')
      .doesNotExist("does not surface non-navigable # sidebar links");

    await fillIn(".command-center__input", "water");
    assert
      .dom('[data-group="live"] [data-command-id="live:room:1"]')
      .exists("surfaces matching open room under Live rooms group");
    assert
      .dom('[data-group="live"] [data-command-id="live:room:1"]')
      .hasAttribute("href", "/live/r/watercooler", "links to live room route");
    assert
      .dom(
        '[data-group="live"] [data-command-id="live:room:1"] .command-center__item-subtitle'
      )
      .doesNotExist("does not render subtitle on open live room items");

    await fillIn(".command-center__input", "hall");
    assert
      .dom('[data-group="live"] [data-command-id="live:room:2"]')
      .exists("surfaces matching stage room under Live rooms group");
    assert
      .dom(
        '[data-group="live"] [data-command-id="live:room:2"] .command-center__item-subtitle'
      )
      .doesNotExist("does not render subtitle on stage live room items");

    await fillIn(".command-center__input", "jane");
    assert
      .dom('[data-group="live"] [data-command-id="live:room:1"]')
      .exists("matches room by active participant username");
  });
});
