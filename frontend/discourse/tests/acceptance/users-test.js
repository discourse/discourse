import {
  click,
  currentURL,
  findAll,
  triggerKeyEvent,
  visit,
} from "@ember/test-helpers";
import { test } from "qunit";
import { cloneJSON } from "discourse/lib/object";
import directoryFixtures from "discourse/tests/fixtures/directory-fixtures";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import dSelect from "discourse/tests/helpers/d-select-helper";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

acceptance("User Directory", function () {
  test("Visit Page", async function (assert) {
    await visit("/u");
    assert.dom(document.body).hasClass("users-page", "has the body class");
    assert
      .dom(".directory .directory-table .directory-table__row")
      .exists("has a list of users");
  });

  test("Visit All Time", async function (assert) {
    await visit("/u?period=all");
    assert.dom(".time-read").exists("has time read column");
  });

  test("Visit Without Usernames", async function (assert) {
    await visit("/u?exclude_usernames=system");
    assert.dom(document.body).hasClass("users-page", "has the body class");
    assert
      .dom(".directory .directory-table .directory-table__row")
      .exists("has a list of users");
  });

  test("Visit With Group Exclusion", async function (assert) {
    let queryParams;

    pretender.get("/directory_items", (request) => {
      queryParams = request.queryParams;

      return response(cloneJSON(directoryFixtures["directory_items"]));
    });

    await visit("/u?exclude_groups=trust_level_0");

    assert.strictEqual(
      queryParams.exclude_groups,
      "trust_level_0",
      "includes the right query param in the API call"
    );
  });

  test("Searchable user fields display as links", async function (assert) {
    pretender.get("/directory_items", () => {
      return response(cloneJSON(directoryFixtures["directory_items"]));
    });

    await visit("/u");

    assert
      .dom(
        ".directory .directory-table__body .directory-table__row:first-child .directory-table__value--user-field a"
      )
      .exists("User field is displayed as a link");

    assert
      .dom(
        ".directory .directory-table__body .directory-table__row:first-child .directory-table__value--user-field a"
      )
      .hasAttribute(
        "href",
        "/u?name=Blue&order=likes_received",
        "The link points to the correct URL"
      );

    assert
      .dom(
        ".directory .directory-table__body .directory-table__row:first-child .directory-table__value--user-field a"
      )
      .hasText("Blue", "Link text is correct");
  });

  test("Visit With Group Filter", async function (assert) {
    await visit("/u?group=trust_level_0");
    assert.dom(document.body).hasClass("users-page", "has the body class");
    assert
      .dom(".directory .directory-table .directory-table__row")
      .exists("has a list of users");
  });

  test("Custom user fields are present", async function (assert) {
    await visit("/u");

    assert
      .dom(
        ".directory .directory-table__body .directory-table__row:first-child .directory-table__value--user-field"
      )
      .hasText("Blue");
  });

  test("Can sort table via keyboard", async function (assert) {
    await visit("/u");

    const secondHeading =
      ".users-directory .directory-table__header div:nth-child(2) .header-contents";

    await triggerKeyEvent(secondHeading, "keypress", "Enter");

    assert
      .dom(`${secondHeading} .d-icon-chevron-up`)
      .exists("list has been sorted");
  });

  test("Visit with no users", async function (assert) {
    pretender.get("/directory_items", () => {
      return response({
        directory_items: [],
        meta: {
          last_updated_at: "2024-05-13T18:42:32.000Z",
          total_rows_directory_items: 0,
        },
      });
    });
    await visit("/u");

    assert
      .dom(".empty-state__body")
      .hasText(
        i18n("directory.no_results.body"),
        "a JIT message is shown when there are no users"
      );
  });

  test("Visit with no search results", async function (assert) {
    pretender.get("/directory_items", () => {
      return response({
        directory_items: [],
        meta: {
          last_updated_at: "2024-05-13T18:42:32.000Z",
          total_rows_directory_items: 0,
        },
      });
    });
    await visit("/u?name=somenamethatdoesnotexist");

    assert
      .dom(".empty-state__body")
      .hasText(
        i18n("directory.no_results_with_search"),
        "a different JIT message is used when there are no results for the search term"
      );
  });
});

acceptance("User directory - Request optimization", function (needs) {
  needs.user();

  test("Only makes one request when sorting changes", async function (assert) {
    await visit("/u");

    // Clear request history after initial page load
    pretender.handledRequests.length = 0;

    await click(
      ".users-directory .directory-table__header div:nth-child(2) .header-contents"
    );

    // Count requests by URL
    const directoryRequests = pretender.handledRequests.filter(({ url }) =>
      url.startsWith("/directory_items")
    );

    const groupsRequests = pretender.handledRequests.filter(({ url }) =>
      url.startsWith("/groups/search.json")
    );

    const columnsRequests = pretender.handledRequests.filter(({ url }) =>
      url.startsWith("/directory-columns.json")
    );

    assert.strictEqual(
      directoryRequests.length,
      1,
      "makes exactly one directory_items request when sorting changes"
    );

    assert.strictEqual(
      groupsRequests.length,
      0,
      "does not make additional groups/search.json requests when sorting changes"
    );

    assert.strictEqual(
      columnsRequests.length,
      0,
      "does not refetch directory-columns.json when sorting changes"
    );
  });
});

acceptance("User directory - Editing columns", function (needs) {
  needs.user({ moderator: true, admin: true });

  test("The automatic columns are checked and the user field columns are unchecked by default", async function (assert) {
    await visit("/u");
    await click(".open-edit-columns-btn");

    assert
      .dom(".edit-directory-columns-container .edit-directory-column")
      .exists({ count: 9 });

    assert
      .dom(
        ".edit-directory-columns-container .edit-directory-column input[type='checkbox']:checked"
      )
      .exists({ count: 7 });

    assert
      .dom(
        ".edit-directory-columns-container .edit-directory-column input[type='checkbox']:not(:checked)"
      )
      .exists({ count: 2 });
  });

  const fetchColumns = function () {
    return findAll(".edit-directory-columns-container .edit-directory-column");
  };

  test("Reordering and restoring default positions", async function (assert) {
    await visit("/u");
    await click(".open-edit-columns-btn");

    let columns;
    columns = fetchColumns();
    assert.dom(".column-name", columns[3]).hasText("Replies Posted");
    assert.dom(".column-name", columns[4]).hasText("Topics Viewed");

    // Click on row 4 and see if they are swapped
    await click(columns[4].querySelector(".move-column-up"));

    columns = fetchColumns();
    assert.dom(".column-name", columns[3]).hasText("Topics Viewed");
    assert.dom(".column-name", columns[4]).hasText("Replies Posted");

    const moveUserFieldColumnUpBtn =
      columns[columns.length - 1].querySelector(".move-column-up");
    await click(moveUserFieldColumnUpBtn);
    await click(moveUserFieldColumnUpBtn);
    await click(moveUserFieldColumnUpBtn);
    await click(moveUserFieldColumnUpBtn);

    columns = fetchColumns();
    assert.dom(".column-name", columns[4]).hasText("Favorite Color");
    assert.dom(".column-name", columns[5]).hasText("Replies Posted");

    // Now click restore default and check order of column names
    await click(".reset-to-default");

    let columnNames = findAll(
      ".edit-directory-columns-container .edit-directory-column .column-name"
    );
    columnNames = columnNames.map((el) => el.textContent.trim());
    assert.deepEqual(columnNames, [
      "Received",
      "Given",
      "Topics Created",
      "Replies Posted",
      "Topics Viewed",
      "Posts Read",
      "Days Visited",
      "[en.an_extra_field]",
      "Favorite Color",
    ]);
  });
});

acceptance(
  "User Directory | period with new select controls",
  function (needs) {
    needs.settings({ enable_new_select_controls: true });

    test("picking a period lists the users for it", async function (assert) {
      let requestedPeriod;
      pretender.get("/directory_items", (request) => {
        requestedPeriod = request.queryParams.period;
        return response(cloneJSON(directoryFixtures["directory_items"]));
      });

      await visit("/u");
      const period = ".directory-period-trigger";

      assert.dSelect(period).hasValue("weekly");

      await dSelect(period).open();
      await dSelect(period).select("all");

      assert.strictEqual(
        new URL(currentURL(), "http://localhost").searchParams.get("period"),
        "all"
      );
      assert.strictEqual(requestedPeriod, "all", "asks for the period's users");
      assert.dSelect(period).hasValue("all");
    });
  }
);

acceptance(
  "User Directory | group filter with new select controls",
  function (needs) {
    const GROUP = ".directory-group-selector";
    let requestedGroup;

    needs.user();
    needs.settings({ enable_new_select_controls: true });
    needs.site({
      groups: [
        {
          id: 10,
          name: "trust_level_0",
          full_name: "Trust Level 0",
          automatic: true,
        },
        {
          id: 11,
          name: "trust_level_1",
          full_name: "Trust Level 1",
          automatic: true,
        },
        { id: 41, name: "chess", full_name: "Chess club", automatic: false },
      ],
    });
    needs.pretender((server, helper) => {
      server.get("/groups/search.json", () =>
        helper.response([
          {
            id: 41,
            name: "chess",
            full_name: "Chess club",
            can_see_members: true,
          },
          { id: 42, name: "cyclists", full_name: null, can_see_members: true },
          { id: 43, name: "secret", full_name: null, can_see_members: false },
        ])
      );
      server.get("/directory_items", (request) => {
        requestedGroup = request.queryParams.group;
        return helper.response(cloneJSON(directoryFixtures["directory_items"]));
      });
    });

    test("picking a group lists its members, and all groups removes the filter", async function (assert) {
      await visit("/u");

      assert
        .dom(`${GROUP} [role='combobox']`)
        .hasAria("label", i18n("select_group.group"));
      assert.dSelect(GROUP).hasNoSelection();
      assert.dSelect(GROUP).hasLabel(i18n("directory.group.all"));

      await dSelect(GROUP).open();
      assert.dSelect(GROUP).hasOption("chess");
      assert.dSelect(GROUP).hasOption("cyclists");
      assert
        .dSelect(GROUP)
        .hasNoOption("secret", "leaves out a group whose members are hidden");

      await dSelect(GROUP).select("chess");
      assert.true(currentURL().includes("group=chess"));
      assert.strictEqual(requestedGroup, "chess");
      assert.dSelect(GROUP).hasName("Chess club");

      await dSelect(GROUP).open();
      assert
        .dom("[role='option']")
        .exists({ count: 3 }, "lists the picked group once");

      await click("[role='option'].--none");
      assert.false(currentURL().includes("group="));
      assert.dSelect(GROUP).hasLabel(i18n("directory.group.all"));
    });

    test("offers the automatic group the URL holds, until another is picked", async function (assert) {
      await visit("/u?group=trust_level_0");

      assert.dSelect(GROUP).hasValue("trust_level_0");
      assert.dSelect(GROUP).hasName("Trust Level 0");

      await dSelect(GROUP).open();
      assert.dSelect(GROUP).hasOption("trust_level_0");
      assert
        .dSelect(GROUP)
        .hasNoOption("trust_level_1", "adds no other automatic group");

      await dSelect(GROUP).select("cyclists");
      await dSelect(GROUP).open();
      assert.dSelect(GROUP).hasNoOption("trust_level_0");
    });
  }
);
