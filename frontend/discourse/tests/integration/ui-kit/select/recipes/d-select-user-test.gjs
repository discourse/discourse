import { tracked } from "@glimmer/tracking";
import { array, hash } from "@ember/helper";
import { click, find, findAll, render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import loadAccessibleName from "discourse/lib/load-accessible-name";
import { withPluginApi } from "discourse/lib/plugin-api";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { DSelect } from "discourse/tests/helpers/d-select-helper";
import DSelectUser from "discourse/ui-kit/select/recipes/users/d-select-user";
import { selectOption } from "discourse/ui-kit/select/select-engine";
import { i18n } from "discourse-i18n";

const USERS = [
  {
    username: "Sam",
    name: "Sam Saffron",
    avatar_template: "/a/sam/{size}.png",
  },
  { username: "bob", name: "Bob Ross", avatar_template: "/a/bob/{size}.png" },
  { username: "alice", name: "Alice", avatar_template: "/a/alice/{size}.png" },
  {
    username: "eviltrout",
    name: "Robin Ward",
    avatar_template: "/a/evil/{size}.png",
  },
];

const GROUPS = [
  { name: "team", full_name: "The Team" },
  { name: "Support_Team", full_name: "Support_Team" },
];

const GROUP_FLAGS = [
  "include_groups",
  "include_mentionable_groups",
  "include_messageable_groups",
];

/**
 * Answers user search like the server: by `term`, or by exact `usernames` in any case, with
 * groups only when an include flag is sent. Records every request's params.
 */
function stubUserSearch({ users = USERS, groups = GROUPS } = {}) {
  const requests = [];
  pretender.get("/u/search/users", (request) => {
    const params = request.queryParams;
    requests.push(params);
    const withGroups = GROUP_FLAGS.some((flag) => params[flag] === "true");
    if (params.usernames) {
      const names = params.usernames.split(",").map((n) => n.toLowerCase());
      return response({
        users: users.filter((u) => names.includes(u.username.toLowerCase())),
        groups: withGroups
          ? groups.filter((g) => names.includes(g.name.toLowerCase()))
          : [],
      });
    }
    const term = (params.term ?? "").toLowerCase();
    const matches = (text) => text?.toLowerCase().includes(term);
    return response({
      users: users.filter((u) => matches(u.username) || matches(u.name)),
      groups: withGroups
        ? groups.filter((g) => matches(g.name) || matches(g.full_name))
        : [],
    });
  });
  return requests;
}

/** The option whose text includes `text`. */
function optionNamed(text) {
  return findAll("[role='option']").find((row) =>
    row.textContent.includes(text)
  );
}

/** The labels of the listed options, in order. */
function optionValues() {
  return findAll("[role='option']").map((row) => row.dataset.value);
}

/** Pastes `text` into the field's query input. */
async function paste(text) {
  const clipboardData = new DataTransfer();
  clipboardData.setData("text/plain", text);
  const event = new ClipboardEvent("paste", {
    bubbles: true,
    cancelable: true,
    clipboardData,
  });
  find("[role='combobox']").dispatchEvent(event);
  await settled();
  return event;
}

module(
  "Integration | ui-kit | select | recipes | DSelectUser",
  function (hooks) {
    setupRenderingTest(hooks);

    test("searches users and draws avatar, username, then name", async function (assert) {
      const requests = stubUserSearch();

      await render(<template><DSelectUser /></template>);
      const select = new DSelect();
      await select.open();
      await select.search("bo");

      assert.deepEqual(requests.at(-1), { term: "bo", limit: "6" });
      const row = optionNamed("bob");
      assert.dom(".d-user-option__username", row).hasText("bob");
      assert.dom(".d-user-option__name", row).hasText("Bob Ross");
      assert
        .dom("img.avatar", row)
        .hasAttribute("alt", "", "the avatar doesn't repeat the name");
      assert.strictEqual(
        row.querySelector(".d-user-option").textContent.trim().indexOf("bob"),
        0,
        "the username comes first"
      );
    });

    test("reads a row's username and name as separate words", async function (assert) {
      stubUserSearch();

      await render(<template><DSelectUser /></template>);
      const select = new DSelect();
      await select.open();
      await select.search("bo");

      const row = optionNamed("bob");
      const labelIds = row.getAttribute("aria-labelledby")?.split(/\s+/) ?? [];
      const named = labelIds.length
        ? labelIds.map((id) => document.getElementById(id).textContent)
        : [row.textContent];
      const name = named.join(" ").replace(/\s+/g, " ").trim();
      assert.true(
        name.includes("bob Bob Ross"),
        `a space keeps the two apart in the row's name ("${name}")`
      );
    });

    test("a row's username and name share a baseline", async function (assert) {
      stubUserSearch();

      await render(<template><DSelectUser /></template>);
      const select = new DSelect();
      await select.open();
      await select.search("bo");

      // An empty inline box sits on its line's baseline, so its bottom marks the text's baseline.
      const baseline = (selector) => {
        const probe = document.createElement("span");
        probe.style.display = "inline-block";
        optionNamed("bob").querySelector(selector).append(probe);
        return probe.getBoundingClientRect().bottom;
      };
      const username = baseline(".d-user-option__username");
      const name = baseline(".d-user-option__name");

      assert.true(
        Math.abs(username - name) < 0.5,
        `the smaller name sits on the username's baseline (${username} vs ${name})`
      );
    });

    test("lists recent users before anything is typed, or a topic's when one scopes it", async function (assert) {
      const requests = stubUserSearch();
      const topicId = tracked(undefined);

      await render(
        <template><DSelectUser @topicId={{topicId.value}} /></template>
      );
      const select = new DSelect();
      await select.open();

      assert.deepEqual(requests, [
        { term: "", last_seen_users: "true", limit: "6" },
      ]);
      assert.true(optionValues().length > 0, "the recent users are listed");
      assert
        .dom(".d-select__type-hint")
        .hasText(i18n("select_user.recent_users"), "they aren't everybody");

      await select.search("bo");
      assert.deepEqual(
        requests[1],
        { term: "bo", limit: "6" },
        "a search only finds what it matches"
      );

      await select.close();
      topicId.value = 12;
      await select.open();

      assert.deepEqual(requests[2], { term: "", topic_id: "12", limit: "6" });
      assert.true(optionValues().length > 0, "the topic's users are listed");
      assert.dom(".d-select__type-hint").doesNotExist();
    });

    test("lists nobody before typing without recent users, or with staged ones", async function (assert) {
      const requests = stubUserSearch();
      const staged = tracked(false);

      await render(
        <template>
          <DSelectUser
            @includeStaged={{staged.value}}
            @listRecent={{staged.value}}
          />
        </template>
      );
      const select = new DSelect();

      for (const includeStaged of [false, true]) {
        staged.value = includeStaged;
        await select.open();
        assert
          .dom(".d-select__empty")
          .hasText(
            i18n("select_user.type_to_search"),
            "nothing was searched yet"
          );
        await select.close();
      }
      assert.deepEqual(requests, [], "an empty query sends nothing");
    });

    test("lists the held user first when it isn't a recent one", async function (assert) {
      pretender.get("/u/search/users", ({ queryParams }) =>
        response({
          users: queryParams.usernames
            ? [{ username: "zoe", name: "Zoe Cooper" }]
            : [{ username: "alice" }, { username: "bob" }],
        })
      );

      await render(<template><DSelectUser @value="zoe" /></template>);
      await new DSelect().open();

      assert.deepEqual(optionValues(), ["zoe", "alice", "bob"]);
      assert
        .dom("[role='option'][data-value='zoe']")
        .hasAttribute("aria-selected", "true");
      assert
        .dom(".d-user-option__name", optionNamed("zoe"))
        .hasText("Zoe Cooper");
    });

    test("names the control by what it offers", async function (assert) {
      const accessibleName = await loadAccessibleName();
      const groups = tracked(undefined);
      const emails = tracked(false);
      const multiple = tracked(false);

      await render(
        <template>
          <DSelectUser
            @emails={{emails.value}}
            @includeGroups={{groups.value}}
            @multiple={{multiple.value}}
          />
        </template>
      );
      const name = () => accessibleName(find("[role='combobox']"));

      assert.strictEqual(name(), i18n("select_user.user"));
      multiple.value = true;
      await settled();
      assert.strictEqual(name(), i18n("select_user.users"));
      groups.value = "messageable";
      await settled();
      assert.strictEqual(name(), i18n("select_user.users_or_groups"));
      emails.value = true;
      await settled();
      assert.strictEqual(name(), i18n("select_user.users_groups_or_emails"));
      groups.value = undefined;
      await settled();
      assert.strictEqual(name(), i18n("select_user.users_or_emails"));
      multiple.value = false;
      await settled();
      assert.strictEqual(name(), i18n("select_user.user_or_email"));
    });

    test("resolves held names in one request and keeps their spelling", async function (assert) {
      const requests = stubUserSearch();
      const onChange = sinon.spy();

      await render(
        <template>
          <DSelectUser
            @includeGroups="visible"
            @multiple={{true}}
            @onChange={{onChange}}
            @value={{array "SAM" "support_team" "ghost"}}
          />
        </template>
      );

      assert.deepEqual(requests, [
        { usernames: "SAM,support_team,ghost", include_groups: "true" },
      ]);
      const chips = findAll(".d-select__chip");
      assert.dom(".d-user-option__username", chips[0]).hasText("Sam");
      assert.dom("img.avatar", chips[0]).exists("a held user shows its avatar");
      assert.dom(chips[1]).includesText("Support_Team");
      assert
        .dom(chips[2])
        .includesText("ghost", "an unknown name shows as itself");
      assert
        .dom(chips[2])
        .doesNotIncludeText(
          i18n("d_select.unresolved_value", { value: "ghost" }),
          "not as an unknown item"
        );

      const select = new DSelect();
      await select.open();
      await select.search("bob");
      await click(optionNamed("bob"));

      assert.deepEqual(
        onChange.lastCall.args[0],
        ["SAM", "support_team", "ghost", "bob"],
        "held values keep the spelling they were given"
      );
    });

    test("keeps held users listed and selected", async function (assert) {
      stubUserSearch();

      await render(
        <template>
          <DSelectUser @multiple={{true}} @value={{array "bob"}} />
        </template>
      );
      const select = new DSelect();
      await select.open();
      await select.search("bo");

      assert.dom(optionNamed("bob")).hasAttribute("aria-selected", "true");
    });

    test("a held user's avatar keeps the trigger as tall as plain text", async function (assert) {
      stubUserSearch();

      await render(
        <template>
          <DSelectUser class="with-avatar" @value="bob" />
          <DSelectUser class="plain" @value="ghost" />
        </template>
      );

      assert
        .dom(".with-avatar img.avatar")
        .exists("the known user draws an avatar");
      const withAvatar = find(".d-select.with-avatar").getBoundingClientRect()
        .height;
      const plain = find(".d-select.plain").getBoundingClientRect().height;
      assert.true(
        Math.abs(withAvatar - plain) < 1,
        `the avatar trigger is ${withAvatar}px, the plain one ${plain}px`
      );
    });

    test("matches held names to rows in any case", async function (assert) {
      stubUserSearch();
      const onChange = sinon.spy();

      await render(
        <template>
          <DSelectUser
            @includeGroups="visible"
            @multiple={{true}}
            @onChange={{onChange}}
            @value={{array "sam" "TEAM"}}
          />
        </template>
      );
      const select = new DSelect();
      await select.open();
      await select.search("sam");

      assert
        .dom(optionNamed("Sam Saffron"))
        .hasAttribute("aria-selected", "true", "a held user's row is selected");

      await click(optionNamed("Sam Saffron"));
      assert.deepEqual(
        onChange.lastCall.args[0],
        ["TEAM"],
        "picking the row removes the held name instead of adding a second one"
      );

      await select.search("team");
      assert
        .dom(optionNamed("The Team"))
        .hasAttribute(
          "aria-selected",
          "true",
          "a held group's row is selected"
        );
    });

    test("leaves excluded names and, when asked, the current user out", async function (assert) {
      stubUserSearch();
      const exclude = tracked(["ALICE"]);

      await render(
        <template>
          <DSelectUser
            @exclude={{exclude.value}}
            @excludeCurrentUser={{true}}
          />
        </template>
      );
      const select = new DSelect();
      await select.open();
      await select.search("a");

      assert.deepEqual(
        optionValues(),
        ["Sam"],
        "Alice and the current user, Robin Ward, are left out"
      );

      exclude.value = ["sam"];
      await settled();

      assert.deepEqual(
        optionValues(),
        ["alice"],
        "a changed exclusion reloads the open list"
      );
    });

    test("emits the value and typed items, in single and multiple mode", async function (assert) {
      stubUserSearch();
      const onChange = sinon.spy();
      const held = tracked(null);
      const multiple = tracked(false);
      const change = (value, items) => {
        onChange(value, items);
        held.value = value;
      };

      await render(
        <template>
          <DSelectUser
            @clearMode="button"
            @includeGroups="visible"
            @multiple={{multiple.value}}
            @onChange={{change}}
            @value={{held.value}}
          />
        </template>
      );
      const select = new DSelect();
      await select.open();
      await select.search("team");
      await click(optionNamed("The Team"));

      assert.strictEqual(onChange.lastCall.args[0], "team");
      assert.strictEqual(onChange.lastCall.args[1].type, "group");

      await select.clear();
      assert.strictEqual(onChange.lastCall.args[0], null);
      assert.strictEqual(onChange.lastCall.args[1], null);

      multiple.value = true;
      held.value = [];
      await settled();
      await select.open();
      await select.search("sam");
      await click(optionNamed("Sam"));

      assert.deepEqual(onChange.lastCall.args[0], ["Sam"]);
      assert.deepEqual(
        onChange.lastCall.args[1].map((item) => item.type),
        ["user"]
      );
    });

    test("offers a typed email as a row only when emails are on", async function (assert) {
      stubUserSearch();
      const onChange = sinon.spy();
      const held = tracked([]);
      const change = (value, items) => {
        onChange(value, items);
        held.value = value;
      };

      await render(
        <template>
          <DSelectUser
            @emails={{true}}
            @multiple={{true}}
            @onChange={{change}}
            @value={{held.value}}
          />
        </template>
      );
      const select = new DSelect();
      await select.open();
      await select.search("someone@example.com");

      assert.dom(".d-email-option").hasText("someone@example.com");
      assert.dom(".d-select__option.--create").doesNotExist();
      await click(optionNamed("someone@example.com"));

      assert.deepEqual(onChange.lastCall.args[0], ["someone@example.com"]);
      assert.strictEqual(onChange.lastCall.args[1][0].type, "email");
      assert
        .dom(".d-select__chip .d-email-option .sr-only")
        .hasText(i18n("select_user.email_type"), "the chip says it's an email");
    });

    test("asks for groups in the given scope and marks group chips", async function (assert) {
      const requests = stubUserSearch();

      await render(
        <template>
          <DSelectUser
            @includeGroups="messageable"
            @multiple={{true}}
            @value={{array "team"}}
          />
        </template>
      );
      assert
        .dom(".d-select__chip .d-group-option .sr-only")
        .hasText(i18n("select_user.group_type"), "the chip says it's a group");

      const select = new DSelect();
      await select.open();
      await select.search("tea");

      assert.strictEqual(requests.at(-1).include_messageable_groups, "true");
      assert.dom(".d-group-option .d-icon-users").exists();
      assert
        .dom(".d-select__option-description", optionNamed("team"))
        .hasText("The Team", "a different full name is the description");
      assert
        .dom(".d-select__option-description", optionNamed("Support_Team"))
        .doesNotExist("a full name equal to the name isn't repeated");
    });

    test("pastes a list of names, resolved in one request", async function (assert) {
      const requests = stubUserSearch();
      const held = tracked([]);
      const change = (value) => (held.value = value);

      await render(
        <template>
          <DSelectUser
            @multiple={{true}}
            @onChange={{change}}
            @value={{held.value}}
          />
        </template>
      );
      const select = new DSelect();
      await select.open();
      requests.length = 0;

      const event = await paste("@sam, bob\nghost");

      assert.true(event.defaultPrevented);
      assert.deepEqual(held.value, ["sam", "bob", "ghost"]);
      assert.deepEqual(
        requests,
        [{ usernames: "sam,bob,ghost" }],
        "the pasted names are looked up together"
      );
      assert.dom(".d-select__chip img.avatar").exists({ count: 2 });
    });

    test("a pasted name nobody has is marked as not found", async function (assert) {
      stubUserSearch();
      const held = tracked([]);
      const change = (value) => (held.value = value);

      await render(
        <template>
          <DSelectUser
            @multiple={{true}}
            @onChange={{change}}
            @value={{held.value}}
          />
        </template>
      );
      const select = new DSelect();
      await select.open();
      await paste("bob, ghost");
      await select.close();

      const chip = find(".d-select__chip[data-name='ghost']");
      assert
        .dom(".d-icon-triangle-exclamation", chip)
        .exists("the chip carries a warning icon");
      assert
        .dom(chip)
        .includesText(
          i18n("select_user.unknown_type"),
          "and says it was not found"
        );
      assert
        .dom(".d-select__chip[data-name='bob']")
        .doesNotIncludeText(i18n("select_user.unknown_type"));
    });

    for (const emails of [true, false]) {
      test(`a pasted address is an email chip only where addresses are offered (${emails})`, async function (assert) {
        stubUserSearch();
        const held = tracked([]);
        const change = (value) => (held.value = value);

        await render(
          <template>
            <DSelectUser
              @emails={{emails}}
              @multiple={{true}}
              @onChange={{change}}
              @value={{held.value}}
            />
          </template>
        );
        const select = new DSelect();
        await select.open();
        await paste("ann@example.com");
        await select.close();

        assert.dom(".d-select__chip .d-email-option").exists({
          count: emails ? 1 : 0,
        });
        assert
          .dom(".d-select__chip")
          .includesText(
            emails
              ? i18n("select_user.email_type")
              : i18n("select_user.unknown_type")
          );
      });
    }

    test("leaves a single name, or any paste into a single select, to the browser", async function (assert) {
      stubUserSearch();
      const multiple = tracked(true);

      await render(
        <template><DSelectUser @multiple={{multiple.value}} /></template>
      );
      const select = new DSelect();
      await select.open();

      assert.false((await paste("sam")).defaultPrevented);

      await select.close();
      multiple.value = false;
      await settled();
      await select.open();

      assert.false((await paste("sam, bob")).defaultPrevented);
    });

    test("shows a user's status only when asked", async function (assert) {
      stubUserSearch({
        users: [
          {
            username: "bob",
            name: "Bob Ross",
            avatar_template: "/a/bob/{size}.png",
            status: { emoji: "palm_tree", description: "On vacation" },
          },
        ],
      });
      const showStatus = tracked(false);

      await render(
        <template><DSelectUser @showStatus={{showStatus.value}} /></template>
      );
      const select = new DSelect();
      await select.open();
      await select.search("bob");

      assert.dom(".d-select__option-description").doesNotExist();

      await select.close();
      showStatus.value = true;
      await settled();
      await select.open();
      await select.search("bob");

      assert.dom(".d-select__option-description").hasText("On vacation");
      assert
        .dom(".d-user-option__status img.emoji")
        .hasAttribute("alt", "", "the emoji doesn't add its code to the name");
      assert.dom("[role='option'] [role='button']").doesNotExist();
    });

    test("an action row draws its icon property once", async function (assert) {
      stubUserSearch();
      withPluginApi((api) =>
        api.registerValueTransformer("select-customizations", ({ value }) =>
          value.forKind("select-user", (spec) =>
            spec.content((options) => [
              selectOption(
                { id: "invite", name: "Invite someone" },
                { icon: "envelope", position: "sticky", onSelect() {} }
              ),
              ...options,
            ])
          )
        )
      );

      await render(<template><DSelectUser /></template>);
      await new DSelect().open();

      const row = find("[role='option'][data-value='invite']");
      assert.dom(row).hasText("Invite someone");
      assert
        .dom(".d-icon-envelope", row)
        .exists({ count: 1 }, "the row draws the resolved option's icon once");
    });

    test("an action row's record field named icon draws nothing", async function (assert) {
      stubUserSearch();
      withPluginApi((api) =>
        api.registerValueTransformer("select-customizations", ({ value }) =>
          value.forKind("select-user", (spec) =>
            spec.content((options) => [
              selectOption(
                { id: "invite", name: "Invite someone", icon: "envelope" },
                { position: "sticky", onSelect() {} }
              ),
              ...options,
            ])
          )
        )
      );

      await render(<template><DSelectUser /></template>);
      await new DSelect().open();

      const row = find("[role='option'][data-value='invite']");
      assert.dom(row).hasText("Invite someone");
      assert
        .dom(".d-icon-envelope", row)
        .doesNotExist("only the icon property is drawn");
    });

    test("sends search options from the call site and from customizations", async function (assert) {
      const requests = stubUserSearch();
      withPluginApi((api) =>
        api.registerValueTransformer("select-customizations", ({ value }) =>
          value.forKind("select-user", (spec) =>
            spec.config((current) => ({
              searchParams: { ...current.searchParams, assignable: true },
            }))
          )
        )
      );

      await render(
        <template>
          <DSelectUser @searchParams={{hash canReview=true}} />
        </template>
      );
      const select = new DSelect();
      await select.open();
      await select.search("bob");

      assert.deepEqual(requests, [
        {
          term: "",
          limit: "6",
          last_seen_users: "true",
          can_review: "true",
          assignable: "true",
        },
        { term: "bob", limit: "6", can_review: "true", assignable: "true" },
      ]);
    });

    test("lists the call site's special rows first and resolves them locally", async function (assert) {
      const requests = stubUserSearch();
      const special = () => [{ id: "author", name: "Topic author" }];

      await render(
        <template>
          <DSelectUser @extraOptions={{special}} @value="author" />
        </template>
      );

      assert.dom(".d-select__trigger").includesText("Topic author");
      assert.deepEqual(requests, [], "a special value is never looked up");
    });

    test("lists a call site's special rows before anything is typed, then above the matches", async function (assert) {
      const requests = stubUserSearch();
      const special = () => [{ id: "author", name: "Topic author" }];

      await render(
        <template>
          <DSelectUser @extraOptions={{special}} @includeGroups="visible" />
        </template>
      );
      const select = new DSelect();
      await select.open();

      assert.strictEqual(optionValues()[0], "author");
      assert.strictEqual(requests[0].last_seen_users, "true");
      assert.true(optionValues().length > 1, "then the recent users");
      assert
        .dom(".d-select__type-hint")
        .hasText(i18n("select_user.recent_users_with_groups"));

      await select.search("bo");
      assert.deepEqual(optionValues(), ["author", "bob"]);
      assert.dom(".d-select__type-hint").doesNotExist();
    });

    module("with a call-site loader", function () {
      /** Groups g1 to g8, more than the user search's six rows. */
      const MANY_GROUPS = [1, 2, 3, 4, 5, 6, 7, 8].map((n) => ({
        id: 100 + n,
        name: `g${n}`,
        full_name: `Group ${n}`,
      }));

      /**
       * A loader like an endpoint answering the user search's shape: groups and users whose
       * name includes the term. Records every term it is asked.
       */
      function stubLoader({ users = [], groups = MANY_GROUPS } = {}) {
        const terms = [];
        const load = (term) => {
          terms.push(term);
          const matches = (text) =>
            text?.toLowerCase().includes(term.toLowerCase());
          return Promise.resolve({
            users: users.filter((u) => matches(u.username) || matches(u.name)),
            groups: groups.filter(
              (g) => matches(g.name) || matches(g.full_name)
            ),
          });
        };
        return { load, terms };
      }

      test("lists the loader's rows before anything is typed, all of them, without the user search", async function (assert) {
        const requests = stubUserSearch();
        const { load, terms } = stubLoader();

        await render(
          <template>
            <DSelectUser @includeGroups="visible" @load={{load}} />
          </template>
        );
        const select = new DSelect();
        await select.open();

        assert.deepEqual(terms, [""], "the loader answers the empty query");
        assert.deepEqual(requests, [], "the user search is not asked");
        assert.deepEqual(
          optionValues(),
          MANY_GROUPS.map((group) => group.name),
          "every row the loader answers is listed"
        );
        assert.dom(".d-select__type-hint").doesNotExist();
        assert
          .dom(".d-group-option .d-icon-users", optionNamed("g1"))
          .exists("a group row is drawn as one");
      });

      test("searches the loader as typed, draws its users and leaves excluded names out", async function (assert) {
        const { load, terms } = stubLoader({ users: USERS, groups: [] });

        await render(
          <template>
            <DSelectUser @exclude={{array "ALICE"}} @load={{load}} />
          </template>
        );
        const select = new DSelect();
        await select.open();
        await select.search("a");

        assert.strictEqual(terms.at(-1), "a");
        assert.deepEqual(
          optionValues(),
          ["Sam", "eviltrout"],
          "Alice is left out, and the rest keep the search's ranking"
        );
        assert
          .dom(".d-user-option__name", optionNamed("Sam"))
          .hasText("Sam Saffron", "a user row is drawn as one");
      });

      test("a disabled record shows its reason beside its full name and can't be picked", async function (assert) {
        const onChange = sinon.spy();
        const { load } = stubLoader({
          groups: [
            {
              id: 4,
              name: "anonymous_users",
              full_name: "Anonymous users",
              disabled: true,
              disabledReason: "Not allowed",
            },
          ],
        });

        await render(
          <template>
            <DSelectUser
              @includeGroups="visible"
              @load={{load}}
              @onChange={{onChange}}
            />
          </template>
        );
        const select = new DSelect();
        await select.open();
        const row = optionNamed("anonymous_users");

        assert.dom(row).hasAttribute("aria-disabled", "true");
        assert
          .dom(".d-group-option__reason", row)
          .hasText("Not allowed", "the reason is drawn in the row");
        assert
          .dom(".d-select__option-description", row)
          .hasText("Anonymous users", "the full name stays");

        await click(row);
        assert.false(onChange.called, "the row is not picked");
      });

      test("a loader's options keep their settings on the rows the picker draws", async function (assert) {
        const onChange = sinon.spy();
        const removed = [];
        const team = { id: 7, name: "team", full_name: "The team" };
        const load = () =>
          Promise.resolve({
            users: [
              selectOption(
                { username: "bob", name: "Bob Ross" },
                { disabled: true }
              ),
              { username: "alice", name: "Alice" },
            ],
            groups: [
              selectOption(team, {
                description: "Everyone on call",
                onSelect: (control, record) => removed.push(record),
              }),
            ],
          });

        await render(
          <template>
            <DSelectUser
              @includeGroups="visible"
              @load={{load}}
              @onChange={{onChange}}
            />
          </template>
        );
        const select = new DSelect();
        await select.open();

        assert
          .dom(optionNamed("Bob Ross"))
          .hasAttribute("aria-disabled", "true", "the caller's setting holds");
        assert
          .dom(optionNamed("Alice"))
          .doesNotHaveAttribute("aria-disabled", "a bare row keeps none");
        assert
          .dom(".d-select__option-description", optionNamed("team"))
          .hasText("Everyone on call", "the caller's description wins");

        await click(optionNamed("team"));
        assert.deepEqual(
          removed,
          [team],
          "the action gets the caller's record"
        );
        assert.false(onChange.called, "the action picks nothing");
      });

      test("reads a disabled group's name and reason as separate words", async function (assert) {
        const { load } = stubLoader({
          groups: [
            {
              id: 4,
              name: "anonymous_users",
              full_name: "Anonymous users",
              disabled: true,
              disabledReason: "Not allowed",
            },
          ],
        });

        await render(
          <template>
            <DSelectUser @includeGroups="visible" @load={{load}} />
          </template>
        );
        const select = new DSelect();
        await select.open();

        const row = optionNamed("anonymous_users");
        const labelIds =
          row.getAttribute("aria-labelledby")?.split(/\s+/) ?? [];
        const named = labelIds.length
          ? labelIds.map((id) => document.getElementById(id).textContent)
          : [row.textContent];
        const name = named.join(" ").replace(/\s+/g, " ").trim();
        assert.true(
          name.includes("anonymous_users Not allowed"),
          `a space keeps the two apart in the row's name ("${name}")`
        );
      });

      test("emits each pick with its record id, and whether a group is automatic", async function (assert) {
        const onChange = sinon.spy();
        const { load } = stubLoader({
          users: [{ id: 7, username: "bob", name: "Bob Ross" }],
          groups: [{ id: 3, name: "staff", automatic: true }],
        });

        await render(
          <template>
            <DSelectUser
              @includeGroups="visible"
              @load={{load}}
              @onChange={{onChange}}
            />
          </template>
        );
        const select = new DSelect();
        await select.open();
        await click(optionNamed("staff"));
        const group = onChange.lastCall.args[1];
        await select.open();
        await select.search("bob");
        await click(optionNamed("bob"));
        const user = onChange.lastCall.args[1];

        assert.deepEqual(
          [group.type, group.sourceId, group.automatic],
          ["group", 3, true]
        );
        assert.deepEqual([user.type, user.sourceId], ["user", 7]);
      });

      test("still looks held names up through the user search", async function (assert) {
        const requests = stubUserSearch();
        const { load, terms } = stubLoader();

        await render(
          <template><DSelectUser @load={{load}} @value="bob" /></template>
        );

        assert.dom(".d-select__trigger").includesText("bob");
        assert.deepEqual(
          requests.map((params) => params.usernames),
          ["bob"],
          "the held name is looked up"
        );
        assert.deepEqual(terms, [], "the loader answers searches only");
      });

      test("reloads when its load context changes", async function (assert) {
        const scope = tracked("a");
        const terms = [];
        const load = (term) => {
          terms.push(`${scope.value}:${term}`);
          return { groups: [{ name: `${scope.value}-group` }] };
        };

        await render(
          <template>
            <DSelectUser
              @includeGroups="visible"
              @load={{load}}
              @loadContext={{hash scope=scope.value}}
            />
          </template>
        );
        const select = new DSelect();
        await select.open();
        assert.deepEqual(optionValues(), ["a-group"]);

        scope.value = "b";
        await settled();

        assert.deepEqual(optionValues(), ["b-group"], "the list reloads");
        assert.deepEqual(terms, ["a:", "b:"]);
      });
    });

    test("carries both legacy names, since the old choosers answered to both", async function (assert) {
      stubUserSearch();

      await render(
        <template>
          <DSelectUser class="a" />
          <DSelectUser class="b" @legacyKind="user-chooser" />
        </template>
      );

      assert.dom(".a.d-select").hasClass("user-chooser");
      assert.dom(".a.d-select").hasClass("email-group-user-chooser");
      assert.dom(".b.d-select").hasClass("user-chooser");
      assert
        .dom(".b.d-select")
        .doesNotHaveClass(
          "email-group-user-chooser",
          "a call site can narrow it"
        );
    });
  }
);
