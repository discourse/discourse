import { tracked } from "@glimmer/tracking";
import {
  click,
  fillIn,
  find,
  findAll,
  render,
  select,
  settled,
  waitFor,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import Form from "discourse/components/form";
import emojisFixtures from "discourse/tests/fixtures/emojis-fixtures";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import emojiPicker from "discourse/tests/helpers/emoji-picker-helper";
import formKit from "discourse/tests/helpers/form-kit-helper";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import { NO_VALUE_OPTION } from "discourse/ui-kit/d-native-select";
import I18n, { i18n } from "discourse-i18n";
import PropertyEngineConfigurator from "discourse/plugins/discourse-workflows/admin/components/workflows/configurators/property-engine";
import WorkflowEditorSession from "discourse/plugins/discourse-workflows/admin/lib/workflows/editor-session";

async function renderEngine(context, { withFormApi = false } = {}) {
  const formApi = tracked(undefined);
  const registerApi = withFormApi ? (api) => (formApi.value = api) : undefined;

  await render(
    <template>
      <Form
        @data={{context.configuration}}
        @onRegisterApi={{registerApi}}
        as |form transientData|
      >
        <PropertyEngineConfigurator
          @configuration={{transientData}}
          @connections={{context.connections}}
          @form={{form}}
          @formApi={{formApi.value}}
          @node={{context.node}}
          @nodes={{context.nodes}}
          @nodeType={{context.nodeType}}
          @nodeTypes={{context.nodeTypes}}
          @onChange={{context.onChange}}
          @schema={{context.schema}}
          @session={{context.session}}
        />
      </Form>
    </template>
  );

  return formApi.value;
}

module("Integration | Component | workflows property engine", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    pretender.get("/svg-sprite/picker-search", () =>
      response(200, {
        icons: [
          { id: "gear", symbol: '<symbol id="gear"></symbol>' },
          { id: "bolt", symbol: '<symbol id="bolt"></symbol>' },
        ],
        has_more: false,
      })
    );
    pretender.get("/admin/plugins/discourse-workflows/variables.json", () =>
      response(200, { variables: [] })
    );
    this.session = new WorkflowEditorSession({
      workflowId: 7,
      lastExecutionRunData: {},
    });
  });

  hooks.afterEach(function () {
    delete I18n.translations[I18n.locale]?.js?.discourse_workflows?.post
      ?.raw_tooltip;
    sinon.restore();
  });

  test("edits existing grouped form fields and keeps their choice values and attributes when moved", async function (assert) {
    const dropdown = {
      field_type: "dropdown",
      field_label: "Meal",
      options: ["Lunch", { value: "Dinner" }],
      field_name: "meal_code",
    };
    this.configuration = { form_fields: { values: dropdown } };
    this.nodeType = "trigger:form";
    this.nodeTypes = [{ identifier: this.nodeType, name: this.nodeType }];
    this.schema = {
      form_fields: {
        type: "fixed_collection",
        ui: { control: "form_fields" },
        options: [
          {
            name: "values",
            values: {
              field_label: { type: "string", required: true },
              field_type: {
                type: "options",
                options: ["text", "dropdown"],
                default: "text",
                required: true,
              },
              description: { type: "string" },
              options: {
                type: "fixed_collection",
                display_options: { show: { field_type: ["dropdown"] } },
                options: [
                  {
                    name: "values",
                    values: { value: { type: "string", required: true } },
                  },
                ],
              },
            },
          },
        ],
      },
    };

    const api = await renderEngine(this, { withFormApi: true });
    const cards = ".form-definition-editor__question";
    const add = ".form-definition-editor__add";
    assert.deepEqual(
      api.get("form_fields"),
      { values: dropdown },
      "opening a singleton leaves its representation intact"
    );
    await fillIn('[name="form_fields.values.options.0"]', "Breakfast");
    await click(".form-definition-editor__attributes");
    await click('[data-field-attribute="description"]');
    assert
      .dom('[name="form_fields.values.description"]')
      .exists("a blank optional attribute can be opened");

    await click(add);
    await click(`${cards}:first-child [data-field-action="down"]`);
    assert
      .dom('[name="form_fields.values.1.description"]')
      .exists("the open attribute follows the moved field");
    assert
      .dom(`${cards}:last-child [data-field-action="up"]`)
      .isFocused("focus follows the moved field");
    assert.deepEqual(
      api.get("form_fields.values")[1],
      {
        ...dropdown,
        options: ["Breakfast", { value: "Dinner" }],
      },
      "changing one choice preserves the remaining values and the output key"
    );

    await click(`${cards}:first-child [data-field-action="remove"]`);
    assert
      .dom(cards)
      .exists({ count: 1 }, "removing a field keeps its neighbor");
    assert
      .dom('[name="form_fields.values.0.options.1.value"]')
      .hasValue(
        "Dinner",
        "the original object choice is editable at its new path"
      );

    await click(".form-definition-editor__add-choice");
    await fillIn('[name="form_fields.values.0.options.2.value"]', "Supper");
    assert.deepEqual(api.get("form_fields.values.0.options"), [
      "Breakfast",
      { value: "Dinner" },
      { value: "Supper" },
    ]);
  });

  test("preserves focus for scalar fields while typing", async function (assert) {
    this.configuration = { title: "" };
    this.nodeType = "action:topic";
    this.schema = {
      title: {
        type: "string",
        required: true,
      },
    };

    await renderEngine(this);

    await fillIn("input", "Hello");

    assert.dom("input").hasValue("Hello");
    assert.dom("input").isFocused();
  });

  test("picks emojis for emoji fields", async function (assert) {
    pretender.get("/emojis.json", () =>
      response(emojisFixtures["/emojis.json"])
    );
    pretender.get("/emojis/search-aliases.json", () => response([]));

    this.configuration = { reaction: null };
    this.nodeType = "action:topic";
    this.schema = {
      reaction: {
        type: "emoji",
        no_data_expression: true,
      },
    };

    const formApi = await renderEngine(this, { withFormApi: true });

    await click(".btn-emoji");
    await emojiPicker(".emoji-picker").select("grinning");

    assert.strictEqual(formApi.get("reaction"), "grinning");
  });

  test("validates optional integer fields that do not support expressions", async function (assert) {
    this.configuration = { post_number: "" };
    this.nodeType = "trigger:post_button";
    this.schema = {
      post_number: {
        type: "integer",
        required: false,
        min: 1,
        no_data_expression: true,
      },
    };

    const formApi = await renderEngine(this, { withFormApi: true });

    await formApi.submit();
    assert
      .form()
      .field("post_number")
      .hasNoErrors("the optional field is valid while blank");

    await fillIn("input[name='post_number']", "1.5");
    await formApi.submit();
    assert
      .form()
      .field("post_number")
      .hasError(
        i18n("form_kit.errors.not_an_integer"),
        "a fractional value shows the integer validation error"
      );

    await fillIn("input[name='post_number']", "2");
    await formApi.submit();
    assert
      .form()
      .field("post_number")
      .hasNoErrors("an integer value clears the validation error");
  });

  test("expression-enabled integer fields accept expressions", async function (assert) {
    this.configuration = { post_number: "={{ $json.post_number }}" };
    this.nodeType = "trigger:post_button";
    this.schema = {
      post_number: {
        type: "integer",
        min: 1,
      },
    };

    const formApi = await renderEngine(this, { withFormApi: true });

    assert.dom(".workflows-variable-input").includesText("post_number");

    await formApi.submit();
    assert
      .form()
      .field("post_number")
      .hasNoErrors("the expression is not treated as a literal integer");
  });

  test("renders an inline description and a tooltip independently", async function (assert) {
    I18n.translations[I18n.locale].js.discourse_workflows.post.raw_tooltip =
      "Only visible to the agent";

    this.configuration = { raw: "" };
    this.nodeType = "action:post";
    this.nodeTypes = [{ identifier: "action:post", name: "action:post" }];
    this.schema = {
      raw: {
        type: "string",
        ui: {
          control: "textarea",
        },
      },
    };

    await renderEngine(this);

    assert
      .dom(".form-kit__container-description")
      .hasText("Raw content for the post");
    assert.dom(".fk-d-tooltip__trigger").exists();

    await click(".fk-d-tooltip__trigger");

    assert
      .dom(".fk-d-tooltip__inner-content")
      .hasText("Only visible to the agent");
  });

  test("hides the tooltip when the label is hidden", async function (assert) {
    I18n.translations[I18n.locale].js.discourse_workflows.post.raw_tooltip =
      "Only visible to the agent";

    this.configuration = { raw: "" };
    this.nodeType = "action:post";
    this.nodeTypes = [{ identifier: "action:post", name: "action:post" }];
    this.schema = {
      raw: {
        type: "string",
        ui: {
          control: "textarea",
          show_label: false,
        },
      },
    };

    await renderEngine(this);

    assert.dom(".fk-d-tooltip__trigger").doesNotExist();
    assert
      .dom(".form-kit__container-description")
      .hasText("Raw content for the post");
  });

  test("renders checkbox controls from metadata", async function (assert) {
    this.configuration = {
      category_ids: [1],
      include_subcategories: true,
    };
    this.nodeType = "trigger:topic_created";
    this.schema = {
      category_ids: {
        type: "array",
        ui: {
          control: "category",
          multiple: true,
        },
      },
      include_subcategories: {
        type: "boolean",
        ui: {
          control: "checkbox",
        },
        display_options: {
          show: {
            category_ids: [{ condition: { exists: true } }],
          },
        },
      },
    };

    const formApi = await renderEngine(this, { withFormApi: true });

    assert.dom("input[type='checkbox']").isChecked();

    await click("input[type='checkbox']");

    assert.false(formApi.get("include_subcategories"));
  });

  test("hides fields conditioned on a category list when it is empty", async function (assert) {
    this.configuration = {
      category_ids: [],
      include_subcategories: true,
    };
    this.nodeType = "trigger:topic_created";
    this.schema = {
      category_ids: {
        type: "array",
        ui: {
          control: "category",
          multiple: true,
        },
      },
      include_subcategories: {
        type: "boolean",
        ui: {
          control: "checkbox",
        },
        display_options: {
          show: {
            category_ids: [{ condition: { exists: true } }],
          },
        },
      },
    };

    await renderEngine(this);

    assert.dom(".category-selector").exists();
    assert.dom("input[type='checkbox']").doesNotExist();
  });

  test("renders user seen trigger options as a compact condition group", async function (assert) {
    this.configuration = {
      group_ids: [],
      trigger_on_first_seen: true,
      trigger_on_not_seen_for_more_than: false,
      not_seen_for_amount: 30,
      not_seen_for_unit: "days",
    };
    this.nodeType = "trigger:user_seen";
    this.nodeTypes = [
      {
        identifier: "trigger:user_seen",
        name: "trigger:user_seen",
        version: "1.0",
        metadata: {
          groups: [
            { id: 1, name: "support" },
            { id: 2, name: "moderators" },
          ],
        },
      },
    ];
    this.schema = {
      trigger_conditions: {
        type: "custom",
        ui: {
          control: "user_seen_trigger_options",
        },
      },
      group_ids: {
        type: "multi_options",
        default: [],
        type_options: {
          load_options_method: "groups",
        },
        control_options: {
          filterable: true,
          name_property: "name",
          value_property: "id",
        },
      },
      trigger_on_first_seen: {
        type: "boolean",
        default: true,
        ui: {
          hidden: true,
        },
      },
      trigger_on_not_seen_for_more_than: {
        type: "boolean",
        default: false,
        ui: {
          hidden: true,
        },
      },
      not_seen_for_amount: {
        type: "integer",
        default: 30,
        min: 1,
        ui: {
          hidden: true,
        },
      },
      not_seen_for_unit: {
        type: "options",
        default: "days",
        options: ["hours", "days", "weeks", "months"],
        ui: {
          hidden: true,
        },
      },
    };

    const formApi = await renderEngine(this, { withFormApi: true });

    await waitFor("input[name='trigger_on_first_seen']:checked");

    assert.dom(".form-kit__control-checkbox-description").exists({ count: 2 });
    assert.deepEqual(
      findAll(".form-kit__control-checkbox-description").map((description) =>
        description.textContent.trim()
      ),
      [
        "The user has never been seen before.",
        "Only applies to users with a previous seen date.",
      ],
      "checkbox descriptions render through FormKit"
    );
    assert.dom(".multi-select").exists("the group limiter field renders");
    assert.dom("input[type='checkbox']").exists({ count: 2 });
    assert.dom("input[name='trigger_on_first_seen']").isChecked();
    assert
      .dom("input[name='trigger_on_not_seen_for_more_than']")
      .isNotChecked();
    assert.dom("input[name='not_seen_for_amount']").doesNotExist();
    assert.dom("select[name='not_seen_for_unit']").doesNotExist();

    const groupSelector = selectKit(".multi-select");
    await groupSelector.expand();
    await groupSelector.selectRowByValue("2");

    assert.deepEqual(
      formApi.get("group_ids").map(String),
      ["2"],
      "selected group IDs are saved"
    );

    await click("input[name='trigger_on_not_seen_for_more_than']");
    await waitFor("input[name='not_seen_for_amount']");

    assert.true(formApi.get("trigger_on_not_seen_for_more_than"));
    assert.strictEqual(formApi.get("not_seen_for_amount"), 30);
    assert.strictEqual(formApi.get("not_seen_for_unit"), "days");
    assert.dom(".form-kit__container.workflows-user-seen-duration").exists();
    assert.dom("input[name='not_seen_for_amount']").hasValue("30");
    assert.dom("select[name='not_seen_for_unit']").hasValue("days");

    await fillIn("input[name='not_seen_for_amount']", "45");
    await select("select[name='not_seen_for_unit']", "weeks");

    assert.strictEqual(String(formApi.get("not_seen_for_amount")), "45");
    assert.strictEqual(formApi.get("not_seen_for_unit"), "weeks");
  });

  test("can clear optional category controls", async function (assert) {
    this.siteSettings.allow_uncategorized_topics = true;

    this.configuration = {
      category_id: 2,
    };
    this.nodeType = "trigger:topic_created";
    this.schema = {
      category_id: {
        type: "integer",
        required: false,
        ui: {
          control: "category",
        },
      },
    };

    const formApi = await renderEngine(this, { withFormApi: true });

    const categoryChooser = selectKit(".category-chooser");
    const header = categoryChooser.header();

    assert.strictEqual(header.value(), "2");
    assert.dom(".btn-clear", header.el()).exists();

    await click(header.el().querySelector(".btn-clear"));

    assert.strictEqual(formApi.get("category_id"), "");
  });

  test("hides the clear button on category controls when uncategorized topics are disallowed", async function (assert) {
    this.siteSettings.allow_uncategorized_topics = false;

    this.configuration = {
      category_id: 2,
    };
    this.nodeType = "trigger:topic_created";
    this.schema = {
      category_id: {
        type: "integer",
        required: false,
        ui: {
          control: "category",
        },
      },
    };

    await renderEngine(this, { withFormApi: true });

    const categoryChooser = selectKit(".category-chooser");
    const header = categoryChooser.header();

    assert.strictEqual(header.value(), "2");
    assert
      .dom(".btn-clear", header.el())
      .doesNotExist("clearing would move the topic to uncategorized");
  });

  test("can clear optional group controls", async function (assert) {
    this.configuration = {
      group_inbox_id: 2,
    };
    this.nodeType = "trigger:topic_created";
    this.nodeTypes = [
      {
        identifier: "trigger:topic_created",
        metadata: {
          groups: [
            { id: 1, name: "support" },
            { id: 2, name: "moderators" },
          ],
        },
      },
    ];
    this.schema = {
      group_inbox_id: {
        type: "integer",
        required: false,
        type_options: {
          load_options_method: "groups",
        },
        ui: {
          control: "group_select",
        },
        control_options: {
          filterable: true,
          name_property: "name",
          value_property: "id",
        },
      },
    };

    const formApi = await renderEngine(this, { withFormApi: true });

    const groupSelector = selectKit(".combo-box");
    const header = groupSelector.header();

    assert.strictEqual(header.value(), "2");
    assert.dom(".btn-clear", header.el()).exists();

    await click(header.el().querySelector(".btn-clear"));

    assert.strictEqual(formApi.get("group_inbox_id"), null);
  });

  test("renders preloaded automatic group option by name", async function (assert) {
    this.configuration = {
      operation: "check_membership",
      group_id: 14,
    };
    this.node = {
      clientId: "node-1",
      type: "action:group",
      typeVersion: "1.0",
    };
    this.nodeType = "action:group";
    this.nodeTypes = [
      {
        identifier: "action:group",
        name: "action:group",
        version: "1.0",
        metadata: {
          groups: [
            { id: 0, name: "everyone" },
            { id: 14, name: "trust_level_2" },
          ],
        },
      },
    ];
    this.schema = {
      group_id: {
        type: "integer",
        required: true,
        type_options: {
          load_options_method: "groups",
        },
        ui: {
          control: "group_select",
        },
        control_options: {
          filterable: true,
          name_property: "name",
          value_property: "id",
        },
      },
    };

    await renderEngine(this, { withFormApi: true });

    const groupSelector = selectKit(".combo-box");

    assert.strictEqual(groupSelector.header().value(), "14");
    assert.strictEqual(groupSelector.header().label(), "trust_level_2");

    await groupSelector.expand();
    assert
      .dom(".combo-box .select-kit-row[data-value='0']")
      .hasText("everyone");
  });

  test("preserves focus for collection fields while typing", async function (assert) {
    this.configuration = {
      headers: { values: [{ key: "", value: "" }] },
    };
    this.nodeType = "action:http_request";
    this.schema = {
      headers: {
        type: "fixed_collection",
        options: [
          {
            name: "values",
            values: {
              key: {
                type: "string",
                required: true,
              },
              value: {
                type: "string",
                required: true,
              },
            },
          },
        ],
      },
    };

    await renderEngine(this);

    let [keyInput] = findAll(
      ".workflows-property-engine__collection-row input"
    );

    await fillIn(keyInput, "Authorization");

    [keyInput] = findAll(".workflows-property-engine__collection-row input");

    assert.strictEqual(keyInput.value, "Authorization");
    assert.strictEqual(document.activeElement, keyInput);
  });

  test("renders collection options as addable fields", async function (assert) {
    this.configuration = { updates: {} };
    this.nodeType = "action:user";
    this.schema = {
      updates: {
        type: "collection",
        type_options: {
          add_optional_field_button_text:
            "discourse_workflows.property_engine.add_field",
        },
        options: [
          {
            name: "title",
            type: "string",
            required: false,
          },
        ],
      },
    };

    const formApi = await renderEngine(this, { withFormApi: true });

    assert.dom(".workflows-property-engine__collection-row").doesNotExist();
    assert
      .dom(".workflows-property-engine__add-attrs-btn")
      .hasText("Add field");

    await click(".workflows-property-engine__add-attrs-btn");
    await waitFor(".dropdown-menu__item .btn-transparent");
    await click(findAll(".dropdown-menu__item .btn-transparent")[0]);

    assert.dom(".workflows-property-engine__collection-row input").exists();
    assert.dom(".form-kit__container-optional").doesNotExist();

    await fillIn(
      ".workflows-property-engine__collection-row input",
      "Updated title"
    );

    assert.deepEqual(formApi.get("updates"), { title: "Updated title" });

    await click(".workflows-property-engine__collection-delete");

    assert.deepEqual(formApi.get("updates"), {});
  });

  test("renders collection boolean options inline", async function (assert) {
    this.configuration = { updates: {} };
    this.nodeType = "action:user";
    this.schema = {
      updates: {
        type: "collection",
        options: [
          {
            name: "trust_level_locked",
            type: "boolean",
            required: false,
          },
        ],
      },
    };

    const formApi = await renderEngine(this, { withFormApi: true });

    await click(".workflows-property-engine__add-attrs-btn");
    await waitFor(".dropdown-menu__item .btn-transparent");
    await click(findAll(".dropdown-menu__item .btn-transparent")[0]);

    assert
      .dom(".workflows-property-engine__collection-row")
      .hasClass("--inline-control", "boolean rows use the inline row modifier");
    assert
      .dom(
        ".workflows-property-engine__collection-row .d-toggle-switch__checkbox"
      )
      .hasAttribute("aria-checked", "false");
    assert.deepEqual(formApi.get("updates"), {
      trust_level_locked: false,
    });

    await click(
      ".workflows-property-engine__collection-row .d-toggle-switch__checkbox"
    );

    assert.deepEqual(formApi.get("updates"), {
      trust_level_locked: true,
    });
  });

  test("toggles optional fixed collection fields in the Attributes menu", async function (assert) {
    this.configuration = { entries: { values: [{ label: "Guests" }] } };
    this.schema = {
      entries: {
        type: "fixed_collection",
        type_options: { multiple_values: true, hide_optional_fields: true },
        options: [
          {
            name: "values",
            values: {
              label: { type: "string", required: true },
              description: { type: "string" },
            },
          },
        ],
      },
    };
    const form = await renderEngine(this, { withFormApi: true });
    const trigger = ".workflows-property-engine__add-attrs-btn";
    const option = ".dropdown-menu__item button";
    const input = 'input[name="entries.values.0.description"]';
    assert.dom(input).doesNotExist();
    await click(trigger);
    assert.dom(option).hasAttribute("aria-pressed", "false");
    await click(option);
    await fillIn(input, "Party size");
    await click(trigger);
    assert.dom(option).hasAttribute("aria-pressed", "true");
    await click(option);
    assert.dom(input).doesNotExist();
    assert.strictEqual(form.get("entries.values.0.description"), "");
  });

  test("renders fixed collections with missing group data", async function (assert) {
    this.configuration = { entries: {} };
    this.nodeType = "action:log";
    this.schema = {
      entries: {
        type: "fixed_collection",
        type_options: {
          multiple_values: true,
        },
        options: [
          {
            name: "values",
            values: {
              key: {
                type: "string",
                required: true,
                no_data_expression: true,
              },
              value: {
                type: "string",
                required: true,
              },
            },
          },
        ],
      },
    };

    const formApi = await renderEngine(this, { withFormApi: true });

    assert.dom(".workflows-property-engine__collection-row").doesNotExist();

    await click(".btn-default");

    assert.dom(".workflows-property-engine__collection-row").exists();
    assert.strictEqual(formApi.get("entries.values").length, 1);
  });

  test("picks an options field from a select with the new select controls", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    this.configuration = { mode: "and" };
    this.nodeType = "action:topic";
    this.schema = {
      mode: {
        type: "options",
        required: false,
        options: ["and", "or"],
        no_data_expression: true,
        control_options: { none: "cancel" },
      },
    };

    const formApi = await renderEngine(this, { withFormApi: true });

    assert.deepEqual(
      await formKit().field("mode").options(),
      [NO_VALUE_OPTION, "and", "or"],
      "the schema's none option leads the options"
    );

    const picker = dSelect('[data-name="mode"] .d-select');
    await picker.open();
    assert.strictEqual(
      picker.options().find((option) => option.kind === "none")?.label,
      i18n("cancel"),
      "the none option uses the schema's text"
    );
    await picker.close();

    await formKit().field("mode").select("or");
    assert.strictEqual(formApi.get("mode"), "or", "the pick is stored");
  });

  test("edits optional fixed collection styles and icons without expressions", async function (assert) {
    this.configuration = {
      buttons: {
        values: [{ label: "Approve", value: "approve" }],
      },
    };
    this.nodeType = "action:chat_approval";
    this.schema = {
      buttons: {
        type: "fixed_collection",
        options: [
          {
            name: "values",
            values: {
              label: {
                type: "string",
                required: true,
                no_data_expression: true,
              },
              value: {
                type: "string",
                required: true,
                no_data_expression: true,
              },
              style: {
                type: "options",
                required: false,
                options: [
                  "default",
                  "primary",
                  "danger",
                  "success",
                  "flat",
                  "transparent",
                ],
                no_data_expression: true,
                control_options: {
                  none: "none_placeholder",
                },
              },
              icon: {
                type: "icon",
                required: false,
                no_data_expression: true,
              },
            },
          },
        ],
        type_options: {
          multiple_values: true,
        },
      },
    };

    const formApi = await renderEngine(this, { withFormApi: true });

    const row = ".workflows-property-engine__collection-row";
    const styleField = '[data-name="buttons.values.0.style"]';
    const iconField = '[data-name="buttons.values.0.icon"]';

    assert.dom(styleField).exists("the optional style is always shown");
    assert.dom(iconField).exists("the optional icon is always shown");
    assert
      .dom(`${row} .workflows-property-engine__mode-control`)
      .doesNotExist("the button fields do not offer expression controls");

    await select(`${styleField} select`, "primary");

    assert.strictEqual(
      formApi.get("buttons.values.0.style"),
      "primary",
      "the nested style is selected"
    );
    assert
      .dom(`${styleField} option[value="${NO_VALUE_OPTION}"]`)
      .hasText(
        i18n("none_placeholder"),
        "the opt-in no-value option remains available after selection"
      );

    await click(`${iconField} .d-icon-grid-picker-trigger`);
    await waitFor("[data-icon-id='gear']");
    await click("[data-icon-id='gear']");

    assert.strictEqual(
      formApi.get("buttons.values.0.icon"),
      "gear",
      "the nested icon is selected"
    );
    assert
      .dom(`${iconField} .d-icon-grid-picker__clear`)
      .exists("the optional icon can be cleared");

    await select(`${styleField} select`, NO_VALUE_OPTION);
    await click(`${iconField} .d-icon-grid-picker__clear`);

    assert.strictEqual(
      formApi.get("buttons.values.0.style"),
      null,
      "the nested style is cleared"
    );
    assert.strictEqual(
      formApi.get("buttons.values.0.icon"),
      null,
      "the nested icon is cleared"
    );
  });

  test("reorders sortable fixed collection items", async function (assert) {
    this.configuration = {
      buttons: {
        values: [
          { label: "Approve", value: "approve" },
          { label: "Deny", value: "deny" },
        ],
      },
    };
    this.nodeType = "action:chat_approval";
    this.onChange = sinon.spy();
    this.schema = {
      buttons: {
        type: "fixed_collection",
        type_options: {
          multiple_values: true,
          sortable: true,
        },
        options: [
          {
            name: "values",
            values: {
              label: {
                type: "string",
                required: true,
                no_data_expression: true,
              },
              value: {
                type: "string",
                required: true,
                no_data_expression: true,
              },
            },
          },
        ],
      },
    };

    const formApi = await renderEngine(this, { withFormApi: true });

    const moveItemSelector = (direction, position) =>
      `[aria-label="${i18n(
        `discourse_workflows.property_engine.move_item_${direction}`,
        { position }
      )}"]`;
    const moveButtons = (direction) => [
      find(moveItemSelector(direction, 1)),
      find(moveItemSelector(direction, 2)),
    ];
    let moveUpButtons = moveButtons("up");
    let moveDownButtons = moveButtons("down");

    assert
      .dom(".workflows-property-engine__collection-move")
      .exists({ count: 4 }, "each item has reorder controls");
    assert.dom(moveUpButtons[0]).isDisabled("the first item cannot move up");
    assert.dom(moveDownButtons[1]).isDisabled("the last item cannot move down");

    await click(moveUpButtons[1]);

    assert.deepEqual(
      formApi.get("buttons.values"),
      [
        { label: "Deny", value: "deny" },
        { label: "Approve", value: "approve" },
      ],
      "moving up updates the collection value"
    );
    assert
      .dom(findAll(".workflows-property-engine__collection-row input")[0])
      .hasValue("Deny", "the reordered value renders in the first row");
    assert.true(this.onChange.calledOnce, "the editor observes the reorder");

    moveDownButtons = moveButtons("down");
    await click(moveDownButtons[0]);

    assert.deepEqual(
      formApi.get("buttons.values"),
      [
        { label: "Approve", value: "approve" },
        { label: "Deny", value: "deny" },
      ],
      "moving down updates the collection value"
    );
    assert.true(this.onChange.calledTwice, "the editor observes each reorder");

    moveUpButtons = moveButtons("up");
    moveDownButtons = moveButtons("down");
    assert.dom(moveUpButtons[0]).isDisabled("the first boundary is restored");
    assert.dom(moveDownButtons[1]).isDisabled("the last boundary is restored");
  });

  test("does not add reorder controls to non-sortable fixed collections", async function (assert) {
    this.configuration = {
      entries: {
        values: [{ key: "first" }, { key: "second" }],
      },
    };
    this.nodeType = "action:log";
    this.schema = {
      entries: {
        type: "fixed_collection",
        type_options: {
          multiple_values: true,
        },
        options: [
          {
            name: "values",
            values: {
              key: {
                type: "string",
                required: true,
                no_data_expression: true,
              },
            },
          },
        ],
      },
    };

    await renderEngine(this);

    assert
      .dom(".workflows-property-engine__collection-order-controls")
      .doesNotExist("reordering remains opt-in");
    assert
      .dom(".workflows-property-engine__collection-delete")
      .exists({ count: 2 }, "existing collection controls remain unchanged");
  });

  test("labels fixed collection remove buttons for items without a name", async function (assert) {
    this.configuration = { entries: { values: [{ aggregation: "count" }] } };
    this.nodeType = "action:log";
    this.schema = {
      entries: {
        type: "fixed_collection",
        type_options: {
          multiple_values: true,
        },
        options: [
          {
            name: "values",
            values: {
              aggregation: {
                type: "string",
                required: true,
                no_data_expression: true,
              },
            },
          },
        ],
      },
    };

    await renderEngine(this);

    assert
      .dom(".workflows-property-engine__collection-delete")
      .hasAria("label", i18n("discourse_workflows.property_engine.remove_item"))
      .hasAttribute(
        "title",
        i18n("discourse_workflows.property_engine.remove_item")
      );
  });

  test("labels fixed collection remove buttons with the item name", async function (assert) {
    this.configuration = { entries: { values: [{ name: "Alpha" }] } };
    this.nodeType = "action:log";
    this.schema = {
      entries: {
        type: "fixed_collection",
        type_options: {
          multiple_values: true,
        },
        options: [
          {
            name: "values",
            values: {
              name: {
                type: "string",
                required: true,
                no_data_expression: true,
              },
            },
          },
        ],
      },
    };

    await renderEngine(this);

    assert.dom(".workflows-property-engine__collection-delete").hasAria(
      "label",
      i18n("discourse_workflows.property_engine.remove_assignment", {
        name: "Alpha",
      })
    );
  });

  test("only titles the fixed collection add button when a maximum exists", async function (assert) {
    this.configuration = { entries: { values: [] }, capped: { values: [] } };
    this.nodeType = "action:log";
    this.schema = {
      entries: {
        type: "fixed_collection",
        type_options: {
          multiple_values: true,
        },
        options: [
          {
            name: "values",
            values: {
              key: { type: "string", required: true },
            },
          },
        ],
      },
      capped: {
        type: "fixed_collection",
        max_items: 1,
        type_options: {
          multiple_values: true,
        },
        options: [
          {
            name: "values",
            values: {
              key: { type: "string", required: true },
            },
          },
        ],
      },
    };

    await renderEngine(this);

    const addButtons = findAll(".form-kit__section .btn-default");

    assert.dom(addButtons[0]).doesNotHaveAttribute("title");
    assert.dom(addButtons[1]).hasAttribute(
      "title",
      i18n("discourse_workflows.property_engine.max_items_reached", {
        count: 1,
      })
    );
  });

  test("renders condition builder controls inside the property engine", async function (assert) {
    this.configuration = {
      conditions: [],
    };
    this.node = {
      clientId: "branch",
      type: "condition:if",
      name: "Branch",
    };
    this.nodes = [
      {
        clientId: "trigger",
        type: "trigger:manual",
        name: "Trigger",
      },
      {
        clientId: "secondary",
        type: "action:http_request",
        name: "Secondary",
      },
      {
        clientId: "branch",
        type: "condition:if",
        name: "Branch",
      },
    ];
    this.connections = [
      {
        sourceClientId: "trigger",
        targetClientId: "branch",
      },
      {
        sourceClientId: "secondary",
        targetClientId: "branch",
        targetInputIndex: 1,
      },
    ];
    this.nodeTypes = [];
    this.nodeType = "condition:if";
    this.schema = {
      conditions: {
        type: "array",
        ui: {
          control: "condition_builder",
        },
      },
    };
    this.session.lastExecutionRunData = {
      Trigger: [
        {
          status: "success",
          outputs: [
            {
              index: 0,
              items: [
                { json: { status: "ok", "topic title": { "post-count": 2 } } },
              ],
              item_count: 1,
            },
          ],
        },
      ],
      Secondary: [
        {
          status: "success",
          outputs: [
            {
              index: 0,
              items: [{ json: { secondary_status: "ok" } }],
              item_count: 1,
            },
          ],
        },
      ],
      Branch: [
        {
          status: "success",
          inputs: [
            {
              index: 0,
              items: [
                { json: { status: "ok", "topic title": { "post-count": 2 } } },
              ],
              item_count: 1,
              source: { node_name: "Trigger", output_index: 0 },
            },
            {
              index: 1,
              items: [{ json: { secondary_status: "ok" } }],
              item_count: 1,
              source: { node_name: "Secondary", output_index: 0 },
            },
          ],
        },
      ],
    };

    const formApi = await renderEngine(this, { withFormApi: true });

    await click(".workflows-empty-state .btn-primary");

    const conditions = formApi.get("conditions");
    assert.strictEqual(conditions.length, 1);
    assert.dom(".workflows-property-engine__collection-row").exists();
    assert
      .dom(
        ".workflows-property-engine__collection-row option[value='$json.status']"
      )
      .exists();
    assert
      .dom(
        '.workflows-property-engine__collection-row option[value=\'$json["topic title"]["post-count"]\']'
      )
      .exists();
    assert
      .dom(
        ".workflows-property-engine__collection-row option[value='$(\"Secondary\").all(0)[$itemIndex].json.secondary_status']"
      )
      .hasText("Secondary.secondary_status");

    await select(
      ".workflows-property-engine__collection-row select",
      '$json["topic title"]["post-count"]'
    );

    assert.strictEqual(
      formApi.get("conditions.0.leftValue"),
      '={{ $json["topic title"]["post-count"] }}'
    );
  });

  test("condition builder supports declared integer and array fields", async function (assert) {
    this.session.outputSchemas = {
      trigger: [
        {
          type: "object",
          properties: {
            post: {
              type: "object",
              properties: {
                id: { type: "integer" },
                mixed: { type: ["integer", "string"] },
                tags: { type: "array", items: { type: "string" } },
              },
            },
          },
        },
      ],
    };
    this.configuration = { conditions: [] };
    this.node = {
      clientId: "branch",
      type: "condition:if",
      name: "Branch",
    };
    this.nodes = [
      {
        clientId: "trigger",
        type: "trigger:sample",
        typeVersion: "1.0",
        name: "Trigger",
      },
      {
        clientId: "branch",
        type: "condition:if",
        name: "Branch",
      },
    ];
    this.connections = [
      {
        sourceClientId: "trigger",
        targetClientId: "branch",
      },
    ];
    this.nodeType = "condition:if";
    this.schema = {
      conditions: {
        type: "array",
        ui: { control: "condition_builder" },
      },
    };

    const formApi = await renderEngine(this, { withFormApi: true });

    await click(".workflows-empty-state .btn-primary");

    assert
      .dom("option[value='$json.post.tags']")
      .exists("offers the array itself for array operators");
    assert
      .dom("option[value='$json.post.tags[0]']")
      .exists("also offers the declared array item path");
    assert
      .dom("option[value='$json.post.mixed']")
      .doesNotExist("does not guess an operator type for union fields");

    await select(
      ".workflows-property-engine__collection-row select",
      "$json.post.id"
    );

    assert.deepEqual(
      formApi.get("conditions.0.operator"),
      {
        operation: "equals",
        type: "number",
        singleValue: false,
      },
      "stores the runtime-supported number type for declared integers"
    );
  });

  test("renders webhook URL previews from schema controls", async function (assert) {
    this.configuration = { path: "my-hook" };
    this.nodeType = "trigger:webhook";
    this.schema = {
      path: {
        type: "string",
      },
      url_preview: {
        type: "custom",
        ui: {
          control: "url_preview",
        },
      },
    };

    await renderEngine(this);

    assert
      .dom(".workflows-url-preview code")
      .includesText("/workflows/webhooks/my-hook");
  });

  test("summarize placeholders use server output keys and add/remove notify changes", async function (assert) {
    this.session.outputSchemas = {
      "summarize-1": [
        {
          type: "object",
          properties: { region: {}, sum_a_total: {}, sum_b_total: {} },
        },
      ],
    };
    this.configuration = {
      fields_to_summarize: {
        values: [
          { aggregation: "sum", field: "a.total", output_field_name: "" },
          { aggregation: "sum", field: "b.total", output_field_name: "" },
        ],
      },
    };
    this.node = { clientId: "summarize-1", type: "action:summarize" };
    this.nodeType = "action:summarize";
    this.onChange = sinon.spy();
    this.schema = {
      fields_to_summarize: {
        type: "fixed_collection",
        ui: { control: "summarize_aggregations" },
        type_options: { multiple_values: true },
        options: [
          {
            name: "values",
            values: {
              aggregation: {
                type: "options",
                options: ["sum"],
                no_data_expression: true,
              },
              field: { type: "string", no_data_expression: true },
              output_field_name: {
                type: "string",
                no_data_expression: true,
              },
            },
          },
        ],
      },
    };

    await renderEngine(this);

    assert.deepEqual(
      findAll(".workflows-summarize-row__control--derived input").map(
        (input) => input.placeholder
      ),
      ["sum_a_total", "sum_b_total"]
    );

    await click(".workflows-property-engine__collection-delete");
    assert.true(this.onChange.calledOnce);

    await click("button.btn-default:has(.d-icon-plus)");
    assert.true(this.onChange.calledTwice);
  });

  test("renders form trigger test and production URL controls", async function (assert) {
    sinon.stub(window, "open");
    pretender.post(
      "/admin/plugins/discourse-workflows/workflows/7/form-test-sessions.json",
      (request) => {
        assert.strictEqual(
          request.requestBody,
          "trigger_node_id=trigger-1",
          "posts the selected form trigger node id"
        );
        return response(201, {
          test_url: "/workflows/form-test/test-token",
        });
      }
    );

    this.configuration = {};
    this.node = {
      clientId: "trigger-1",
      type: "trigger:form",
      webhookId: "a1b2c3d4-e5f6-7890-abcd-ef0123456789",
    };
    this.nodeType = "trigger:form";
    this.schema = {
      url_preview: {
        type: "custom",
        ui: {
          control: "url_preview",
        },
      },
    };

    await renderEngine(this);

    assert.dom(".workflows-url-preview-mode__button").exists({ count: 2 });
    assert
      .dom(".workflows-url-preview code")
      .includesText("/workflows/form/a1b2c3d4-e5f6-7890-abcd-ef0123456789");

    await click(".workflows-url-preview-mode__button:first-child");
    assert
      .dom(".workflows-url-preview code")
      .includesText("Listen for test event");

    await click(".workflows-url-preview");

    assert.true(window.open.calledOnce);
    assert
      .dom(".workflows-url-preview code")
      .includesText("/workflows/form-test/test-token");
  });

  test("renders webhook trigger test and production URL controls", async function (assert) {
    pretender.post(
      "/admin/plugins/discourse-workflows/workflows/7/webhook-test-listeners.json",
      (request) => {
        assert.strictEqual(
          request.requestBody,
          "trigger_node_id=webhook-1",
          "posts the selected webhook trigger node id"
        );
        return response(201, {
          listener_id: "listener-1",
          test_url: "/workflows/webhook-test/listener-1/my-hook",
          expires_at: new Date(Date.now() + 120_000).toISOString(),
        });
      }
    );

    this.configuration = { path: "my-hook" };
    this.node = { clientId: "webhook-1", type: "trigger:webhook" };
    this.nodeType = "trigger:webhook";
    this.schema = {
      path: {
        type: "string",
      },
      url_preview: {
        type: "custom",
        ui: {
          control: "url_preview",
        },
      },
    };

    await renderEngine(this);

    assert.dom(".workflows-url-preview-mode__button").exists({ count: 2 });
    assert
      .dom(".workflows-url-preview code")
      .includesText("/workflows/webhooks/my-hook");

    await click(".workflows-url-preview-mode__button:first-child");
    assert
      .dom(".workflows-url-preview code")
      .includesText("Listen for test event");

    await click(".workflows-url-preview");

    assert
      .dom(".workflows-url-preview code")
      .includesText("/workflows/webhook-test/listener-1/my-hook");
    assert
      .dom(".workflows-url-preview__status")
      .includesText("Listening for test event");
  });

  test("renders icon fields with the form-kit icon control", async function (assert) {
    this.configuration = { icon: "gear" };
    this.nodeType = "trigger:topic_admin_button";
    this.schema = {
      icon: {
        type: "icon",
      },
    };

    const formApi = await renderEngine(this, { withFormApi: true });

    assert.dom(".form-kit__control-icon").exists();
    assert.dom(".form-kit__control-icon").hasAttribute("data-value", "gear");

    await click(".form-kit__control-icon .d-icon-grid-picker-trigger");
    await waitFor(".d-icon-grid-picker__icon");
    await click('[data-icon-id="bolt"]');

    assert.dom(".form-kit__control-icon").hasAttribute("data-value", "bolt");

    await click(
      '.workflows-property-engine__mode-control input[value="dynamic"]'
    );

    assert.strictEqual(formApi.get("icon"), "=bolt");
    assert.dom(".workflows-variable-input").exists();
  });

  test("shows expected value hints in dynamic mode", async function (assert) {
    this.configuration = { channel_id: "2" };
    this.nodeType = "action:send_chat_message";
    this.schema = {
      channel_id: {
        type: "integer",
        ui: {
          dynamic_value: "chat_channel_id",
        },
      },
    };

    await renderEngine(this, { withFormApi: true });

    assert.dom(".workflows-property-engine__dynamic-hint").doesNotExist();

    await click(
      '.workflows-property-engine__mode-control input[value="dynamic"]'
    );

    assert
      .dom(".workflows-property-engine__dynamic-hint")
      .hasText("Must resolve to a chat channel ID.");
  });

  test("select fields render with correct initial value", async function (assert) {
    this.configuration = { combinator: "or" };
    this.nodeType = "condition:if";
    this.schema = {
      combinator: {
        type: "options",
        options: ["and", "or"],
        default: "and",
        no_data_expression: true,
      },
    };

    await renderEngine(this);

    assert.dom("select").hasValue("or");
  });

  test("updates badge reason visibility when the selected badge changes", async function (assert) {
    this.configuration = { operation: "grant", badge_id: 1 };
    this.nodeType = "action:badge";
    this.nodeTypes = [
      {
        identifier: "action:badge",
        metadata: {
          badges: [
            { id: 1, name: "Community badge", hide_reason: false },
            { id: 2, name: "Anniversary", hide_reason: true },
          ],
        },
      },
    ];
    this.schema = {
      badge_id: {
        type: "integer",
        type_options: { load_options_method: "badges" },
        ui: { control: "combo_box" },
        control_options: { value_property: "id", name_property: "name" },
      },
      reason: {
        type: "string",
        display_options: {
          show: { operation: ["grant"] },
          hide: {
            badge_id: [
              {
                condition: {
                  metadata_flag: { collection: "badges", flag: "hide_reason" },
                },
              },
            ],
          },
        },
      },
    };

    await renderEngine(this);
    assert.dom('input[name="reason"]').exists("a badge can show its reason");

    const badgeChooser = selectKit(".combo-box");
    await badgeChooser.expand();
    await badgeChooser.selectRowByValue(2);
    assert
      .dom('input[name="reason"]')
      .doesNotExist("the selected badge can never display its reason");

    await badgeChooser.expand();
    await badgeChooser.selectRowByValue(1);
    assert
      .dom('input[name="reason"]')
      .exists("switching back restores the reason field");
  });

  test("renders combo boxes from metadata and applies option patches", async function (assert) {
    this.configuration = {
      agent_force_default_llm: true,
      agent_id: 2,
      agent_name: "",
      llm_model_id: 99,
    };
    this.nodeType = "action:ai_agent";
    this.nodeTypes = [
      {
        identifier: "action:ai_agent",
        metadata: {
          agents: [
            { id: 1, name: "Support Bot", force_default_llm: false },
            { id: 2, name: "Helper Bot", force_default_llm: true },
          ],
          i18n_prefix: "discourse_ai.discourse_workflows",
        },
      },
    ];
    this.schema = {
      agent_id: {
        type: "integer",
        required: true,
        type_options: {
          load_options_method: "agents",
        },
        no_data_expression: true,
        ui: {
          control: "combo_box",
        },
        control_options: {
          filterable: true,
          name_property: "name",
          none: "discourse_ai.discourse_workflows.ai_agent.select_agent",
          resets: ["llm_model_id"],
          set_from_option: {
            agent_force_default_llm: "force_default_llm",
            agent_name: "name",
          },
          value_property: "id",
        },
      },
    };

    const formApi = await renderEngine(this, { withFormApi: true });

    const selector = selectKit(".combo-box");
    assert.strictEqual(selector.header().value(), "2");
    assert.strictEqual(selector.header().label(), "Helper Bot");

    await selector.expand();
    await selector.selectRowByValue("1");

    assert.strictEqual(String(formApi.get("agent_id")), "1");
    assert.false(formApi.get("agent_force_default_llm"));
    assert.strictEqual(formApi.get("agent_name"), "Support Bot");
    assert.strictEqual(formApi.get("llm_model_id"), null);
  });

  test("renders combo box actions with the selected field value as a route model", async function (assert) {
    const router = this.owner.lookup("service:router");
    const transitionTo = sinon.stub(router, "transitionTo");

    this.configuration = {
      workflow_id: null,
    };
    this.nodeType = "action:workflow_call";
    this.nodeTypes = [
      {
        identifier: "action:workflow_call",
        metadata: {
          callable_workflows: [{ id: 8, name: "Child workflow" }],
        },
      },
    ];
    this.schema = {
      workflow_id: {
        type: "integer",
        required: true,
        type_options: {
          load_options_method: "callable_workflows",
        },
        no_data_expression: true,
        ui: {
          control: "combo_box",
        },
        control_options: {
          action_icon: "up-right-from-square",
          action_label: "discourse_workflows.workflow_call.open_workflow",
          action_route: "adminPlugins.show.discourse-workflows.show",
          action_route_models: [{ source: "field_value" }],
          name_property: "name",
          value_property: "id",
        },
      },
    };

    await renderEngine(this);

    assert
      .dom(".workflows-property-engine__select-with-action > .btn")
      .doesNotExist();

    const comboBox = find(".combo-box");
    const selector = selectKit(".combo-box");
    await selector.expand();
    await selector.selectRowByValue("8");

    assert.strictEqual(
      find(".combo-box"),
      comboBox,
      "keeps the picker mounted when the action button appears"
    );
    assert
      .dom(".workflows-property-engine__select-with-action > .btn")
      .hasAttribute("title", "Open workflow")
      .hasAria("label", "Open workflow");

    await click(".workflows-property-engine__select-with-action > .btn");

    assert.true(
      transitionTo.calledWith(
        "adminPlugins.show.discourse-workflows.show",
        sinon.match((value) => String(value) === "8", "selected workflow id")
      )
    );
  });

  test("applies option patches from remote combo box options", async function (assert) {
    const requests = [];
    pretender.post(
      "/admin/plugins/discourse-workflows/dynamic-node-parameters/options.json",
      (request) => {
        const body = JSON.parse(request.requestBody);
        requests.push(body);

        return response([
          {
            id: 1,
            name: "Support Bot",
            force_default_llm: false,
            resolved_llm_name: "Default LLM",
          },
        ]);
      }
    );

    this.configuration = {
      agent_force_default_llm: true,
      agent_id: null,
      agent_name: "",
      agent_resolved_llm_name: "",
      llm_model_id: 99,
    };
    this.node = {
      clientId: "node-1",
      type: "action:ai_agent",
      typeVersion: "1.0",
    };
    this.nodeType = "action:ai_agent";
    this.nodeTypes = [
      {
        identifier: "action:ai_agent",
        name: "action:ai_agent",
        version: "1.0",
      },
    ];
    this.schema = {
      agent_id: {
        type: "integer",
        required: true,
        type_options: {
          load_options_method: "agents",
        },
        no_data_expression: true,
        ui: {
          control: "combo_box",
        },
        control_options: {
          filterable: true,
          name_property: "name",
          resets: ["llm_model_id"],
          set_from_option: {
            agent_force_default_llm: "force_default_llm",
            agent_name: "name",
            agent_resolved_llm_name: "resolved_llm_name",
          },
          value_property: "id",
        },
      },
      agent_force_default_llm: {
        type: "boolean",
      },
      agent_name: {
        type: "string",
      },
      agent_resolved_llm_name: {
        type: "string",
      },
      llm_model_id: {
        type: "integer",
      },
    };

    const formApi = await renderEngine(this, { withFormApi: true });

    const selector = selectKit(".combo-box");
    await selector.expand();
    await waitFor(".combo-box .select-kit-row[data-value='1']");
    await selector.selectRowByValue("1");

    assert.strictEqual(String(formApi.get("agent_id")), "1");
    assert.false(formApi.get("agent_force_default_llm"));
    assert.strictEqual(formApi.get("agent_name"), "Support Bot");
    assert.strictEqual(formApi.get("agent_resolved_llm_name"), "Default LLM");
    assert.strictEqual(formApi.get("llm_model_id"), null);
    assert.true(requests.length >= 1);
    assert.strictEqual(requests[0].methodName, "agents");
  });

  test("renders combo box dynamic none labels from configuration", async function (assert) {
    this.configuration = {
      agent_resolved_llm_name: "Workflow LLM",
      llm_model_id: null,
    };
    this.nodeType = "action:ai_agent";
    this.nodeTypes = [
      {
        identifier: "action:ai_agent",
        metadata: {
          llm_models: [{ id: 1, name: "Override LLM" }],
        },
      },
    ];
    this.schema = {
      llm_model_id: {
        type: "integer",
        required: false,
        type_options: {
          load_options_method: "llm_models",
        },
        no_data_expression: true,
        ui: {
          control: "combo_box",
        },
        control_options: {
          name_property: "name",
          none: "discourse_ai.discourse_workflows.ai_agent.llm_model_default",
          none_label_field: "agent_resolved_llm_name",
          none_label_i18n_key:
            "discourse_ai.discourse_workflows.ai_agent.llm_model_default_with_name",
          value_property: "id",
        },
      },
    };

    await renderEngine(this);

    const selector = selectKit(".combo-box");

    assert.strictEqual(
      selector.header().label(),
      "Use agent default (Workflow LLM)"
    );
  });

  test("shows the saved and selected tool labels for the current server", async function (assert) {
    const filters = [];
    const alert = sinon.spy(this.owner.lookup("service:dialog"), "alert");
    pretender.post(
      "/admin/plugins/discourse-workflows/dynamic-node-parameters/options.json",
      (request) => {
        const { currentNodeParameters, filter } = JSON.parse(
          request.requestBody
        );
        filters.push(filter);

        const serverId = currentNodeParameters.mcp_server_id;
        if (serverId === 44) {
          return response(500, { errors: ["Could not load tools"] });
        }

        const tools = [
          { id: "weekly_forecast", name: "Weekly weather forecast" },
          { id: "forecast", name: "Weather forecast" },
          {
            id: "lookup",
            name: serverId === 42 ? "Look up a city" : "Look up a postcode",
          },
        ];
        return response(
          tools.filter(({ id }) => !filter || id.includes(filter))
        );
      }
    );

    this.configuration = { mcp_server_id: 42, tool_name: "forecast" };
    this.nodeType = "action:mcp_tool";
    this.nodeTypes = [{ name: this.nodeType, version: "1.0" }];
    this.schema = {
      tool_name: {
        type: "string",
        type_options: {
          load_options_method: "tools",
          load_options_depends_on: ["mcp_server_id"],
        },
        ui: { control: "combo_box" },
        control_options: { load_selected_option: true },
      },
    };

    const formApi = await renderEngine(this, { withFormApi: true });
    const selector = selectKit(".combo-box");

    assert.deepEqual(filters, ["forecast"], "searches for the saved tool name");
    assert.strictEqual(
      selector.header().label(),
      "Weather forecast",
      "shows the exact match's title before the dropdown opens"
    );

    await selector.expand();
    await selector.selectRowByValue("lookup");

    assert.strictEqual(
      selector.header().label(),
      "Look up a city",
      "shows the selected title"
    );
    assert.strictEqual(
      formApi.get("tool_name"),
      "lookup",
      "stores the tool name"
    );
    assert.deepEqual(
      filters,
      ["forecast", null],
      "loads the full list on open and uses the selected row's title"
    );

    formApi.set("mcp_server_id", 43);
    await settled();

    assert.strictEqual(
      selector.header().label(),
      "Look up a postcode",
      "uses the new server's title for the same tool name"
    );

    formApi.set("mcp_server_id", 44);
    await settled();

    assert.strictEqual(
      selector.header().label(),
      "lookup",
      "falls back to the saved name when the lookup fails"
    );
    assert.false(alert.called, "a failed label lookup leaves the editor open");
  });

  test("renders remote multi-select options from load options", async function (assert) {
    const requests = [];
    pretender.post(
      "/admin/plugins/discourse-workflows/dynamic-node-parameters/options.json",
      (request) => {
        const body = JSON.parse(request.requestBody);
        requests.push(body);

        return response([{ id: "foo", name: "foo" }]);
      }
    );

    this.configuration = {
      operation: "get",
      topic_id: "21",
      custom_field_names: [],
    };
    this.node = {
      clientId: "node-1",
      type: "action:topic",
      typeVersion: "1.0",
    };
    this.nodeType = "action:topic";
    this.nodeTypes = [
      {
        identifier: "action:topic",
        name: "action:topic",
        version: "1.0",
        metadata: {
          topic_custom_fields: [{ id: "system", name: "system" }],
        },
      },
    ];
    this.schema = {
      custom_field_names: {
        type: "multi_options",
        options: [],
        type_options: {
          load_options_depends_on: ["operation", "topic_id"],
          load_options_method: "topic_custom_fields",
        },
        control_options: {
          filterable: true,
          name_property: "name",
          value_property: "id",
        },
      },
    };

    const formApi = await renderEngine(this, { withFormApi: true });

    const selector = selectKit(".multi-select");
    await selector.expand();
    await waitFor(".multi-select .select-kit-row[data-value='foo']");
    await selector.selectRowByValue("foo");

    assert.deepEqual(formApi.get("custom_field_names"), ["foo"]);
    assert.strictEqual(selector.header().label(), "foo");
    assert.true(requests.length >= 1);
    assert.strictEqual(requests[0].methodName, "topic_custom_fields");
    assert.deepEqual(requests[0].currentNodeParameters, {
      operation: "get",
      topic_id: "21",
      custom_field_names: [],
    });
  });

  test("multi_input fields accept arbitrary ids and convert between fixed and dynamic", async function (assert) {
    this.configuration = { upload_ids: [] };
    this.nodeType = "action:ai_agent";
    this.schema = {
      upload_ids: {
        type: "array",
        required: false,
        ui: {
          control: "multi_input",
          expression: true,
        },
      },
    };

    const formApi = await renderEngine(this, { withFormApi: true });

    const selector = selectKit(".multi-select");

    await selector.expand();
    await selector.fillInFilter("12");
    await selector.selectRowByValue("12");
    await selector.fillInFilter("34");
    await selector.selectRowByValue("34");

    assert.deepEqual(
      formApi.get("upload_ids"),
      ["12", "34"],
      "stores entered ids"
    );

    await click(
      '.workflows-property-engine__mode-control input[value="dynamic"]'
    );

    assert.strictEqual(
      formApi.get("upload_ids"),
      '={{ ["12","34"] }}',
      "converts the fixed list into a dynamic expression"
    );

    await click(
      '.workflows-property-engine__mode-control input[value="plain"]'
    );

    assert.deepEqual(
      formApi.get("upload_ids"),
      ["12", "34"],
      "converts the dynamic expression back into a fixed list"
    );
  });

  test("boolean assignment values convert between fixed and dynamic", async function (assert) {
    this.configuration = {
      fields: {
        assignments: [{ name: "active", type: "boolean", value: false }],
      },
    };
    this.nodeType = "action:workflow_call";
    this.schema = {
      fields: {
        type: "assignment_collection",
      },
    };

    const formApi = await renderEngine(this, { withFormApi: true });

    const row = ".workflows-property-engine__collection-row";

    assert
      .dom(`${row} .form-kit__control-toggle`)
      .exists("starts as a plain toggle");
    assert
      .dom(`${row} .workflows-property-engine__mode-control`)
      .exists("offers a dynamic mode for boolean assignments");

    await click(
      `${row} .workflows-property-engine__mode-control input[value="dynamic"]`
    );

    assert
      .dom(`${row} .workflows-variable-input`)
      .exists("swaps the toggle for an expression input");
    assert.strictEqual(
      formApi.get("fields.assignments.0.value"),
      "=false",
      "seeds the expression with the previous fixed value"
    );

    await click(
      `${row} .workflows-property-engine__mode-control input[value="plain"]`
    );

    assert.false(
      formApi.get("fields.assignments.0.value"),
      "converts the expression back into a fixed boolean, not the string 'false'"
    );
  });

  test("boolean assignment values saved as expressions render in dynamic mode", async function (assert) {
    this.configuration = {
      fields: {
        assignments: [
          { name: "active", type: "boolean", value: "={{ $json.enabled }}" },
        ],
      },
    };
    this.nodeType = "action:workflow_call";
    this.schema = {
      fields: {
        type: "assignment_collection",
      },
    };

    await renderEngine(this);

    assert.dom(".form-kit__control-toggle").doesNotExist();
    assert.dom(".workflows-variable-input").includesText("enabled");
  });

  test("switching an assignment to boolean keeps an expression it already holds", async function (assert) {
    this.configuration = {
      fields: {
        assignments: [
          { name: "active", type: "string", value: "={{ $json.enabled }}" },
        ],
      },
    };
    this.nodeType = "action:workflow_call";
    this.schema = {
      fields: {
        type: "assignment_collection",
      },
    };

    const formApi = await renderEngine(this, { withFormApi: true });

    await select(
      ".workflows-property-engine__collection-row select",
      "boolean"
    );

    assert.strictEqual(
      formApi.get("fields.assignments.0.value"),
      "={{ $json.enabled }}",
      "keeps the expression when the type changes"
    );
    assert
      .dom(".form-kit__control-toggle")
      .doesNotExist("does not fall back to a toggle over an expression");
    assert.dom(".workflows-variable-input").includesText("enabled");
  });

  test("resets plain assignment values that don't fit the new type", async function (assert) {
    this.configuration = {
      fields: {
        assignments: [{ name: "active", type: "string", value: "hello" }],
      },
    };
    this.nodeType = "action:workflow_call";
    this.schema = {
      fields: {
        type: "assignment_collection",
      },
    };

    const formApi = await renderEngine(this, { withFormApi: true });

    const typeSelect = ".workflows-property-engine__collection-row select";

    await select(typeSelect, "boolean");

    assert.false(
      formApi.get("fields.assignments.0.value"),
      "a string is not carried into the toggle as truthy"
    );

    await select(typeSelect, "array");

    assert.strictEqual(
      formApi.get("fields.assignments.0.value"),
      "",
      "a boolean is not carried into the JSON editor"
    );
  });

  // Rows are keyed by index, so the survivor reuses the deleted row's component.
  test("removing a boolean assignment row keeps the survivor's expression", async function (assert) {
    this.configuration = {
      fields: {
        assignments: [
          { name: "flagged", type: "boolean", value: false },
          { name: "active", type: "boolean", value: "={{ $json.enabled }}" },
        ],
      },
    };
    this.nodeType = "action:workflow_call";
    this.schema = {
      fields: {
        type: "assignment_collection",
      },
    };

    const formApi = await renderEngine(this, { withFormApi: true });

    await click(findAll(".workflows-property-engine__collection-delete")[0]);

    assert.strictEqual(
      formApi.get("fields.assignments.0.value"),
      "={{ $json.enabled }}",
      "leaves the surviving expression untouched"
    );
    assert
      .dom(".form-kit__control-toggle")
      .doesNotExist("does not offer a toggle that would overwrite it");
    assert.dom(".workflows-variable-input").includesText("enabled");
  });

  module("with the new select controls", function (nestedHooks) {
    const TOOL = ".form-kit__field[data-name='tool_name'] .d-select";

    nestedHooks.beforeEach(function () {
      this.siteSettings.enable_new_select_controls = true;
      this.useMcpTool = (toolName) => {
        this.configuration = { mcp_server_id: 42, tool_name: toolName };
        this.nodeType = "action:mcp_tool";
        this.nodeTypes = [{ name: this.nodeType, version: "1.0" }];
        this.schema = {
          tool_name: {
            type: "string",
            type_options: {
              load_options_method: "tools",
              load_options_depends_on: ["mcp_server_id"],
            },
            ui: { control: "combo_box" },
            control_options: { load_selected_option: true },
          },
        };
      };
      this.nodeType = "action:example";
      this.listOptions = (method, options) => {
        this.nodeTypes = [
          { identifier: "action:example", metadata: { [method]: options } },
        ];
      };
      this.answerOptions = (options) => {
        const requests = [];
        this.nodeTypes = [
          { identifier: "action:example", name: "action:example" },
        ];
        pretender.post(
          "/admin/plugins/discourse-workflows/dynamic-node-parameters/options.json",
          (request) => {
            const body = JSON.parse(request.requestBody);
            requests.push(body);
            return response(
              options.filter(({ name }) => name.includes(body.filter || ""))
            );
          }
        );
        return requests;
      };
    });

    test("a required list patches the other fields and can't be emptied", async function (assert) {
      this.configuration = { agent_id: null, agent_name: "", llm_model_id: 99 };
      this.listOptions("agents", [
        { id: 1, name: "Support Bot" },
        { id: 2, name: "Helper Bot" },
      ]);
      this.schema = {
        agent_id: {
          type: "integer",
          required: true,
          type_options: { load_options_method: "agents" },
          ui: { control: "combo_box" },
          control_options: {
            none: "discourse_ai.discourse_workflows.ai_agent.llm_model_default",
            resets: ["llm_model_id"],
            set_from_option: { agent_name: "name" },
          },
        },
      };
      const agent = ".form-kit__field[data-name='agent_id'] .d-select";

      const formApi = await renderEngine(this, { withFormApi: true });

      assert
        .dSelect(agent)
        .hasPlaceholder(
          i18n("discourse_ai.discourse_workflows.ai_agent.llm_model_default")
        );
      assert.true(
        dSelect(agent).accessibleName().length > 0,
        "the field's title names it"
      );

      await dSelect(agent).select(1);

      assert.strictEqual(formApi.get("agent_id"), 1);
      assert.strictEqual(formApi.get("agent_name"), "Support Bot");
      assert.strictEqual(formApi.get("llm_model_id"), null);

      await dSelect(agent).open();

      assert.dSelect(agent).hasNoNoneOption().hasNoClear();
    });

    test("an optional list words its empty state and goes back to it", async function (assert) {
      this.configuration = {
        agent_resolved_llm_name: "Workflow LLM",
        llm_model_id: 1,
      };
      this.listOptions("llm_models", [{ id: 1, name: "Override LLM" }]);
      this.schema = {
        llm_model_id: {
          type: "integer",
          required: false,
          type_options: { load_options_method: "llm_models" },
          ui: { control: "combo_box" },
          control_options: {
            none: "discourse_ai.discourse_workflows.ai_agent.llm_model_default",
            none_label_field: "agent_resolved_llm_name",
            none_label_i18n_key:
              "discourse_ai.discourse_workflows.ai_agent.llm_model_default_with_name",
          },
        },
      };
      const model = ".form-kit__field[data-name='llm_model_id'] .d-select";

      const formApi = await renderEngine(this, { withFormApi: true });

      assert.dSelect(model).hasLabel("Override LLM");

      await dSelect(model).selectNone();

      assert.strictEqual(formApi.get("llm_model_id"), null);
      assert.dSelect(model).hasLabel("Use agent default (Workflow LLM)");
    });

    test("a prompt is a placeholder, not a choice", async function (assert) {
      this.configuration = { tag_group_id: 4 };
      this.listOptions("tag_groups", [{ id: 4, name: "Genres" }]);
      this.schema = {
        tag_group_id: {
          type: "integer",
          required: false,
          type_options: { load_options_method: "tag_groups" },
          ui: { control: "combo_box" },
          control_options: {
            none: "discourse_workflows.tag_group.tag_group_id_placeholder",
          },
        },
      };
      const group = ".form-kit__field[data-name='tag_group_id'] .d-select";

      const formApi = await renderEngine(this, { withFormApi: true });
      await dSelect(group).open();

      assert.dSelect(group).hasNoNoneOption();

      await dSelect(group).clear();

      assert.strictEqual(formApi.get("tag_group_id"), null);
      assert
        .dSelect(group)
        .hasPlaceholder(
          i18n("discourse_workflows.tag_group.tag_group_id_placeholder")
        );
    });

    test("the button beside a list appears without redrawing the list", async function (assert) {
      const transitionTo = sinon.stub(
        this.owner.lookup("service:router"),
        "transitionTo"
      );
      this.configuration = { workflow_id: null };
      this.listOptions("callable_workflows", [{ id: 8, name: "Child" }]);
      this.schema = {
        workflow_id: {
          type: "integer",
          required: true,
          type_options: { load_options_method: "callable_workflows" },
          ui: { control: "combo_box" },
          control_options: {
            action_label: "discourse_workflows.workflow_call.open_workflow",
            action_route: "adminPlugins.show.discourse-workflows.show",
            action_route_models: [{ source: "field_value" }],
          },
        },
      };
      const workflow = ".form-kit__field[data-name='workflow_id'] .d-select";
      const button = ".workflows-property-engine__select-with-action > .btn";

      await renderEngine(this);
      const element = find(workflow);

      assert.dom(button).doesNotExist();

      await dSelect(workflow).select(8);

      assert.strictEqual(find(workflow), element, "the same select stays");

      await click(button);

      assert.true(
        transitionTo.calledWith("adminPlugins.show.discourse-workflows.show", 8)
      );
    });

    test("a short list from the schema has no search", async function (assert) {
      this.configuration = { mode: "fast" };
      this.schema = {
        mode: {
          type: "string",
          required: true,
          options: ["fast", "slow"],
          ui: { control: "combo_box" },
        },
      };
      const mode = ".form-kit__field[data-name='mode'] .d-select";

      const formApi = await renderEngine(this, { withFormApi: true });

      assert.dom(mode).doesNotHaveClass("--typeahead").hasText("fast");

      await dSelect(mode).select("slow");

      assert.strictEqual(formApi.get("mode"), "slow");
    });

    test("a remote list searches on the server and keeps names it can't find", async function (assert) {
      const requests = this.answerOptions([
        { id: "bike", name: "bike" },
        { id: "band", name: "band" },
      ]);
      this.configuration = {
        topic_id: "21",
        custom_field_names: ["telescope"],
      };
      this.schema = {
        topic_id: { type: "string" },
        custom_field_names: {
          type: "multi_options",
          options: [],
          type_options: {
            load_options_depends_on: ["topic_id"],
            load_options_method: "topic_custom_fields",
          },
          control_options: { filterable: true },
        },
      };
      const names =
        ".form-kit__field[data-name='custom_field_names'] .d-select";

      const formApi = await renderEngine(this, { withFormApi: true });

      assert.strictEqual(
        dSelect(names)
          .chips()
          .find((chip) => chip.value === "telescope")?.label,
        "telescope"
      );

      await dSelect(names).search("ban");

      assert.strictEqual(requests.at(-1).filter, "ban");

      await dSelect(names).select("band");
      await dSelect(names).close();

      assert.deepEqual(formApi.get("custom_field_names"), [
        "telescope",
        "band",
      ]);

      await formApi.set("topic_id", "22");
      await dSelect(names).open();

      assert.strictEqual(
        requests.at(-1).currentNodeParameters.topic_id,
        "22",
        "a changed parameter asks again"
      );
    });

    test("a remote list names the held value when the form opens", async function (assert) {
      this.answerOptions([
        { id: 1, name: "Support Bot" },
        { id: 2, name: "Helper Bot" },
      ]);
      this.configuration = { agent_id: 2, agent_name: "" };
      this.schema = {
        agent_id: {
          type: "integer",
          required: true,
          type_options: { load_options_method: "agents" },
          ui: { control: "combo_box" },
          control_options: { set_from_option: { agent_name: "name" } },
        },
      };
      const agent = ".form-kit__field[data-name='agent_id'] .d-select";

      const formApi = await renderEngine(this, { withFormApi: true });

      assert.dSelect(agent).hasLabel("Helper Bot");

      await dSelect(agent).select(1);

      assert.strictEqual(formApi.get("agent_id"), 1);
      assert.strictEqual(formApi.get("agent_name"), "Support Bot");
    });

    test("a remote list names a saved value beyond its first page", async function (assert) {
      pretender.post(
        "/admin/plugins/discourse-workflows/dynamic-node-parameters/options.json",
        (request) => {
          const { filter } = JSON.parse(request.requestBody);
          const tools = [
            { id: "weekly_forecast", name: "Weekly weather forecast" },
            { id: "forecast", name: "Weather forecast" },
            { id: "lookup", name: "Look up a city" },
          ];
          // Without a search, the server answers with its first page only.
          return response(
            filter
              ? tools.filter(({ id }) => id.includes(filter))
              : tools.slice(0, 2)
          );
        }
      );
      this.useMcpTool("lookup");

      await renderEngine(this);

      assert.dSelect(TOOL).hasLabel("Look up a city");
    });

    test("a remote list that can't name a saved value shows it as it is, without an error dialog", async function (assert) {
      const alert = sinon.spy(this.owner.lookup("service:dialog"), "alert");
      pretender.post(
        "/admin/plugins/discourse-workflows/dynamic-node-parameters/options.json",
        () => response(500, { errors: ["Could not load tools"] })
      );
      this.useMcpTool("lookup");

      await renderEngine(this);

      assert.dSelect(TOOL).hasLabel("lookup");
      assert.false(alert.called, "a failed lookup leaves the editor open");
    });

    test("ids can be typed into a free list", async function (assert) {
      this.configuration = { upload_ids: ["12"] };
      this.schema = {
        upload_ids: {
          type: "array",
          required: false,
          ui: { control: "multi_input" },
        },
      };
      const ids = ".form-kit__field[data-name='upload_ids'] .d-select";

      const formApi = await renderEngine(this, { withFormApi: true });

      assert.strictEqual(dSelect(ids).chips()[0].label, "12");

      await dSelect(ids).selectCreate("34");

      assert.deepEqual(formApi.get("upload_ids"), ["12", "34"]);
    });

    test("a column is picked from the chosen data table", async function (assert) {
      this.configuration = { data_table_id: 6, column: "" };
      this.listOptions("data_tables", [
        { id: 6, name: "Rides", columns: [{ name: "route" }, { name: "km" }] },
      ]);
      this.schema = {
        data_table_id: {
          type: "integer",
          type_options: { load_options_method: "data_tables" },
          ui: { control: "data_table_select" },
        },
        column: {
          type: "string",
          ui: { control: "data_table_column_select" },
        },
      };
      pretender.post(
        "/admin/plugins/discourse-workflows/dynamic-node-parameters/options.json",
        () => response([])
      );
      const table = ".form-kit__field[data-name='data_table_id'] .d-select";
      const column = ".form-kit__field[data-name='column'] .d-select";

      const formApi = await renderEngine(this, { withFormApi: true });

      assert.dSelect(table).hasLabel("Rides");
      assert.dSelect(column).hasNoSelection();

      await dSelect(column).select("km");

      assert.strictEqual(formApi.get("column"), "km");

      await dSelect(column).clear();

      assert.strictEqual(formApi.get("column"), "");

      await dSelect(table).clear();

      assert.dom(column).doesNotExist();
      assert
        .dom(".workflows-property-engine__select-with-action > .btn")
        .hasText(i18n("discourse_workflows.data_tables.manage_data_tables"));
    });

    test("a group field holds ids and can be cleared when optional", async function (assert) {
      this.configuration = { group_inbox_id: "" };
      this.listOptions("groups", [
        { id: 41, name: "support" },
        { id: 42, name: "moderators" },
      ]);
      this.schema = {
        group_inbox_id: {
          type: "integer",
          required: false,
          type_options: { load_options_method: "groups" },
          ui: { control: "group_select" },
          control_options: {
            none: "discourse_workflows.topic_created.group_inbox_id_placeholder",
            value_property: "id",
          },
        },
      };
      const group = ".form-kit__field[data-name='group_inbox_id'] .d-select";

      const formApi = await renderEngine(this, { withFormApi: true });

      assert.dSelect(group).hasNoSelection();
      assert
        .dSelect(group)
        .hasPlaceholder(
          i18n("discourse_workflows.topic_created.group_inbox_id_placeholder")
        );

      await dSelect(group).select(42);

      assert.strictEqual(formApi.get("group_inbox_id"), 42);

      await dSelect(group).clear();

      assert.strictEqual(formApi.get("group_inbox_id"), null);
    });
  });
});

module(
  "Integration | Component | workflows property engine | optional attributes",
  function (hooks) {
    setupRenderingTest(hooks);

    const ATTRIBUTES = ".workflows-property-engine__attributes";

    hooks.beforeEach(function () {
      pretender.get("/admin/plugins/discourse-workflows/variables.json", () =>
        response(200, { variables: [] })
      );
      this.session = new WorkflowEditorSession({
        workflowId: 7,
        lastExecutionRunData: {},
      });
      this.nodeType = "trigger:form";
      this.schema = {
        form_fields: {
          type: "fixed_collection",
          type_options: { multiple_values: true, hide_optional_fields: true },
          options: [
            {
              name: "values",
              values: {
                field_label: { type: "string", required: true },
                field_type: { type: "string", required: true },
                description: { type: "string" },
                required: { type: "boolean" },
                placeholder: {
                  type: "string",
                  display_options: { show: { field_type: ["text"] } },
                },
              },
            },
          ],
        },
      };
      this.configuration = {
        form_fields: {
          values: [
            {
              field_label: "Name",
              field_type: "text",
              description: "Your name",
            },
          ],
        },
      };
    });

    test("keeps today's attributes menu without new select controls", async function (assert) {
      await renderEngine(this);

      assert.dom(".workflows-property-engine__add-attrs-btn").exists();
      assert.dom(ATTRIBUTES).doesNotExist();
    });

    test("picks a field's attributes from a list above them", async function (assert) {
      this.siteSettings.enable_new_select_controls = true;
      const formApi = await renderEngine(this, { withFormApi: true });

      assert.dom(".workflows-property-engine__add-attrs-btn").doesNotExist();
      assert
        .dSelect(ATTRIBUTES)
        .hasCaption(i18n("discourse_workflows.property_engine.add_attributes"))
        .hasMoreChips(
          "2",
          "counts the description and the always-shown placeholder"
        );
      const fields = findAll(`${ATTRIBUTES}, [name$='description']`);
      assert.deepEqual(
        fields.map((field) => field.matches(ATTRIBUTES)),
        [true, false],
        "the list comes before the attributes it shows"
      );

      const attributes = dSelect(ATTRIBUTES);
      await attributes.open();
      assert.dSelect(attributes).hasSelectedOption("placeholder");
      assert
        .dSelect(attributes)
        .hasDisabledOption(
          "placeholder",
          "an always-shown attribute can't be removed"
        );

      await attributes.select("required");
      assert
        .dom(".form-kit__control-toggle")
        .exists("picking an attribute shows its input");

      await attributes.select("description");
      assert
        .dom("[name$='description']")
        .doesNotExist("removing an attribute hides its input");
      assert.strictEqual(
        formApi.get("form_fields.values.0.description"),
        "",
        "and resets its value"
      );
    });
  }
);
