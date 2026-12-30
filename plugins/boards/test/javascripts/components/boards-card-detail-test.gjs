import { render, triggerEvent, waitFor } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import BoardsCardDetail from "discourse/plugins/boards/discourse/components/modal/boards-card-detail";
import Board from "discourse/plugins/boards/discourse/models/board";

module("Integration | Component | BoardsCardDetail", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.siteSettings.assign_enabled = true;
    pretender.post("/boards/api/boards/1/cards/2/view", () => response({}));
    pretender.get("/boards/api/boards/1/cards/2", () =>
      response({
        card: {
          ...this.model.card,
          cooked_notes: this.cookedNotes,
          attachments: [],
        },
      })
    );
    this.cookedNotes = "<p>Some <strong>bold</strong> notes</p>";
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
    this.cookedNotes = null;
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
    this.cookedNotes = null;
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
    this.cookedNotes = null;
    this.model = {
      board: Board.create({ can_write: false }),
      card: { ...this.card, notes: "Some **bold** <b>notes</b>" },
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
  });

  test("files pasted into the notes appear as card attachments", async function (assert) {
    const filename = "checklist.txt";
    const url = "/uploads/short-url/checklist.txt";
    this.siteSettings.authorized_extensions = "txt";
    pretender.post("/uploads.json", () =>
      response({
        id: 42,
        original_filename: filename,
        extension: "txt",
        human_filesize: "5 Bytes",
        url,
      })
    );
    this.model = {
      board: Board.create({ can_write: true }),
      card: this.card,
    };

    await render(
      <template>
        <BoardsCardDetail @inline={{true}} @model={{this.model}} />
      </template>
    );

    const editor =
      ".discourse-boards-card-detail__notes-editor [contenteditable='true']";
    const fileClipboard = new DataTransfer();
    fileClipboard.items.add(
      new File(["notes"], filename, { type: "text/plain" })
    );
    await triggerEvent(editor, "paste", { clipboardData: fileClipboard });

    const attachment = `.discourse-boards-card-detail__attachments a[href="${url}"]`;
    await waitFor(attachment);
    assert
      .dom(attachment)
      .includesText(filename, "lists the pasted file as an attachment");

    const textClipboard = new DataTransfer();
    textClipboard.setData("text/plain", "Some text");
    await triggerEvent(editor, "paste", { clipboardData: textClipboard });
    assert
      .dom(editor)
      .includesText("Some text", "plain text stays in the notes");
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
