import { click, render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import ModalContainer from "discourse/components/modal-container";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import { i18n } from "discourse-i18n";
import BoardsAddTopicAsCard from "discourse/plugins/boards/discourse/components/modal/boards-add-topic-as-card";

const MODAL = ".discourse-boards-add-topic-as-card-modal";
const SELECT = `${MODAL} .d-select`;
const SEARCH = `${SELECT} [role='combobox']`;
const ADD = `${MODAL} .d-modal__footer .btn-primary`;

const TOPICS = [
  {
    id: 101,
    title: "Rocket launch checklist",
    fancy_title: "Rocket launch checklist",
  },
  {
    id: 202,
    title: "Payload integration notes",
    fancy_title: "Payload integration notes",
  },
];

/** The titles of the listed topics, in order. */
function optionTitles() {
  return dSelect(SELECT)
    .optionElements()
    .map((row) =>
      row.querySelector(".d-topic-option__title").textContent.trim()
    );
}

module(
  "Integration | Component | BoardsAddTopicAsCard | new select controls",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(async function () {
      this.siteSettings.enable_new_select_controls = true;
      this.searches = [];
      pretender.get("/search/query", (request) => {
        const term = request.queryParams.term.trim();
        this.searches.push(request.queryParams);
        const found = TOPICS.filter((topic) =>
          topic.title.toLowerCase().includes(term.toLowerCase())
        );
        return response({
          topics: found,
          posts: found.map((topic) => ({
            id: topic.id * 10,
            topic_id: topic.id,
          })),
        });
      });

      this.onAddTopicAsCard = sinon.spy();
      await render(<template><ModalContainer /></template>);
      this.owner.lookup("service:modal").show(BoardsAddTopicAsCard, {
        model: { onAddTopicAsCard: this.onAddTopicAsCard },
      });
      await settled();
    });

    test("searches every topic by title, URL or id", async function (assert) {
      await dSelect(SELECT).search("rocket");

      assert.deepEqual(this.searches, [
        { term: "rocket ", type_filter: "topic", search_for_id: "true" },
      ]);
      assert.deepEqual(optionTitles(), ["Rocket launch checklist"]);
    });

    test("pressing a topic holds it, and the button adds it as a card", async function (assert) {
      const select = dSelect(SELECT);
      await select.search("notes");
      await select.selectByIndex(0);

      assert.false(this.onAddTopicAsCard.called, "picking alone adds nothing");
      assert.dom(MODAL).exists("the modal stays open");
      assert
        .dSelect(select)
        .hasName("Payload integration notes", "the field holds the topic");

      await click(ADD);
      assert.deepEqual(this.onAddTopicAsCard.firstCall.args[0], {
        topicId: 202,
        title: "Payload integration notes",
      });
      assert.dom(MODAL).doesNotExist("the modal closes behind it");
    });

    test("the add button waits for a held topic", async function (assert) {
      assert.dom(ADD).isDisabled("nothing is held yet");

      const select = dSelect(SELECT);
      await select.search("rocket");
      await select.selectByIndex(0);
      assert.dom(ADD).isEnabled("a topic is held");

      await select.clear();
      assert.dom(ADD).isDisabled("the topic was cleared");
    });

    test("labels the field, without marking it optional", async function (assert) {
      const combobox = dSelect(SELECT).combobox();
      assert
        .dom(`${MODAL} label[for='${combobox.id}']`)
        .hasText(i18n("boards.board.topic_search_placeholder"));
      assert.dom(`${MODAL} .form-kit__container-optional`).doesNotExist();
    });

    test("Escape closes the results before it closes the modal", async function (assert) {
      const select = dSelect(SELECT);
      await select.search("rocket");
      await select.press("Escape");

      assert.dSelect(select).isClosed("the results close");
      assert.dom(MODAL).exists("the modal stays open");

      await select.press("Escape");
      assert
        .dom(MODAL)
        .doesNotExist("closed results leave Escape to the modal");
    });

    test("searches from a field, not a list that resizes the modal", async function (assert) {
      assert.dom(`${MODAL} .d-select.--list`).doesNotExist();
      assert.dom(SEARCH).exists();
    });
  }
);
