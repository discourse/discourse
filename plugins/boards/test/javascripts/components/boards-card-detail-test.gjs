import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import formKit from "discourse/tests/helpers/form-kit-helper";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import BoardsCardDetail from "discourse/plugins/boards/discourse/components/modal/boards-card-detail";
import Board from "discourse/plugins/boards/discourse/models/board";

module("Integration | Component | BoardsCardDetail", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.siteSettings.assign_enabled = true;
    pretender.post("/boards/api/boards/1/cards/2/view", () => response({}));
    this.card = {
      id: 2,
      board_id: 1,
      title: "Test card",
      notes: "Some **bold** notes",
      assigned_to: { type: "User", username: "martin" },
      tags: [{ id: 1, name: "urgent", slug: "urgent" }],
    };
  });

  test("view-only users see the rendered card instead of the form", async function (assert) {
    pretender.get("/boards/api/boards/1/cards/2", () =>
      response({
        card: {
          id: 2,
          cooked_notes: "<p>Some <strong>bold</strong> notes</p>",
        },
      })
    );
    this.model = {
      board: Board.create({ can_write: false }),
      card: this.card,
    };

    await render(
      <template>
        <BoardsCardDetail @inline={{true}} @model={{this.model}} />
      </template>
    );

    assert.dom(".d-modal__title-text").hasText("Test card", "shows the title");
    assert
      .dom(".discourse-boards-card-detail__notes strong")
      .hasText("bold", "renders the cooked notes");
    assert
      .dom(
        ".discourse-boards-card-detail__tags .discourse-tag[data-tag-name='urgent']"
      )
      .exists("shows the tags");
    assert.dom(".form-kit").doesNotExist("does not render the form");
  });

  test("the read-only header shows the onebox title as text", async function (assert) {
    const url = "https://example.com/article";
    const oneboxTitle = "Article about <code>";
    this.model = {
      board: Board.create({ can_write: false }),
      card: {
        ...this.card,
        title: url,
        notes: "",
        inline_onebox_data: { url, title: oneboxTitle },
      },
    };

    await render(
      <template>
        <BoardsCardDetail @inline={{true}} @model={{this.model}} />
      </template>
    );

    assert.dom(".d-modal__title-text").hasText(oneboxTitle);
    assert.dom(".d-modal__title-text code").doesNotExist();
  });

  test("read-only cards with blank notes show only the header", async function (assert) {
    this.model = {
      board: Board.create({ can_write: false }),
      card: { ...this.card, notes: "  " },
    };

    await render(
      <template>
        <BoardsCardDetail @inline={{true}} @model={{this.model}} />
      </template>
    );

    assert.dom(".d-modal__header").hasStyle({ borderBottomWidth: "0px" });
    assert.dom(".d-modal__body").isNotVisible();
  });

  test("archived boards show the rendered card", async function (assert) {
    pretender.get("/boards/api/boards/1/cards/2", () =>
      response({
        card: {
          id: 2,
          cooked_notes: "<p>Some <strong>bold</strong> notes</p>",
        },
      })
    );
    this.model = {
      board: Board.create({ archived: true, can_write: true }),
      card: this.card,
    };

    await render(
      <template>
        <BoardsCardDetail @inline={{true}} @model={{this.model}} />
      </template>
    );

    assert.dom(".form-kit").doesNotExist();
    assert.dom(".discourse-boards-card-detail__notes").exists();
  });

  test("notes not yet cooked show as plain text", async function (assert) {
    pretender.get("/boards/api/boards/1/cards/2", () =>
      response({
        card: {
          id: 2,
          notes: "Some **bold** <b>notes</b>",
          cooked_notes: null,
        },
      })
    );
    this.model = {
      board: Board.create({ can_write: false }),
      card: this.card,
    };

    await render(
      <template>
        <BoardsCardDetail @inline={{true}} @model={{this.model}} />
      </template>
    );

    assert
      .dom(".discourse-boards-card-detail__notes.--plain")
      .hasText("Some **bold** <b>notes</b>", "shows the raw notes, escaped");
    assert.dom(".discourse-boards-card-detail__notes b").doesNotExist();
  });

  test("writers get the form", async function (assert) {
    const url = "https://example.com/article";
    let cookedNotesRequested = false;
    pretender.get("/boards/api/boards/1/cards/2", () => {
      cookedNotesRequested = true;
      return response({ card: {} });
    });
    this.model = {
      board: Board.create({ can_write: true }),
      card: {
        ...this.card,
        title: url,
        inline_onebox_data: { url, title: "Article title" },
      },
    };

    await render(
      <template>
        <BoardsCardDetail @inline={{true}} @model={{this.model}} />
      </template>
    );

    assert.dom(".form-kit").exists();
    assert.dom(".discourse-boards-editable-title__text").hasText(url);
    assert
      .dom(".email-group-user-chooser")
      .doesNotHaveClass("is-disabled", "the form is editable");
    assert
      .dom(".discourse-boards-card-detail__notes")
      .doesNotExist("does not render the read-only notes");
    assert.false(cookedNotesRequested, "does not fetch the cooked notes");
  });

  test("creates a card assigned to a group", async function (assert) {
    let submitted;
    let includeGroups;
    let closed = false;
    const closeModal = () => (closed = true);
    pretender.get("/u/search/users", (request) => {
      includeGroups = request.queryParams.include_groups;
      return response({ users: [], groups: [{ name: "reviewers" }] });
    });
    this.model = {
      board: Board.create({ can_write: true }),
      card: { title: "Review release", notes: "", tags: [] },
      isNew: true,
      onCreateCard: async (updates) => (submitted = updates),
    };

    await render(
      <template>
        <BoardsCardDetail
          @closeModal={{closeModal}}
          @inline={{true}}
          @model={{this.model}}
        />
      </template>
    );
    const chooser = selectKit(".email-group-user-chooser");
    await chooser.expand();
    await chooser.fillInFilter("reviewers");
    await chooser.selectRowByValue("reviewers");
    await formKit().submit();

    assert.strictEqual(
      includeGroups,
      "true",
      "the assignee search includes groups"
    );
    assert.strictEqual(
      submitted?.assigned_to_name,
      "reviewers",
      "creation submits the selected group"
    );
    assert.true(closed, "the modal closes after creating the card");
  });

  test("writers cannot paste files into the notes", async function (assert) {
    this.model = {
      board: Board.create({ can_write: true }),
      card: this.card,
    };

    await render(
      <template>
        <BoardsCardDetail @inline={{true}} @model={{this.model}} />
      </template>
    );

    const editor = document.querySelector(
      ".discourse-boards-card-detail__notes-editor > *"
    );
    const reachedEditor = [];
    editor.addEventListener("paste", (event) => reachedEditor.push(event));

    const paste = (clipboardData) => {
      const event = new Event("paste", { bubbles: true, cancelable: true });
      Object.defineProperty(event, "clipboardData", { value: clipboardData });
      editor.dispatchEvent(event);
      return event;
    };

    const files = new DataTransfer();
    files.items.add(new File(["x"], "image.png", { type: "image/png" }));
    const filePaste = paste(files);

    assert.true(filePaste.defaultPrevented, "blocks the file paste");
    assert.strictEqual(reachedEditor.length, 0, "keeps it from the editor");

    const text = new DataTransfer();
    text.setData("text/plain", "Some text");
    const textPaste = paste(text);

    assert.false(textPaste.defaultPrevented, "allows text pastes");
    assert.strictEqual(reachedEditor.length, 1, "passes text to the editor");
  });

  test("with the new select controls, the assignee shows the held user and holds the picked one", async function (assert) {
    this.siteSettings.assign_enabled = true;
    this.siteSettings.enable_new_select_controls = true;
    pretender.post("/boards/api/boards/1/cards/2/view", () => response({}));
    pretender.get("/u/search/users", () =>
      response({
        users: [{ username: "bob", name: "Bob", avatar_template: "/a/{size}" }],
      })
    );
    this.model = {
      board: Board.create({ can_write: true }),
      card: {
        id: 2,
        board_id: 1,
        title: "Test card",
        assigned_to: { username: "martin" },
      },
    };
    const closeModal = () => {};

    await render(
      <template>
        <BoardsCardDetail
          @closeModal={{closeModal}}
          @inline={{true}}
          @model={{this.model}}
        />
      </template>
    );
    const assignee = dSelect(".d-select-user");
    assert.dSelect(assignee).hasValue("martin");

    await assignee.search("bo");
    await assignee.selectByName("bob");
    assert.dSelect(assignee).hasValue("bob");
  });
});
