import { click, fillIn, render, waitUntil } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import ModalContainer from "discourse/components/modal-container";
import DialogHolder from "discourse/dialog-holder/components/dialog-holder";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import {
  disableVirtualization,
  enableVirtualization,
} from "discourse/ui-kit/-internals/windowing/virtualizer";
import { i18n } from "discourse-i18n";
import AiConceptEditor from "discourse/plugins/discourse-ai/discourse/components/ai-concept-editor";

module("Integration | Component | AiConceptEditor", function (hooks) {
  setupRenderingTest(hooks);

  hooks.afterEach(disableVirtualization);

  hooks.beforeEach(function () {
    this.router = this.owner.lookup("service:router");
    sinon.stub(this.router, "transitionTo");
  });

  test("creates a new concept and parses comma-separated aliases", async function (assert) {
    let submittedPayload = null;
    pretender.post(
      "/admin/plugins/discourse-ai/ai-concepts.json",
      (request) => {
        submittedPayload = JSON.parse(request.requestBody);
        return response(201, {
          ai_concept: {
            id: 42,
            name: "Observability",
            description: "Metrics and traces",
            aliases: ["o11y", "telemetry"],
            status: "active",
            parent_id: null,
            parent_name: null,
          },
        });
      }
    );

    const model = {
      isNew: true,
      concept: {
        name: "",
        description: "",
        aliases: [],
        status: "active",
        parent_id: null,
        parent_name: null,
      },
      topics: [],
      children: [],
    };

    await render(<template><AiConceptEditor @model={{model}} /></template>);

    await fillIn('input[name="name"]', "Observability");
    await fillIn('textarea[name="description"]', "Metrics and traces");
    await fillIn('input[name="aliases"]', "o11y, telemetry, ");
    await click(".ai-concept-editor__form button[type='submit']");

    assert.deepEqual(
      submittedPayload.ai_concept.aliases,
      ["o11y", "telemetry"],
      "parses comma-separated aliases into a trimmed array"
    );
    assert.strictEqual(
      submittedPayload.ai_concept.name,
      "Observability",
      "sends the trimmed concept name"
    );
    assert.true(
      this.router.transitionTo.calledWithExactly(
        "adminPlugins.show.discourse-ai-concepts.index"
      ),
      "navigates back to the index after creation"
    );
  });

  test("renders child concepts, parent chooser label, and tagged topics when editing", async function (assert) {
    const model = {
      isNew: false,
      concept: {
        id: 2,
        name: "Kubernetes",
        slug: "kubernetes",
        description: "Container orchestration",
        aliases: ["k8s"],
        status: "active",
        parent_id: 1,
        parent_name: "Infrastructure",
      },
      children: [{ id: 3, name: "Helm", status: "candidate" }],
      topicsTotal: 42,
      neighborConcepts: [
        { id: 4, name: "Docker", status: "active", similarity: 0.874 },
      ],
      coOccurringConcepts: [
        { id: 3, name: "Helm", status: "candidate", shared_topics_count: 4 },
      ],
      topics: [
        {
          id: 99,
          title: "Deploying Discourse on Kubernetes",
          url: "/t/deploying-discourse-on-kubernetes/99",
          primary: true,
          relevance: 0.9685,
          concepts: [
            { id: 2, name: "Kubernetes", status: "active", primary: true },
            { id: 3, name: "Helm", status: "candidate", primary: false },
          ],
        },
      ],
    };

    await render(<template><AiConceptEditor @model={{model}} /></template>);

    assert.strictEqual(
      selectKit(".ai-concept-editor__parent-chooser").header().name(),
      "Infrastructure",
      "displays the current parent name without preloading all concepts"
    );
    assert
      .dom(".ai-concept-editor__child-item")
      .includesText("Helm", "displays sub-concepts linked to this concept");
    assert
      .dom(".ai-concept-editor__neighbors-card")
      .includesText("Docker", "displays closest neighbor concepts");
    assert
      .dom(".ai-concept-editor__neighbors-card")
      .includesText("87%", "formats similarity percentage");
    assert
      .dom(".ai-concept-editor__co-occurring-card")
      .includesText("Helm", "displays co-occurring concepts");
    assert
      .dom(".ai-concept-editor__co-occurring-card")
      .includesText("4 topics", "displays shared topic counts");
    assert
      .dom(".ai-concept-editor__topics-card .admin-config-area-card__title")
      .includesText("42", "displays total tagged topic count in section title");
    assert
      .dom(
        ".ai-concept-editor__topics-card .admin-config-area-card__description"
      )
      .includesText(
        "1",
        "displays top-N summary when total exceeds displayed topics"
      );
    assert
      .dom(".ai-concept-editor__topics-table")
      .includesText(
        "Deploying Discourse on Kubernetes",
        "displays tagged public topics"
      );
    assert
      .dom(".ai-concept-editor__topics-table")
      .includesText("97%", "formats topic relevance as an integer percentage");
    assert
      .dom(".ai-concept-editor__topic-concepts .ai-concept-pill.--current")
      .includesText("Kubernetes", "highlights current concept pill");
    assert
      .dom(".ai-concept-editor__topic-concepts a.ai-concept-pill")
      .includesText("Helm", "renders linked pills for other concepts on topic");
    assert
      .dom(".ai-concept-editor__merge-btn")
      .exists("renders the merge action button for non-retired concepts");
    assert
      .dom(".ai-concept-editor__filter-link")
      .hasAttribute(
        "href",
        "/filter?q=concept%3Akubernetes",
        "links tagged topics card to /filter for the concept"
      );
  });

  test("renders view in filter link only for non-retired concepts with topics and quotes names without slugs", async function (assert) {
    const retiredModel = {
      isNew: false,
      concept: {
        id: 2,
        name: "Legacy VM",
        slug: "legacy-vm",
        status: "retired",
      },
      children: [],
      topics: [],
      topicsTotal: 3,
      neighborConcepts: [],
      coOccurringConcepts: [],
    };

    await render(
      <template><AiConceptEditor @model={{retiredModel}} /></template>
    );
    assert
      .dom(".ai-concept-editor__filter-link")
      .doesNotExist("hides filter link for retired concepts");

    const unsluggedModel = {
      isNew: false,
      concept: {
        id: 3,
        name: "WebRTC rooms",
        slug: "",
        status: "active",
      },
      children: [],
      topics: [],
      topicsTotal: 5,
      neighborConcepts: [],
      coOccurringConcepts: [],
    };

    await render(
      <template><AiConceptEditor @model={{unsluggedModel}} /></template>
    );
    assert
      .dom(".ai-concept-editor__filter-link")
      .hasAttribute(
        "href",
        "/filter?q=concept%3A%22WebRTC%20rooms%22",
        "falls back to quoted concept name when slug is blank"
      );
  });

  test("renders empty states for neighbor and co-occurring concept cards", async function (assert) {
    const model = {
      isNew: false,
      concept: {
        id: 2,
        name: "Kubernetes",
        description: "",
        aliases: [],
        status: "active",
        parent_id: null,
        parent_name: null,
      },
      children: [],
      topics: [],
      topicsTotal: 0,
      neighborConcepts: [],
      coOccurringConcepts: [],
    };

    await render(<template><AiConceptEditor @model={{model}} /></template>);

    assert
      .dom(
        ".ai-concept-editor__neighbors-card .ai-concept-editor__empty-related"
      )
      .exists("renders empty state when no neighbor concepts are available");
    assert
      .dom(
        ".ai-concept-editor__co-occurring-card .ai-concept-editor__empty-related"
      )
      .exists("renders empty state when no co-occurring concepts exist");
    assert
      .dom(".ai-concept-editor__filter-link")
      .doesNotExist("hides filter link when no topics are tagged");
  });

  test("picks the parent with the new select controls", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    const queries = [];
    const saved = [];
    pretender.get("/admin/plugins/discourse-ai/ai-concepts.json", (request) => {
      queries.push(request.queryParams);
      const first = request.queryParams.page === "1";
      return response({
        ai_concepts: first
          ? [
              { id: 1, name: "Infrastructure" },
              { id: 2, name: "Kubernetes" },
            ]
          : [{ id: 300, name: "Zebra" }],
        meta: { has_more: first },
      });
    });
    pretender.put("/admin/plugins/discourse-ai/ai-concepts/2.json", (req) => {
      const { parent_id } = JSON.parse(req.requestBody).ai_concept;
      saved.push(parent_id);
      return response({
        ai_concept: {
          id: 2,
          name: "Kubernetes",
          parent_id,
          parent_name: parent_id && "Zebra",
        },
      });
    });
    const model = {
      isNew: false,
      concept: {
        id: 2,
        name: "Kubernetes",
        aliases: [],
        status: "active",
        parent_id: 80,
        parent_name: "Orchestration",
      },
      children: [],
      topics: [],
    };
    const parent = ".form-kit__field[data-name='parent_id'] .d-select";

    await render(<template><AiConceptEditor @model={{model}} /></template>);

    assert.dSelect(parent).hasLabel("Orchestration");
    assert.strictEqual(queries.length, 0, "the held parent needs no request");

    enableVirtualization();
    await dSelect(parent).search("e");
    await waitUntil(() => dSelect(parent).option(300));

    assert.dSelect(parent).hasNoOption(2);
    assert.deepEqual(
      queries
        .filter(({ filter }) => filter === "e")
        .map(({ filter, order, page, status }) => [
          filter,
          order,
          page,
          status,
        ]),
      [
        ["e", "name", "1", "non_retired"],
        ["e", "name", "2", "non_retired"],
      ],
      "asks for the next page of the same search"
    );

    await dSelect(parent).select(300);
    await click(".ai-concept-editor__form button[type='submit']");

    assert.strictEqual(saved.at(-1), 300);

    await dSelect(parent).clear();
    await click(".ai-concept-editor__form button[type='submit']");

    assert.strictEqual(saved.at(-1), null);
  });

  test("searches and selects a parent concept from the server", async function (assert) {
    const queries = [];
    let savedPayload = null;

    pretender.get("/admin/plugins/discourse-ai/ai-concepts.json", (request) => {
      queries.push(request.queryParams);

      if (request.queryParams.filter === "Zebra") {
        return response(200, {
          ai_concepts: [
            { id: 2, name: "Kubernetes", status: "active" },
            { id: 300, name: "Zebra", status: "active" },
          ],
          meta: { has_more: false },
        });
      }

      return response(200, {
        ai_concepts: [{ id: 1, name: "Infrastructure", status: "active" }],
        meta: { has_more: true },
      });
    });

    pretender.put("/admin/plugins/discourse-ai/ai-concepts/2.json", (req) => {
      savedPayload = JSON.parse(req.requestBody);
      return response(200, {
        ai_concept: {
          id: 2,
          name: "Kubernetes",
          description: "Container orchestration",
          aliases: ["k8s"],
          status: "active",
          parent_id: 300,
          parent_name: "Zebra",
        },
      });
    });

    const model = {
      isNew: false,
      concept: {
        id: 2,
        name: "Kubernetes",
        slug: "kubernetes",
        description: "Container orchestration",
        aliases: ["k8s"],
        status: "active",
        parent_id: null,
        parent_name: null,
      },
      children: [],
      topics: [],
    };

    await render(<template><AiConceptEditor @model={{model}} /></template>);

    const chooser = selectKit(".ai-concept-editor__parent-chooser");
    await chooser.expand();
    await chooser.fillInFilter("Zebra");

    assert.false(
      chooser.rowByValue(2).exists(),
      "excludes the edited concept itself from parent options"
    );

    await chooser.selectRowByValue(300);

    assert.strictEqual(
      chooser.header().name(),
      "Zebra",
      "displays the selected parent concept returned from server search"
    );

    await click(".ai-concept-editor__form button[type='submit']");

    const filterQuery = queries.find((q) => q.filter === "Zebra");
    assert.strictEqual(
      filterQuery.status,
      "non_retired",
      "queries non-retired concepts when searching for parent candidates"
    );
    assert.strictEqual(
      filterQuery.order,
      "name",
      "orders parent search results by name"
    );
    assert.strictEqual(
      savedPayload.ai_concept.parent_id,
      300,
      "saves the searched parent_id"
    );
  });

  test("promotes a concept to a tag via modal with auto-filled fields and affected count", async function (assert) {
    this.siteSettings.tagging_enabled = true;
    this.siteSettings.max_tag_length = 20;
    this.siteSettings.force_lowercase_tags = true;

    let submittedPayload = null;
    pretender.post(
      "/admin/plugins/discourse-ai/ai-concepts/7/promote-to-tag.json",
      (request) => {
        submittedPayload = JSON.parse(request.requestBody);
        return response(201, {
          tag: {
            id: 11,
            name: submittedPayload.tag_name,
            slug: submittedPayload.tag_name,
            description: submittedPayload.tag_description,
            url: `/tag/${submittedPayload.tag_name}/11`,
          },
          eligible_topics_count: 14,
        });
      }
    );

    const model = {
      isNew: false,
      concept: {
        id: 7,
        name: "Service Mesh!",
        slug: "service-mesh",
        description: "East-west traffic and mTLS",
        aliases: [],
        status: "active",
        parent_id: null,
        parent_name: null,
      },
      children: [],
      topics: [],
      topicsTotal: 14,
      neighborConcepts: [],
      coOccurringConcepts: [],
    };

    await render(
      <template>
        <AiConceptEditor @model={{model}} />
        <ModalContainer />
      </template>
    );

    assert
      .dom(".ai-concept-editor__promote-tag-btn")
      .exists("shows promote to tag button when tagging is enabled");

    await click(".ai-concept-editor__promote-tag-btn");

    assert
      .dom(".ai-concept-promote-tag-modal")
      .exists("opens the promote to tag modal");
    assert
      .dom(".ai-concept-promote-tag-modal__summary")
      .includesText("up to 14 topics", "shows the number of topics affected");
    assert
      .dom('.ai-concept-promote-tag-modal input[name="tag_name"]')
      .hasValue("service-mesh", "auto-fills a normalized tag name");
    assert
      .dom('.ai-concept-promote-tag-modal textarea[name="tag_description"]')
      .hasValue(
        "East-west traffic and mTLS",
        "auto-fills the concept description"
      );

    await fillIn(
      '.ai-concept-promote-tag-modal input[name="tag_name"]',
      "mesh-ops"
    );
    await fillIn(
      '.ai-concept-promote-tag-modal textarea[name="tag_description"]',
      "Service mesh operations"
    );
    await click(".ai-concept-promote-tag-modal__submit");

    assert.deepEqual(
      submittedPayload,
      {
        tag_name: "mesh-ops",
        tag_description: "Service mesh operations",
      },
      "submits the tag name and description"
    );
    assert
      .dom(".ai-concept-promote-tag-modal")
      .doesNotExist("closes the modal after promoting");
  });

  test("hides promote to tag button when tagging is disabled or concept is retired", async function (assert) {
    const activeModel = {
      isNew: false,
      concept: {
        id: 7,
        name: "Service Mesh",
        status: "active",
      },
      children: [],
      topics: [],
      topicsTotal: 2,
      neighborConcepts: [],
      coOccurringConcepts: [],
    };

    this.siteSettings.tagging_enabled = false;
    await render(
      <template><AiConceptEditor @model={{activeModel}} /></template>
    );
    assert
      .dom(".ai-concept-editor__promote-tag-btn")
      .doesNotExist("hides button when tagging is disabled");

    this.siteSettings.tagging_enabled = true;
    const retiredModel = {
      ...activeModel,
      concept: {
        id: 8,
        name: "Legacy VM",
        status: "retired",
      },
    };
    await render(
      <template><AiConceptEditor @model={{retiredModel}} /></template>
    );
    assert
      .dom(".ai-concept-editor__promote-tag-btn")
      .doesNotExist("hides button when concept is retired");
  });

  test("shows the concept's lineage and moves it up the hierarchy", async function (assert) {
    const payloads = [];
    const ancestors = [
      { id: 10, name: "Platform", status: "active" },
      { id: 20, name: "Deployment", status: "active" },
      { id: 30, name: "Containers", status: "active" },
      { id: 40, name: "Reverse proxy", status: "active" },
    ];
    const concept = {
      id: 50,
      name: "NGINX",
      slug: "nginx",
      description: "Reverse proxy",
      aliases: [],
      status: "active",
      parent_id: 40,
      parent_name: "Reverse proxy",
    };

    pretender.put("/admin/plugins/discourse-ai/ai-concepts/50.json", (req) => {
      const parentId = JSON.parse(req.requestBody).ai_concept.parent_id;
      payloads.push(parentId);
      return response(200, {
        ai_concept: { ...concept, parent_id: parentId },
        ancestors: parentId ? ancestors.slice(0, 3) : [],
      });
    });

    const model = {
      isNew: false,
      concept,
      ancestors,
      maxDepth: 3,
      children: [],
      topics: [],
      neighborConcepts: [],
      coOccurringConcepts: [],
    };

    await render(<template><AiConceptEditor @model={{model}} /></template>);

    assert
      .dom(".ai-concept-editor__hierarchy-card .ai-concepts-lineage__ancestor")
      .exists({ count: 4 }, "links every ancestor");
    assert
      .dom(".ai-concept-editor__hierarchy-card .ai-concepts-level")
      .hasText("Level 5", "shows the concept's level");
    assert
      .dom(".ai-concept-editor__depth-notice")
      .exists("warns that the concept is nested too deep");

    await click(".ai-concept-editor__move-up-btn");

    assert.deepEqual(payloads, [30], "reparents under the grandparent");
    assert
      .dom(".ai-concept-editor__hierarchy-card .ai-concepts-lineage__ancestor")
      .exists({ count: 3 }, "updates the lineage from the response");
    assert
      .dom(".ai-concept-editor__depth-notice")
      .doesNotExist("drops the warning once the concept is shallow enough");

    await click(".ai-concept-editor__detach-btn");

    assert.deepEqual(payloads, [30, null], "detaches to the top level");
    assert
      .dom(".ai-concept-editor__hierarchy-card")
      .doesNotExist("hides the card for a top-level concept");
  });

  module("deleting", function (deleteHooks) {
    const CONCEPT_URL = "/admin/plugins/discourse-ai/ai-concepts/1.json";
    const DELETE_BUTTON = ".ai-concept-editor__delete-btn";

    deleteHooks.beforeEach(async function () {
      const model = {
        concept: { id: 1, name: "Kubernetes", aliases: [], status: "active" },
        topics: [],
        children: [],
      };
      await render(
        <template>
          <DialogHolder /><AiConceptEditor @model={{model}} />
        </template>
      );
    });

    // parity: plugin-ai.concepts.edit.delete
    test("deletes the concept once confirmed", async function (assert) {
      pretender.delete(CONCEPT_URL, () => {
        assert.step("deleted");
        return response({});
      });

      await click(DELETE_BUTTON);
      assert
        .dom(".dialog-body")
        .hasText(
          i18n("discourse_ai.concepts.confirm_delete", { name: "Kubernetes" })
        );
      assert.verifySteps([], "waits for the answer");

      await click(".dialog-footer .btn-danger");
      assert.verifySteps(["deleted"]);
      assert.true(
        this.router.transitionTo.calledOnceWith(
          "adminPlugins.show.discourse-ai-concepts.index"
        )
      );
    });

    // parity: plugin-ai.concepts.edit.delete-refused
    test("shows why the concept wasn't deleted", async function (assert) {
      pretender.delete(CONCEPT_URL, () =>
        response(422, { errors: ["Still in use"] })
      );

      await click(DELETE_BUTTON);
      await click(".dialog-footer .btn-danger");

      assert.dom(".dialog-body").includesText("Still in use");
      assert.true(this.router.transitionTo.notCalled, "stays on the page");
    });
  });
});
