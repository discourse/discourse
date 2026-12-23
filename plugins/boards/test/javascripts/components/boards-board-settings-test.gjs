import { getOwner } from "@ember/owner";
import { click, fillIn, find, render, typeIn } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import DMenus from "discourse/float-kit/components/d-menus";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import formKit from "discourse/tests/helpers/form-kit-helper";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import {
  moveVia,
  moveViaChord,
} from "discourse/tests/helpers/ui-kit/reorderable-list-helper";
import { i18n } from "discourse-i18n";
import BoardsBoardSettings from "discourse/plugins/boards/discourse/components/modal/boards-board-settings";
import { PRESET_COLUMN_COLORS } from "discourse/plugins/boards/discourse/lib/boards-column-helpers";
import BoardsFabricators from "discourse/plugins/boards/discourse/lib/fabricators";

module(
  "Integration | Component | BoardsBoardSettings | New and existing boards",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      this.fabricators = new BoardsFabricators(getOwner(this));
      this.model = {
        board: null,
        isNew: true,
        onSave: sinon.spy(),
        onDelete: () => {},
      };
      this.closeModal = sinon.spy();
    });

    test("slug placeholder is set to the slugified board name", async function (assert) {
      await render(
        <template>
          <BoardsBoardSettings @inline={{true}} @model={{this.model}} />
        </template>
      );

      assert.dom(".discourse-boards-board-settings-modal").exists();
      await fillIn(".discourse-boards-editable-title__input", "Apollo Program");

      assert.strictEqual(
        formKit().field("slug").inputElement.placeholder,
        "apollo-program"
      );
    });

    test("reports confirmed access loss when the saved modal closes", async function (assert) {
      const group = this.site.groups[0];
      const board = this.fabricators.board();
      board.acl = [
        {
          type: "user",
          id: this.currentUser.id,
          permission: "owner",
          username: this.currentUser.username,
          display_name: this.currentUser.username,
        },
        {
          type: "group",
          id: group.id,
          permission: "manage",
          display_name: group.name,
        },
      ];
      this.model = { ...this.model, board, isNew: false };

      const dialog = getOwner(this).lookup("service:dialog");
      sinon.stub(dialog, "confirm").resolves(true);

      pretender.post("/access-control/evaluate.json", () =>
        response(422, {
          errors: ["You will lose permission to manage this board."],
          extras: {
            current_user_will_lose_permission: true,
            loss_warning_permissions: ["manage"],
          },
        })
      );

      await render(
        <template>
          <BoardsBoardSettings
            @closeModal={{this.closeModal}}
            @inline={{true}}
            @model={{this.model}}
          />
        </template>
      );

      await formKit().submit();

      assert.true(this.model.onSave.calledOnce, "the board is saved");
      assert.deepEqual(
        this.closeModal.firstCall.args,
        [{ reloadAfterSave: true }],
        "the modal requests a reload after it closes"
      );
    });

    test("uses the board ownership capability for existing owner controls", async function (assert) {
      const board = this.fabricators.board();
      board.acl = [
        {
          type: "user",
          id: 7,
          permission: "owner",
          username: "martin",
          display_name: "martin",
        },
      ];
      board.can_manage_acl_owner = false;
      this.model = { ...this.model, board, isNew: false };

      await render(
        <template>
          <BoardsBoardSettings @inline={{true}} @model={{this.model}} />
        </template>
      );

      const ownerPermission =
        '.d-access-control__row[data-row-type="user"][data-row-id="7"] .d-access-control__permission';
      assert
        .dom(ownerPermission)
        .hasAttribute(
          "aria-disabled",
          "true",
          "keeps owner controls disabled without the capability"
        );

      board.can_manage_acl_owner = true;

      await render(
        <template>
          <BoardsBoardSettings @inline={{true}} @model={{this.model}} />
        </template>
      );

      assert
        .dom(ownerPermission)
        .doesNotHaveAttribute(
          "aria-disabled",
          "enables owner controls with the capability"
        );
    });

    test("does not offer additional owners while creating a board", async function (assert) {
      const board = this.fabricators.board();
      board.acl = [
        {
          type: "user",
          id: 7,
          permission: "edit",
          username: "martin",
          display_name: "martin",
        },
      ];
      this.model = { ...this.model, board };

      await render(
        <template>
          <BoardsBoardSettings @inline={{true}} @model={{this.model}} />
        </template>
      );

      await click(
        '.d-access-control__row[data-row-type="user"][data-row-id="7"] .d-access-control__permission'
      );

      assert.dom("[role='listbox']").exists("the permission list is open");
      assert
        .dom("[role='option'][data-value='owner']")
        .doesNotExist("does not offer Owner during board creation");
    });

    test("splits owner users from ordinary ACL entries when saving", async function (assert) {
      const group = this.site.groups[0];
      const board = this.fabricators.board();
      board.acl = [
        {
          type: "user",
          id: 7,
          permission: "owner",
          username: "martin",
          display_name: "martin",
        },
        {
          type: "group",
          id: group.id,
          permission: "manage",
          display_name: group.name,
        },
        {
          type: "user",
          id: 8,
          permission: "owner",
          username: "sam",
          display_name: "sam",
        },
      ];
      board.can_manage_acl_owner = true;
      this.model = { ...this.model, board, isNew: false };
      pretender.post("/access-control/evaluate.json", () => response({}));

      await render(
        <template>
          <BoardsBoardSettings
            @closeModal={{this.closeModal}}
            @inline={{true}}
            @model={{this.model}}
          />
        </template>
      );

      await formKit().submit();

      const savedBoard = this.model.onSave.firstCall.args[0];
      assert.deepEqual(
        savedBoard.owner_user_ids,
        [7, 8],
        "sends owner IDs through the dedicated ownership argument"
      );
      assert.deepEqual(
        savedBoard.acl,
        [
          {
            type: "group",
            id: group.id,
            permission: "manage",
            display_name: group.name,
          },
        ],
        "keeps only ordinary permissions in the ACL argument"
      );
    });

    test("does not submit an owner replacement when creating a board", async function (assert) {
      pretender.post("/access-control/evaluate.json", () => response({}));

      await render(
        <template>
          <BoardsBoardSettings
            @closeModal={{this.closeModal}}
            @inline={{true}}
            @model={{this.model}}
          />
        </template>
      );

      await fillIn(".discourse-boards-editable-title__input", "New board");
      await formKit().submit();

      assert.false(
        Object.hasOwn(this.model.onSave.firstCall.args[0], "owner_user_ids"),
        "leaves initial ownership to the create service"
      );
    });

    test("does not submit owners without the ownership capability", async function (assert) {
      const board = this.fabricators.board();
      board.acl = [
        {
          type: "user",
          id: 7,
          permission: "owner",
          username: "martin",
          display_name: "martin",
        },
      ];
      board.can_manage_acl_owner = false;
      this.model = { ...this.model, board, isNew: false };
      pretender.post("/access-control/evaluate.json", () => response({}));

      await render(
        <template>
          <BoardsBoardSettings
            @closeModal={{this.closeModal}}
            @inline={{true}}
            @model={{this.model}}
          />
        </template>
      );

      await formKit().submit();

      assert.false(
        Object.hasOwn(this.model.onSave.firstCall.args[0], "owner_user_ids"),
        "does not request an ownership change"
      );
    });

    test("default ACL is created using manage board allowed groups and logged in users", async function (assert) {
      await render(
        <template>
          <BoardsBoardSettings @inline={{true}} @model={{this.model}} />
        </template>
      );

      assert.dom(".discourse-boards-board-settings-modal").exists();

      assert.dom(".d-access-control__row.--group[data-row-id='1']").exists();
      assert.dom(".d-access-control__row.--group[data-row-id='2']").exists();
      assert.dom(".d-access-control__row.--group[data-row-id='5']").exists();
    });

    test("default ACL does not include logged_in_users twice if they are in boards_manage_board_allowed_groups", async function (assert) {
      this.siteSettings.boards_manage_board_allowed_groups = "1|2|5";
      await render(
        <template>
          <BoardsBoardSettings @inline={{true}} @model={{this.model}} />
        </template>
      );

      assert.dom(".discourse-boards-board-settings-modal").exists();

      assert.dom(".d-access-control__row.--group[data-row-id='1']").exists();
      assert.dom(".d-access-control__row.--group[data-row-id='2']").exists();
      assert
        .dom(".d-access-control__row.--group[data-row-id='5']")
        .exists({ count: 1 });
    });
  }
);

module(
  "Integration | Component | BoardsBoardSettings | Labels",
  function (hooks) {
    setupRenderingTest(hooks);

    const WRAPPER = ".discourse-boards-label-settings__wrapper";
    const ROW = ".discourse-boards-label-settings__row";
    const ADD_BUTTON = ".discourse-boards-label-settings__add";
    const ERROR_SUMMARY = ".form-kit__errors-summary-list";
    const COLOR_MENU = ".boards-label-color-content";
    const HEX_INPUT = `${COLOR_MENU} .form-kit__control-color-input-hex`;

    function row(position) {
      return `${ROW}:nth-child(${position})`;
    }

    function textInput(position) {
      return `${row(position)} .discourse-boards-label-settings__text input`;
    }

    function tagChooser(position) {
      return `${row(position)} .mini-tag-chooser`;
    }

    function colorButton(position) {
      return `${row(position)} .discourse-boards-label-settings__color-button`;
    }

    function fieldError(position, field) {
      return `${row(position)} .discourse-boards-label-settings__${field} .form-kit__errors`;
    }

    async function enterColor(position, color) {
      await click(colorButton(position));
      await fillIn(HEX_INPUT, color);
      await click(colorButton(position));
    }

    async function renderSettings(context) {
      await render(
        <template>
          <DMenus />
          <BoardsBoardSettings
            @closeModal={{context.closeModal}}
            @inline={{true}}
            @model={{context.model}}
          />
        </template>
      );
    }

    hooks.beforeEach(function () {
      this.siteSettings.tagging_enabled = true;
      const fabricators = new BoardsFabricators(getOwner(this));
      const board = fabricators.board({
        labels: [
          { tag_id: 1, tag_name: "urgent", color: "F87168", text: "Hot" },
          { tag_id: 2, tag_name: "blocked", color: "FCA700", text: null },
        ],
      });
      board.acl = [
        {
          type: "user",
          id: 7,
          permission: "owner",
          username: "martin",
          display_name: "martin",
        },
      ];
      this.model = {
        board,
        isNew: false,
        onSave: sinon.spy(),
        onDelete: () => {},
      };
      this.closeModal = sinon.spy();
      pretender.post("/access-control/evaluate.json", () => response({}));
    });

    test("renders a row for each saved label", async function (assert) {
      await renderSettings(this);

      assert.dom(ROW).exists({ count: 2 });
      assert.dom(textInput(1)).hasValue("Hot");
      assert
        .dom(textInput(2))
        .hasValue("", "an empty label text stays empty")
        .hasAttribute("placeholder", "blocked");
    });

    test("adds, removes, reorders and edits labels before saving", async function (assert) {
      await renderSettings(this);

      await click(".discourse-boards-label-settings__add");
      assert.dom(ROW).exists({ count: 3 }, "adds an empty row");

      await click(`${row(3)} .d-reorderable-list__remove`);
      assert.dom(ROW).exists({ count: 2 }, "removes the row");

      await moveVia("1", "up");
      await fillIn(textInput(1), "Stuck");
      await formKit().submit();

      assert.deepEqual(this.model.onSave.firstCall.args[0].labels, [
        { tag_id: 2, color: "FCA700", text: "Stuck" },
        { tag_id: 1, color: "F87168", text: "Hot" },
      ]);
    });

    test("shows only the add button until there is a label", async function (assert) {
      this.model.board.labels = [];
      await renderSettings(this);

      assert.dom(WRAPPER).doesNotExist();
      assert.dom(ADD_BUTTON).exists();

      await click(ADD_BUTTON);

      assert.dom(WRAPPER).exists();
      assert.dom(ROW).exists({ count: 1 });
    });

    test("announces removing the last label and focuses the add button", async function (assert) {
      const announce = sinon.spy(this.owner.lookup("service:a11y"), "announce");
      await renderSettings(this);

      await click(`${row(2)} .d-reorderable-list__remove`);
      announce.resetHistory();
      await click(`${row(1)} .d-reorderable-list__remove`);

      assert.dom(WRAPPER).doesNotExist();
      assert.dom(ADD_BUTTON).isFocused();
      assert.deepEqual(announce.args, [
        [i18n("reorder.removed", { label: "Hot" })],
      ]);
    });

    test("announces a removal once and focuses the remaining label's remove button", async function (assert) {
      const announce = sinon.spy(this.owner.lookup("service:a11y"), "announce");
      await renderSettings(this);

      await click(`${row(2)} .d-reorderable-list__remove`);

      assert.dom(`${row(1)} .d-reorderable-list__remove`).isFocused();
      assert.dom(ADD_BUTTON).isNotFocused();
      assert.deepEqual(announce.args, [
        [i18n("reorder.removed", { label: "blocked" })],
      ]);
    });

    test("leaves untouched labels out of the save", async function (assert) {
      await renderSettings(this);

      await click(".discourse-boards-editable-title__text");
      await fillIn(".discourse-boards-editable-title__input", "Renamed");
      await formKit().submit();

      const savedBoard = this.model.onSave.firstCall.args[0];
      assert.strictEqual(savedBoard.name, "Renamed");
      assert.false(Object.hasOwn(savedBoard, "labels"));
    });

    test("sends an empty list when every label is removed", async function (assert) {
      await renderSettings(this);

      await click(`${row(2)} .d-reorderable-list__remove`);
      await click(`${row(1)} .d-reorderable-list__remove`);
      await formKit().submit();

      assert.deepEqual(this.model.onSave.firstCall.args[0].labels, []);
    });

    test("saves only the tag id, color and text of a new label", async function (assert) {
      pretender.get("/tags/filter/search", () =>
        response({
          results: [{ id: 3, name: "waiting", text: "waiting", count: 1 }],
        })
      );
      await renderSettings(this);

      await click(".discourse-boards-label-settings__add");
      const chooser = selectKit(tagChooser(3));
      await chooser.expand();
      await chooser.selectRowByName("waiting");
      await formKit().submit();

      assert.deepEqual(this.model.onSave.firstCall.args[0].labels[2], {
        tag_id: 3,
        color: "C97CF4",
        text: "",
      });
    });

    test("gives a new label the first preset color no label uses", async function (assert) {
      this.model.board.labels = [
        { tag_id: 1, tag_name: "urgent", color: "c97cf4", text: null },
        { tag_id: 2, tag_name: "blocked", color: "669DF1", text: null },
      ];
      await renderSettings(this);

      await click(".discourse-boards-label-settings__add");
      assert.true(
        find(colorButton(3)).getAttribute("style").includes("#FCA700"),
        "skips a used color whatever its case"
      );

      await click(".discourse-boards-label-settings__add");
      assert.true(
        find(colorButton(4)).getAttribute("style").includes("#F87168"),
        "skips the color of an unsaved label"
      );
    });

    test("rotates through the preset colors once all are used", async function (assert) {
      this.model.board.labels = PRESET_COLUMN_COLORS.map((color, index) => ({
        tag_id: index + 1,
        tag_name: `tag-${index + 1}`,
        color,
        text: null,
      }));
      await renderSettings(this);

      await click(".discourse-boards-label-settings__add");

      assert.true(
        find(colorButton(PRESET_COLUMN_COLORS.length + 1))
          .getAttribute("style")
          .includes(`#${PRESET_COLUMN_COLORS[0]}`)
      );
    });

    test("asks for a tag in a new row", async function (assert) {
      await renderSettings(this);

      await click(".discourse-boards-label-settings__add");

      const pickTag = i18n("boards.manage.labels_pick_tag");
      assert.strictEqual(selectKit(tagChooser(3)).header().label(), pickTag);
      assert
        .dom(`${tagChooser(3)} .select-kit-header`)
        .hasAria("label", pickTag);
    });

    test("keeps focus in the text input while typing", async function (assert) {
      await renderSettings(this);

      const input = find(textInput(2));
      await typeIn(input, "Stuck");

      assert.strictEqual(find(textInput(2)), input, "keeps the same element");
      assert.dom(input).isFocused().hasValue("Stuck");
    });

    test("moves unsaved text and color with their label", async function (assert) {
      await renderSettings(this);

      await fillIn(textInput(2), "Stuck");
      await enterColor(2, "4bce97");
      await moveViaChord("1", "up");

      assert.dom(textInput(1)).hasValue("Stuck");
      assert.dom(textInput(2)).hasValue("Hot");

      await formKit().submit();

      assert.deepEqual(this.model.onSave.firstCall.args[0].labels, [
        { tag_id: 2, color: "4bce97", text: "Stuck" },
        { tag_id: 1, color: "F87168", text: "Hot" },
      ]);
    });

    test("rejects two labels for the same tag", async function (assert) {
      this.model.board.labels = [
        { tag_id: 1, tag_name: "urgent", color: "F87168", text: "Hot" },
        { tag_id: 1, tag_name: "urgent", color: "FCA700", text: null },
      ];
      await renderSettings(this);

      await formKit().submit();

      const message = i18n("boards.manage.labels_duplicate_tag");
      [1, 2].forEach((position) => {
        assert.dom(fieldError(position, "tag")).includesText(message);
        assert
          .dom(`${ERROR_SUMMARY} li:nth-child(${position})`)
          .hasText(
            `${i18n("boards.manage.labels_tag")} #${position}: ${message}`
          );
      });
      assert.false(this.model.onSave.called, "does not save");
    });

    test("clears row errors on move and removal, then reports the correct row", async function (assert) {
      const anyRowError = `${ROW} .form-kit__errors`;
      await renderSettings(this);

      await click(".discourse-boards-label-settings__add");
      await formKit().submit();
      assert.dom(fieldError(3, "tag")).exists();

      await moveViaChord("2", "up");
      assert.dom(anyRowError).doesNotExist("clears after a move");

      await formKit().submit();
      assert.dom(anyRowError).exists({ count: 1 });
      assert.dom(fieldError(2, "tag")).exists("follows the moved label");

      await click(`${row(1)} .d-reorderable-list__remove`);
      assert.dom(anyRowError).doesNotExist("clears after a removal");

      await formKit().submit();
      assert.dom(anyRowError).exists({ count: 1 });
      assert.dom(fieldError(1, "tag")).exists("follows the remaining label");
      assert.false(this.model.onSave.called, "does not save");
    });

    test("rejects an empty color with the menu closed", async function (assert) {
      await renderSettings(this);

      await enterColor(1, "");
      assert.dom(COLOR_MENU).doesNotExist();
      await formKit().submit();

      assert.dom(fieldError(1, "color")).exists();
      assert.false(this.model.onSave.called, "does not save");
    });

    test("rejects an invalid color with the menu closed", async function (assert) {
      await renderSettings(this);

      await enterColor(2, "ab");
      assert.dom(COLOR_MENU).doesNotExist();
      await formKit().submit();

      const message = i18n("boards.manage.labels_invalid_color");
      assert.dom(fieldError(2, "color")).includesText(message);
      assert
        .dom(`${ERROR_SUMMARY} li`)
        .hasText(`${i18n("boards.manage.labels_color")} #2: ${message}`);
      assert.false(this.model.onSave.called, "does not save");
    });

    test("marks only the colors other labels use", async function (assert) {
      await renderSettings(this);

      await click(colorButton(1));

      assert
        .dom(`${COLOR_MENU} [data-color="FCA700"]`)
        .hasClass("is-used", "marks another label's color");
      assert
        .dom(`${COLOR_MENU} [data-color="F87168"]`)
        .doesNotHaveClass("is-used", "leaves its own color unmarked");
    });

    test("asks the server to leave other labels' tags and synonyms out of the picker", async function (assert) {
      let searchParams;
      pretender.get("/tags/filter/search", (request) => {
        searchParams = new URL(request.url, window.location.origin)
          .searchParams;
        return response({
          results: [{ id: 3, name: "waiting", text: "waiting", count: 1 }],
        });
      });
      await renderSettings(this);

      const chooser = selectKit(tagChooser(1));
      await chooser.expand();

      assert.deepEqual(searchParams.getAll("selected_tag_ids[]"), ["2"]);
      assert.strictEqual(searchParams.get("excludeSynonyms"), "true");
      assert.false(searchParams.has("filterForInput"));
      assert.false(searchParams.has("categoryId"));
      assert
        .dom(`${tagChooser(1)} .select-kit-row[data-name="waiting"]`)
        .exists();
      assert.strictEqual(chooser.header().name(), "urgent");
    });

    test("limits the label text without a counter", async function (assert) {
      await renderSettings(this);

      assert.dom(textInput(1)).hasAttribute("maxlength", "30");
      assert.dom(`${ROW} .form-kit__char-counter`).doesNotExist();
    });

    test("renders handles only when there is something to reorder", async function (assert) {
      await renderSettings(this);
      assert.dom(`${ROW} .d-reorderable-list__handle`).exists({ count: 2 });

      await click(`${row(2)} .d-reorderable-list__remove`);
      assert.dom(ROW).exists({ count: 1 });
      assert.dom(`${ROW} .d-reorderable-list__handle`).doesNotExist();
    });

    test("names every control in a row", async function (assert) {
      await renderSettings(this);

      assert.dom(colorButton(1)).hasAria(
        "label",
        i18n("boards.manage.labels_choose_color", {
          label: "Hot",
          color: "#F87168",
        })
      );
      assert
        .dom(`${tagChooser(1)} .select-kit-header`)
        .hasAria(
          "label",
          i18n("boards.manage.labels_tag_selected", { tag: "urgent" })
        );
      assert
        .dom(textInput(1))
        .hasAria("label", i18n("boards.manage.labels_text_optional"));
      assert
        .dom(`${row(1)} .d-reorderable-list__handle`)
        .hasAria("label", i18n("reorder.handle", { label: "Hot" }));
      assert
        .dom(`${row(1)} .d-reorderable-list__remove`)
        .hasAria("label", i18n("reorder.remove", { label: "Hot" }));
    });

    test("hides labels and leaves them out of the save when tagging is off", async function (assert) {
      this.siteSettings.tagging_enabled = false;

      await render(
        <template>
          <BoardsBoardSettings
            @closeModal={{this.closeModal}}
            @inline={{true}}
            @model={{this.model}}
          />
        </template>
      );

      assert
        .dom(".discourse-boards-board-settings-modal__labels")
        .doesNotExist();

      await formKit().submit();

      assert.false(
        Object.hasOwn(this.model.onSave.firstCall.args[0], "labels"),
        "does not overwrite stored labels"
      );
    });
  }
);
