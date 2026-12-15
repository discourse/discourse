import { tracked } from "@glimmer/tracking";
import { click, find, findAll, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import ChooseMessage from "discourse/components/choose-message";
import ChooseTopic from "discourse/components/choose-topic";
import CreateInvite from "discourse/components/modal/create-invite";
import CreateInviteWithRoles from "discourse/components/modal/create-invite-with-roles";
import SettingDefinitionField from "discourse/components/setting-definition-field";
import Form from "discourse/form-kit/components/fk/form";
import loadAccessibleName from "discourse/lib/load-accessible-name";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, {
  parsePostData,
  response,
} from "discourse/tests/helpers/create-pretender";
import { DSelect } from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import { i18n } from "discourse-i18n";

const TOPICS = [
  { id: 3, title: "Dogs are great", fancy_title: "Dogs are great" },
  { id: 5, title: "Cats are fine", fancy_title: "Cats are fine" },
  { id: 8, title: "Birds are loud", fancy_title: "Birds are loud" },
];

/**
 * Answers topic search like the server: topics whose title has every word of the term, filters
 * such as `status:public` aside. Records every request's params.
 */
function stubTopicSearch() {
  const requests = [];
  pretender.get("/search/query", (request) => {
    requests.push(request.queryParams);
    const words = request.queryParams.term
      .toLowerCase()
      .split(/\s+/)
      .filter((word) => word && !word.includes(":") && !word.startsWith("@"));
    const found = TOPICS.filter((topic) =>
      words.every((word) => topic.title.toLowerCase().includes(word))
    );
    return response({
      topics: found,
      posts: found.map((topic) => ({ id: topic.id * 10, topic_id: topic.id })),
    });
  });
  return requests;
}

/** Answers the held-topic lookup by the ids it is sent. */
function stubTopicLookup() {
  const requests = [];
  pretender.get("/topics/lookup.json", (request) => {
    const ids = []
      .concat(request.queryParams.topic_ids ?? [])
      .map((id) => parseInt(id, 10));
    requests.push(ids);
    return response({ topics: TOPICS.filter((t) => ids.includes(t.id)) });
  });
  return requests;
}

/** The option whose text includes `text`. */
function optionNamed(text) {
  return findAll("[role='option']").find((row) =>
    row.textContent.includes(text)
  );
}

/** The titles of the listed options, in order. */
function optionTitles() {
  return findAll("[role='option'] .d-topic-option__title").map((title) =>
    title.textContent.trim()
  );
}

module(
  "Integration | ui-kit | select | recipes | topic call sites",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      this.siteSettings.enable_new_select_controls = true;
    });

    module("site setting", function () {
      test("names the held topic through one lookup and writes the picked id", async function (assert) {
        stubTopicSearch();
        const lookups = stubTopicLookup();
        const definition = {
          key: "welcome_topic",
          label: "Welcome topic",
          type: "topic",
        };
        const data = { welcome_topic: "3" };
        const accessibleName = await loadAccessibleName();

        await render(
          <template>
            <Form @data={{data}} as |form formData|>
              <SettingDefinitionField
                @definition={{definition}}
                @form={{form}}
              />
              <span
                class="value-probe"
                data-value={{formData.welcome_topic}}
              ></span>
            </Form>
          </template>
        );

        assert.deepEqual(lookups, [[3]], "the held topic is looked up");
        assert.dom(".d-select").hasAttribute("data-name", "Dogs are great");
        assert.strictEqual(
          accessibleName(find("[role='combobox']")),
          "Welcome topic"
        );

        const select = new DSelect();
        await select.open();
        await select.search("cats");
        await click(optionNamed("Cats"));
        assert.dom(".value-probe").hasAttribute("data-value", "5");

        await select.clear();
        assert.dom(".value-probe").hasAttribute("data-value", "");
      });

      test("an unset setting holds no topic", async function (assert) {
        const lookups = stubTopicLookup();
        const definition = {
          key: "welcome_topic",
          label: "Welcome topic",
          type: "topic",
        };
        const data = { welcome_topic: "" };

        await render(
          <template>
            <Form @data={{data}} as |form|>
              <SettingDefinitionField
                @definition={{definition}}
                @form={{form}}
              />
            </Form>
          </template>
        );

        assert.deepEqual(lookups, [], "nothing is looked up");
        assert
          .dom("[role='combobox']")
          .hasAttribute(
            "placeholder",
            "Type a topic title, URL or ID",
            "the field is empty"
          );
      });
    });

    module("create invite", function () {
      test("offers public topics before a search and sends the picked topic", async function (assert) {
        this.currentUser.set("admin", true);
        this.siteSettings.must_approve_users = false;
        const searches = stubTopicSearch();
        let data;
        pretender.post("/invites", (request) => {
          data = parsePostData(request.requestBody);
          return response({ id: 5, link: "http://example.com/invites/x" });
        });
        const model = {};
        const accessibleName = await loadAccessibleName();

        await render(
          <template>
            <CreateInvite @inline={{true}} @model={{model}} />
          </template>
        );
        await click(".edit-link-options");

        const field = ".form-kit__field[data-name='inviteToTopic']";
        assert.strictEqual(
          accessibleName(find(`${field} [role='combobox']`)),
          i18n("user.invited.invite.invite_to_topic")
        );

        const select = new DSelect(`${field} .d-select`);
        await select.open();
        assert.deepEqual(searches, [{ term: " status:public" }]);

        await click(optionNamed("Birds"));
        await click(".save-invite");

        assert.strictEqual(data.topic_id, "8");
      });
    });

    module("create invite with roles", function () {
      test("the arrival topic field uses the topic picker, named after its title", async function (assert) {
        this.currentUser.set("admin", true);
        this.siteSettings.must_approve_users = false;
        const searches = stubTopicSearch();
        const model = {};
        const accessibleName = await loadAccessibleName();

        await render(
          <template>
            <CreateInviteWithRoles @inline={{true}} @model={{model}} />
          </template>
        );
        await click(".advanced-mode-btn");

        const field = ".form-kit__field[data-name='inviteToTopic']";
        assert.strictEqual(
          accessibleName(find(`${field} [role='combobox']`)),
          i18n("user.invited.invite.invite_to_topic")
        );
        await new DSelect(`${field} .d-select`).open();
        assert.deepEqual(searches, [{ term: " status:public" }]);
      });
    });

    module("choose topic", function () {
      test("offers matches other than the current topic in a field and hands the pick on", async function (assert) {
        stubTopicSearch();
        const selected = tracked(null);
        const picks = [];
        const choose = (topic) => {
          picks.push(topic);
          selected.value = topic?.id;
        };
        const accessibleName = await loadAccessibleName();

        await render(
          <template>
            <ChooseTopic
              @currentTopicId={{3}}
              @selectedTopicId={{selected.value}}
              @topicChangedCallback={{choose}}
            />
          </template>
        );
        assert
          .dom(".choose-topic .d-select.--list")
          .doesNotExist("a field, not a list that resizes the modal");
        assert.strictEqual(
          accessibleName(find(".choose-topic [role='combobox']")),
          i18n("choose_topic.title.search")
        );

        const select = new DSelect(".choose-topic .d-select");
        await select.open();
        await select.search("are");
        assert.deepEqual(optionTitles(), ["Cats are fine", "Birds are loud"]);

        await click(optionNamed("Cats"));

        assert.deepEqual(
          picks.map((topic) => [topic.id, topic.title]),
          [[5, "Cats are fine"]]
        );
        assert.dom(".choose-topic .d-select").hasAttribute("data-value", "5");
      });

      test("lists filtered topics as it opens", async function (assert) {
        const searches = stubTopicSearch();
        const choose = () => {};

        await render(
          <template>
            <ChooseTopic
              @additionalFilters="status:public"
              @label="user.feature_topic_on_profile.search_label"
              @loadOnInit={{true}}
              @topicChangedCallback={{choose}}
            />
          </template>
        );
        await new DSelect(".choose-topic .d-select").open();

        assert.deepEqual(searches, [{ term: " status:public" }]);
        assert.strictEqual(optionTitles().length, 3);
        assert
          .dom(".choose-topic label")
          .hasText(i18n("user.feature_topic_on_profile.search_label"));
      });

      test("keeps the legacy search with the new controls off", async function (assert) {
        this.siteSettings.enable_new_select_controls = false;
        const choose = () => {};

        await render(
          <template><ChooseTopic @topicChangedCallback={{choose}} /></template>
        );

        assert.dom("#choose-topic-title").exists();
        assert.dom(".d-select").doesNotExist();
      });
    });

    module("choose message", function () {
      test("searches messages and hands the pick on", async function (assert) {
        const searches = stubTopicSearch();
        const selected = tracked(null);
        const picks = [];
        const choose = (message) => {
          picks.push(message?.id);
          selected.value = message?.id;
        };

        await render(
          <template>
            <ChooseMessage
              @currentTopicId={{3}}
              @selectedTopicId={{selected.value}}
              @setSelectedTopicId={{choose}}
            />
          </template>
        );
        assert
          .dom(".choose-message .d-select.--list")
          .doesNotExist("a field, not a list that resizes the modal");
        const select = new DSelect(".choose-message .d-select");
        await select.open();
        await select.search("birds");
        await click(optionNamed("Birds"));

        assert.strictEqual(searches[0].type_filter, "private_messages");
        assert.strictEqual(
          searches[0].restrict_to_archetype,
          "private_message"
        );
        assert.deepEqual(picks, [8]);
      });
    });
  }
);
