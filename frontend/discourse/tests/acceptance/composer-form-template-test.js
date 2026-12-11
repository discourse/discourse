import {
  click,
  currentURL,
  fillIn,
  find,
  settled,
  triggerEvent,
  visit,
} from "@ember/test-helpers";
import { test } from "qunit";
import sinon from "sinon";
import { cloneJSON } from "discourse/lib/object";
import FormTemplate from "discourse/models/form-template";
import TopicFixtures from "discourse/tests/fixtures/topic";
import pretender, {
  parsePostData,
  response,
} from "discourse/tests/helpers/create-pretender";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import { i18n } from "discourse-i18n";

const FORM_TEMPLATES = [
  {
    id: 1,
    name: "Testing",
    template: `
      - type: input
        id: full-name
        attributes:
          label: "Full name"
          description: "What is your full name?"
      - type: textarea
        id: description
        attributes:
          label: "Description"
      - type: input
        id: disabled-input
        attributes:
          label: "Disabled input"
          disabled: true
    `,
  },
  {
    id: 2,
    name: "Another Test",
    template: `
      - type: input
        id: activity-date
        attributes:
          label: "Activity Date"
          placeholder: "Please select activity date"
        validations:
          required: true
          type: date
    `,
  },
  {
    id: 3,
    name: "Required Composer Only",
    template: `
      - type: composer
        id: md-description
        attributes:
          label: "Description"
        validations:
          required: true
    `,
  },
  {
    id: 4,
    name: "Required Composer With Other Field",
    template: `
      - type: input
        id: other-field
        attributes:
          label: "Other field"
      - type: composer
        id: md-description
        attributes:
          label: "Description"
        validations:
          required: true
    `,
  },
];

acceptance("Composer Form Template", function (needs) {
  needs.user({
    id: 5,
    username: "kris",
    whisperer: true,
  });
  needs.settings({
    enable_form_templates: true,
    show_preview_for_form_templates: true,
    general_category_id: 1,
    default_composer_category: 1,
  });
  needs.site({
    can_tag_topics: true,
    categories: [
      {
        id: 1,
        name: "General",
        slug: "general",
        permission: 1,
        topic_template: null,
        form_template_ids: [1, 2, 3, 4],
      },
      {
        id: 2,
        name: "test too",
        slug: "test-too",
        permission: 1,
        topic_template: "",
      },
      {
        id: 3,
        name: "Other form category",
        slug: "other-form-category",
        permission: 1,
        form_template_ids: [2],
      },
      {
        id: 4,
        name: "Shared form category",
        slug: "shared-form-category",
        permission: 1,
        form_template_ids: [2, 1],
      },
      {
        id: 5,
        name: "One shared form",
        slug: "one-shared-form",
        permission: 1,
        form_template_ids: [1],
      },
    ],
  });
  needs.pretender((server, helper) => {
    server.put("/u/kris.json", () => helper.response({ user: {} }));
    server.post("/form-templates/render.json", (request) => {
      const data = parsePostData(request.requestBody);
      const { answers } = JSON.parse(data.form_template_data);
      const labels = {
        "full-name": "Full name",
        description: "Description",
        "activity-date": "Activity Date",
        "md-description": "Description",
        "other-field": "Other field",
      };
      const raw = Object.entries(answers)
        .map(([id, value]) => (value ? `### ${labels[id]}\n${value}` : ""))
        .join("\n\n");
      return helper.response({ raw });
    });

    server.get("/form-templates.json", () => {
      return helper.response({
        form_templates: FORM_TEMPLATES,
      });
    });

    [1, 2, 3, 4].forEach((id) => {
      server.get(`/form-templates/${id}.json`, () => {
        const index = id - 1;

        return helper.response({
          form_template: FORM_TEMPLATES[index],
        });
      });
    });

    server.get("/posts/419", () => {
      return helper.response({ id: 419 });
    });

    server.get("/composer/mentions", () => {
      return helper.response({
        users: [],
        user_reasons: {},
        groups: { staff: { user_count: 30 } },
        group_reasons: {},
        max_users_notified_per_group_mention: 100,
      });
    });

    server.get("/t/960.json", () => {
      const topicList = cloneJSON(TopicFixtures["/t/9/1.json"]);
      topicList.post_stream.posts[2].post_type = 4;
      return helper.response(topicList);
    });
  });

  test("Composer Form Template is shrank and reopened", async function (assert) {
    await visit("/");
    await click("#create-topic");

    assert.strictEqual(
      selectKit(".form-template-chooser").header().value(),
      "1"
    );
    assert.strictEqual(selectKit(".category-chooser").header().value(), "1");

    assert.dom("#reply-control").hasClass("open", "reply control is open");

    assert
      .dom(".form-template-field__input[name='disabled-input']")
      .isDisabled();

    await fillIn(".form-template-field__input[name='full-name']", "John Smith");

    await fillIn(
      ".form-template-field__textarea[name='description']",
      "Community manager"
    );

    await click(".toggle-minimize");

    assert
      .dom("#reply-control")
      .hasClass("draft", "reply control is minimized into draft mode");

    await click("#reply-control");

    assert
      .dom("#reply-control")
      .hasClass("open", "reply control is opened from draft mode");

    assert
      .dom(".form-template-field__input[name='full-name']")
      .hasValue(
        "John Smith",
        "keeps the value of the input field when composer is re-opened from draft mode"
      );

    assert
      .dom(".form-template-field__textarea[name='description']")
      .hasValue(
        "Community manager",
        "keeps the value of the textarea field when composer is re-opened from draft mode"
      );
  });

  test("Restores form answers from a saved draft independently of the post output", async function (assert) {
    let savedDraft;
    let draftKey;
    pretender.post("/form-templates/render.json", () =>
      response({ raw: "Generated output ".repeat(1000) })
    );
    pretender.post("/drafts.json", (request) => {
      const data = parsePostData(request.requestBody);
      draftKey = data.draft_key;
      savedDraft = JSON.parse(data.data);
      return response({ success: "OK", draft_sequence: 1 });
    });

    await visit("/");
    await click("#create-topic");
    await fillIn(".form-template-field__input[name='full-name']", "John Smith");
    await click(".toggle-minimize");

    assert.strictEqual(
      savedDraft?.formTemplateValues?.["full-name"],
      "John Smith"
    );
    assert.strictEqual(
      savedDraft.reply,
      undefined,
      "does not duplicate the generated post in the draft"
    );

    const composer = this.owner.lookup("service:composer");
    composer.close();
    await composer.open({ draft: savedDraft, draftKey, draftSequence: 1 });
    await settled();

    assert
      .dom(".form-template-field__input[name='full-name']")
      .hasValue("John Smith");

    await fillIn(".form-template-field__input[name='full-name']", "");
    await click(".toggle-minimize");

    assert.strictEqual(savedDraft.formTemplateValues["full-name"], "");
  });

  test("restores multi-select answers with translated choice labels", async function (assert) {
    let savedDraft;
    let draftKey;
    let translatedFields = [];
    pretender.get("/form-templates/1.json", () =>
      response({
        form_template: {
          ...FORM_TEMPLATES[0],
          template:
            FORM_TEMPLATES[0].template +
            `
      - type: multi-select
        id: impact
        attributes:
          label: Impact
        choices:
          - Audio
          - Video
          - Text
          `,
          translated_fields: translatedFields,
        },
      })
    );
    pretender.post("/drafts.json", (request) => {
      const data = parsePostData(request.requestBody);
      draftKey = data.draft_key;
      savedDraft = JSON.parse(data.data);
      return response({ success: "OK", draft_sequence: 1 });
    });

    await visit("/");
    await click("#create-topic");
    const selector = "select[name='impact']";
    for (const option of find(selector).options) {
      option.selected = ["Audio", "Video"].includes(option.value);
    }
    await triggerEvent(selector, "input");
    await click(".toggle-minimize");
    assert.deepEqual(savedDraft.formTemplateValues.impact, ["Audio", "Video"]);

    const composer = this.owner.lookup("service:composer");
    composer.close();
    translatedFields = [
      {
        kind: "choice",
        field_id: "impact",
        source: "Audio",
        translation: "Son",
      },
      {
        kind: "choice",
        field_id: "impact",
        source: "Video",
        translation: "Vidéo",
      },
    ];
    await composer.open({ draft: savedDraft, draftKey, draftSequence: 1 });
    await settled();

    assert.deepEqual(
      Array.from(find(selector).selectedOptions, (option) => [
        option.value,
        option.textContent.trim(),
      ]),
      [
        ["Audio", "Son"],
        ["Video", "Vidéo"],
      ]
    );
  });

  test("saves only the selected category's form answers in a draft", async function (assert) {
    let savedDraft;
    let draftKey;
    pretender.post("/drafts.json", (request) => {
      const data = parsePostData(request.requestBody);
      draftKey = data.draft_key;
      savedDraft = JSON.parse(data.data);
      return response({ success: "OK", draft_sequence: 1 });
    });

    await visit("/");
    await click("#create-topic");
    await fillIn("[name='full-name']", "John Smith");
    const chooser = selectKit(".category-chooser");
    await chooser.expand();
    await chooser.selectRowByValue(3);
    await click(".dialog-footer .btn-primary");
    await fillIn("[name='activity-date']", "2026-01-12");
    assert.dom(".d-editor-preview").includesText("2026-01-12");
    await click(".toggle-minimize");

    assert.strictEqual(savedDraft.formTemplateId, 2);
    assert.deepEqual(savedDraft.formTemplateValues, {
      "activity-date": "2026-01-12",
    });
    const composer = this.owner.lookup("service:composer");
    composer.close();
    await composer.open({ draft: savedDraft, draftKey, draftSequence: 1 });
    await settled();
    assert.dom("[name='activity-date']").hasValue("2026-01-12");
    assert.dom("[name='full-name']").doesNotExist();
  });

  test("clears form answers when switching to a category without a form", async function (assert) {
    await visit("/");
    await click("#create-topic");
    await fillIn("[name='full-name']", "John Smith");
    const composer = this.owner.lookup("service:composer");
    assert.true(composer.model.hasFormTemplateAnswers);
    assert.true(composer.model.reply.includes("John Smith"));
    assert.dom(".d-editor-preview").includesText("John Smith");
    const chooser = selectKit(".category-chooser");
    await chooser.expand();
    await chooser.selectRowByValue(2);
    await click(".dialog-footer .btn-default");
    assert.dom("[name='full-name']").hasValue("John Smith");
    await chooser.expand();
    await chooser.selectRowByValue(2);
    await click(".dialog-footer .btn-primary");
    assert.false(composer.model.hasFormTemplateAnswers);
    assert.strictEqual(composer.model.formTemplateId, undefined);
    assert.dom("[name='full-name']").doesNotExist();
    assert.dom(".d-editor-input").hasValue("");
  });

  test("restores the saved answers as text when the original form is no longer available", async function (assert) {
    let savedDraft;
    let draftKey;
    pretender.post("/drafts.json", (request) => {
      const data = parsePostData(request.requestBody);
      draftKey = data.draft_key;
      savedDraft = JSON.parse(data.data);
      return response({ success: "OK", draft_sequence: 1 });
    });
    await visit("/");
    const composer = this.owner.lookup("service:composer");
    await composer.open({
      draft: {
        action: "createTopic",
        categoryId: 3,
        formTemplateId: 1,
        formTemplateValues: {
          "full-name": "John Smith",
          description: "Community manager",
        },
        reply: "Excerpt only",
      },
      draftKey: "new_topic",
      draftSequence: 1,
    });
    await settled();
    assert
      .dom(".d-editor-input")
      .hasValue(
        "### full-name\n\nJohn Smith\n\n### description\n\nCommunity manager"
      );
    assert.false(composer.model.hasFormTemplateAnswers);
    await click(".toggle-minimize");
    assert.true(savedDraft.formTemplateUnavailable);
    await composer.open({ draft: savedDraft, draftKey, draftSequence: 1 });
    await settled();
    assert
      .dom(".d-editor-input")
      .hasValue(
        "### full-name\n\nJohn Smith\n\n### description\n\nCommunity manager"
      );
    assert.dom("[name='activity-date']").doesNotExist();
    composer.close();
    await composer.open({ draft: savedDraft, draftKey, draftSequence: 1 });
    await settled();
    assert
      .dom(".d-editor-input")
      .hasValue(
        "### full-name\n\nJohn Smith\n\n### description\n\nCommunity manager"
      );
    assert.dom("[name='activity-date']").doesNotExist();
  });

  test("does not submit while the form template has no fields to answer", async function (assert) {
    let posted = false;
    pretender.post("/form-templates/render.json", () =>
      response({ raw: "## A heading from the output template" })
    );
    pretender.post("/posts", () => {
      posted = true;
      return response(200, {
        success: true,
        action: "create_post",
        post: { id: 42, topic_id: 960, topic_slug: "x" },
      });
    });

    await visit("/");
    await click("#create-topic");
    await fillIn("#reply-title", "A title that is long enough to be valid");
    await fillIn(".form-template-field__input[name='full-name']", "John Smith");
    await click(".toggle-minimize");

    sinon.stub(FormTemplate, "findById").returns(new Promise(() => {}));
    await click("#reply-control");
    await click("#reply-control button.create");

    assert.dom(".form-template-field").doesNotExist("the form has no fields");
    assert.false(posted, "does not create a topic without the answers");
  });

  test("waits for the selected template before submitting its answers", async function (assert) {
    const submissions = [];
    pretender.post("/posts", (request) => {
      const data = parsePostData(request.requestBody);
      submissions.push(JSON.parse(data.form_template_data));
      return response({
        success: true,
        action: "create_post",
        post: { id: 42, topic_id: 960, topic_slug: "x" },
      });
    });

    await visit("/");
    await click("#create-topic");
    await fillIn("#reply-title", "A title that is long enough to be valid");
    await fillIn("[name='full-name']", "John Smith");

    const pending = Promise.withResolvers();
    sinon.stub(FormTemplate, "findById").returns(pending.promise);
    const chooser = selectKit(".form-template-chooser");
    await chooser.expand();
    await chooser.selectRowByValue(2);
    await click(".dialog-footer .btn-primary");
    await click("#reply-control button.create");
    assert.deepEqual(submissions, [], "the previous answers are not submitted");

    pending.resolve({ form_template: FORM_TEMPLATES[1] });
    await settled();
    await fillIn("[name='activity-date']", "2026-01-12");
    await click("#reply-control button.create");
    assert.deepEqual(
      submissions,
      [{ id: 2, answers: { "activity-date": "2026-01-12" } }],
      "only the selected template and its answers are submitted"
    );
  });

  test("prefills a form from a new-topic link", async function (assert) {
    await visit("/new-topic?full-name=John%20Smith");
    assert.dom("[name='full-name']").hasValue("John Smith");
    const chooser = selectKit(".category-chooser");
    await chooser.expand();
    await chooser.selectRowByValue(4);
    assert.dom(".dialog-footer").doesNotExist();
    assert.dom("[name='full-name']").hasValue("John Smith");
  });

  test("keeps the active form and its answers when returning to a category with multiple forms", async function (assert) {
    await visit("/");
    await click("#create-topic");
    const templateChooser = selectKit(".form-template-chooser");
    await templateChooser.expand();
    await templateChooser.selectRowByValue(2);
    const categoryChooser = selectKit(".category-chooser");
    await categoryChooser.expand();
    await categoryChooser.selectRowByValue(5);
    await fillIn("[name='full-name']", "John Smith");
    await categoryChooser.expand();
    await categoryChooser.selectRowByValue(1);
    assert.dom(".dialog-footer").doesNotExist();
    assert.dom("[name='full-name']").hasValue("John Smith");
    assert.strictEqual(templateChooser.header().value(), "1");
  });

  test("Composer opens with the specified form template selected", async function (assert) {
    await visit("/");

    const composer = this.owner.lookup("service:composer");
    const formTemplate = FORM_TEMPLATES[1];

    await composer.openNewTopic({ formTemplate });
    await settled();

    assert.strictEqual(
      selectKit(".form-template-chooser").header().value(),
      "2"
    );
    assert
      .dom(".form-template-field__input[name='activity-date']")
      .exists("it renders form template field");
  });

  test("blocks topic creation and shows a validation message when a required composer field is left empty", async function (assert) {
    pretender.post("/posts", () => {
      assert.true(
        false,
        "a topic should not be created while the required field is empty"
      );
      return response(200, { success: true });
    });

    await visit("/");

    const composer = this.owner.lookup("service:composer");
    const announce = sinon.spy(this.owner.lookup("service:a11y"), "announce");

    await composer.openNewTopic({ formTemplate: FORM_TEMPLATES[2] });
    await settled();

    await fillIn("#reply-title", "A title that is long enough to be valid");
    await click("#reply-control button.create");

    assert.strictEqual(currentURL(), "/", "the topic is not created");
    assert
      .dom(
        ".form-template-field > p.form-kit__errors.form-template-field__error"
      )
      .exists("a validation error message is shown");

    assert
      .dom(".d-editor-input")
      .hasAttribute("aria-invalid", "true", "the editor is marked invalid");

    const describedBy =
      find(".d-editor-input").getAttribute("aria-describedby");
    assert
      .dom(`#${describedBy}`)
      .hasText(
        i18n("form_templates.errors.value_missing.default"),
        "the editor is connected to the visible error"
      );

    assert.true(
      announce.calledWith(
        i18n("form_templates.errors.value_missing.default"),
        "assertive"
      ),
      "the error is announced to screen readers"
    );

    await fillIn(".d-editor-input", "some content");

    assert
      .dom(".d-editor-input")
      .doesNotHaveAttribute("aria-invalid", "the invalid state is cleared");
    assert
      .dom(".d-editor-input")
      .doesNotHaveAttribute(
        "aria-describedby",
        "the error reference is cleared"
      );
  });

  test("keeps the editor marked invalid after switching editor modes", async function (assert) {
    await visit("/");

    const composer = this.owner.lookup("service:composer");
    await composer.openNewTopic({ formTemplate: FORM_TEMPLATES[2] });
    await settled();

    await fillIn("#reply-title", "A title that is long enough to be valid");
    await click("#reply-control button.create");

    assert
      .dom(".d-editor-input")
      .hasAttribute("aria-invalid", "true", "the editor starts out invalid");

    assert
      .dom(".d-editor-input")
      .hasAttribute("aria-required", "true", "the editor starts out required");

    await click(".composer-toggle-switch");

    assert
      .dom(".d-editor-input")
      .hasAttribute(
        "aria-required",
        "true",
        "the replacement editor is still marked required"
      );

    assert
      .dom(".d-editor-input")
      .hasAttribute(
        "aria-invalid",
        "true",
        "the replacement editor is still marked invalid"
      );

    const describedBy =
      find(".d-editor-input").getAttribute("aria-describedby");
    assert
      .dom(`#${describedBy}`)
      .hasText(
        i18n("form_templates.errors.value_missing.default"),
        "the replacement editor is still connected to the visible error"
      );
  });

  test("preserves newlines from a composer field in the generated post body", async function (assert) {
    let capturedRaw;
    pretender.post("/posts", (request) => {
      const data = parsePostData(request.requestBody);
      capturedRaw = data.raw;
      const structured = JSON.parse(data.form_template_data);
      assert.strictEqual(structured.id, 3, "sends the selected template ID");
      assert.strictEqual(
        typeof structured.answers["md-description"],
        "string",
        "sends the answer independently of rendered raw"
      );
      return response(200, {
        success: true,
        action: "create_post",
        post: { id: 42, topic_id: 960, topic_slug: "x" },
      });
    });

    await visit("/");

    const composer = this.owner.lookup("service:composer");
    await composer.openNewTopic({ formTemplate: FORM_TEMPLATES[2] });
    await settled();

    const multiline = "## Heading\n\nParagraph one.\n\n- item a\n- item b";
    await fillIn("#reply-title", "A title that is long enough to be valid");
    await fillIn(".d-editor-input", multiline);
    await click("#reply-control button.create");

    // normalise CRLF (from FormData's textarea handling) to LF so the
    // assertions describe the shape, not the transport encoding
    const raw = capturedRaw.replace(/\r\n/g, "\n");

    assert.true(
      raw.includes("## Heading\n\nParagraph one."),
      "the multi-line composer field survives to the submitted post body"
    );
    assert.true(
      raw.includes("- item a\n- item b"),
      "list items from the composer field reach the post body on separate lines"
    );
  });

  test("blocks topic creation when a required composer field is empty even if other fields are filled", async function (assert) {
    pretender.post("/posts", () => {
      assert.true(
        false,
        "a topic should not be created while the required field is empty"
      );
      return response(200, { success: true });
    });

    await visit("/");

    const composer = this.owner.lookup("service:composer");
    await composer.openNewTopic({ formTemplate: FORM_TEMPLATES[3] });
    await settled();

    await fillIn("#reply-title", "A title that is long enough to be valid");
    await fillIn(
      ".form-template-field__input[name='other-field']",
      "some content"
    );
    await click("#reply-control button.create");

    assert.strictEqual(currentURL(), "/", "the topic is not created");
    assert
      .dom(
        ".form-template-field > p.form-kit__errors.form-template-field__error"
      )
      .exists("a validation error message is shown");
  });
});
