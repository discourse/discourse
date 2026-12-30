import { module, test } from "qunit";
import { normalizeCodeEditorValue } from "discourse/plugins/discourse-workflows/admin/components/workflows/configurators/code-control";
import {
  collectionAddLabel,
  emptyCollectionItem,
  fieldControl,
  fieldDisplayState,
  fieldFormat,
  fieldSupportsExpression,
  fieldValue,
  fieldVisible,
  getPropertySchema,
  i18nPrefix,
  i18nScope,
  isEmptyExpression,
  localeKeyPart,
  normalizeOptions,
  propertyDescription,
  propertyDynamicValueHint,
  propertyLabel,
  propertyOptionLabel,
  propertyPlaceholder,
  propertySelectNoneKey,
  pruneModeHiddenFields,
  wholeExpressionBody,
} from "discourse/plugins/discourse-workflows/admin/lib/workflows/property-engine";

module("Unit | Utility | workflows property engine", function () {
  const ifNodeType = {
    identifier: "condition:if",
    ui: { i18n_scope: "if" },
  };
  const dataTableNodeType = {
    identifier: "action:data_table",
    ui: { i18n_scope: "data_table_node" },
  };

  test("pruneModeHiddenFields drops fields hidden by the current mode only", function (assert) {
    const schema = {
      resume: { type: "options" },
      wait_amount: { display_options: { show: { resume: ["time_interval"] } } },
      webhook_suffix: { display_options: { show: { resume: ["webhook"] } } },
      channel_name: { ui: { hidden: true } },
      notes: {},
    };
    const configuration = {
      resume: "time_interval",
      wait_amount: 2,
      webhook_suffix: "abc",
      channel_name: "Staff",
      notes: "",
      alwaysOutputData: false,
    };

    assert.deepEqual(pruneModeHiddenFields(schema, configuration), {
      resume: "time_interval",
      wait_amount: 2,
      channel_name: "Staff",
      notes: "",
      alwaysOutputData: false,
    });
    assert.deepEqual(
      pruneModeHiddenFields(schema, {
        ...configuration,
        resume: "={{ $json.mode }}",
      }),
      { ...configuration, resume: "={{ $json.mode }}" }
    );
  });

  test("derives the translation scope from the node identifier", function (assert) {
    assert.strictEqual(i18nScope("action:topic"), "topic");
    assert.strictEqual(i18nScope(dataTableNodeType), "data_table_node");
  });

  test("drops fields hidden by the selected option's metadata only when the selection is fixed", function (assert) {
    const schema = {
      option_id: { type: "integer" },
      detail: {
        display_options: {
          hide: {
            option_id: [
              {
                condition: {
                  metadata_flag: { collection: "options", flag: "hide_detail" },
                },
              },
            ],
          },
        },
      },
    };
    const metadata = { options: [{ id: 2, hide_detail: true }] };
    const configuration = { option_id: "2", detail: "Details" };
    const dynamicConfiguration = {
      ...configuration,
      option_id: "={{ $json.option_id }}",
    };

    assert.deepEqual(
      pruneModeHiddenFields(schema, configuration, metadata),
      { option_id: "2" },
      "a fixed selection drops the hidden value"
    );
    assert.deepEqual(
      pruneModeHiddenFields(schema, dynamicConfiguration, metadata),
      dynamicConfiguration,
      "an expression keeps the value available"
    );
  });

  test("resolves translated labels, descriptions, and placeholders", function (assert) {
    assert.strictEqual(propertyLabel("action:topic", "title"), "Title");
    assert.strictEqual(propertyLabel(ifNodeType, "combinator"), "Match mode");
    assert.strictEqual(
      propertyLabel("condition:filter", "combinator"),
      "Match mode"
    );
    assert.strictEqual(
      propertyLabel("trigger:schedule", "minutesInterval"),
      "Minutes between triggers"
    );
    assert.strictEqual(propertyLabel("header_auth", "name"), "Header name");
    assert.strictEqual(propertyLabel("header_auth", "value"), "Header value");
    assert.strictEqual(
      propertyDescription("action:topic", "raw"),
      "Raw content for the first post"
    );
    assert.strictEqual(
      propertyDescription("action:code", "code"),
      "Access the previous step's output via $json. Return an object to pass data to the next step."
    );
    assert.strictEqual(
      propertyDescription("trigger:schedule", "minutesInterval"),
      "Must be in range 1-59"
    );
    assert.strictEqual(
      propertyDescription("action:badge", "reason", {
        ui: { description_key: "admin.badges.reason_help" },
      }),
      "A link to a post or topic",
      "uses the field's configured translation key"
    );
    assert.strictEqual(
      propertyPlaceholder("trigger:webhook", "path"),
      "my-webhook"
    );
  });

  test("falls back to the shared property_engine.fields scope", function (assert) {
    assert.strictEqual(
      propertyLabel("trigger:topic_created", "category_ids"),
      "Categories"
    );
    assert.strictEqual(
      propertyDescription("trigger:topic_created", "category_ids"),
      "Only trigger for topics in these categories. Leave empty to match all categories."
    );
    assert.strictEqual(
      propertyPlaceholder("trigger:topic_closed", "category_ids"),
      "All categories"
    );
    assert.strictEqual(
      propertyLabel("trigger:topic_tag_changed", "include_subcategories"),
      "Include subcategories"
    );
    assert.strictEqual(
      propertyLabel("trigger:post_created", "topic_ids"),
      "Topics"
    );
    assert.strictEqual(
      propertyLabel("trigger:user_updated", "group_ids"),
      "Groups"
    );
    assert.strictEqual(
      propertyDescription("trigger:user_seen", "group_ids"),
      "Only trigger for users in at least one of these groups"
    );
    assert.strictEqual(
      propertyPlaceholder("trigger:user_updated", "group_ids"),
      "All groups"
    );
    assert.strictEqual(
      propertySelectNoneKey("trigger:user_added_to_group", "group_id"),
      "discourse_workflows.property_engine.fields.group_id_placeholder"
    );
    assert.strictEqual(
      propertyLabel("trigger:reviewable_created", "reviewable_types"),
      "Reviewable types"
    );
    assert.strictEqual(
      propertyDescription("trigger:reviewable_created", "reviewable_types"),
      "Only trigger for these reviewable types"
    );
    assert.strictEqual(
      propertyPlaceholder("trigger:reviewable_approved", "reviewable_types"),
      "All types"
    );

    // node-scoped keys win over the shared scope
    assert.strictEqual(
      propertyLabel("trigger:post_moved", "category_ids"),
      "Destination categories"
    );
    assert.strictEqual(
      propertyDescription("trigger:stale_topic", "category_ids"),
      "Only consider topics in these categories. Leave empty to match all categories."
    );
    assert.strictEqual(
      propertyDescription("trigger:post_button", "group_ids"),
      "Only members of at least one of these groups can see and use the button"
    );
  });

  test("resolves dynamic value hints for expression fields", function (assert) {
    assert.strictEqual(
      propertyDynamicValueHint("action:topic", "category_id", {
        type: "integer",
        ui: { control: "category" },
      }),
      "Must resolve to a category ID."
    );
    assert.strictEqual(
      propertyDynamicValueHint("action:badge", "badge_id", {
        type: "integer",
        ui: { control: "combo_box", dynamic_value: "badge_id" },
      }),
      "Must resolve to a badge ID."
    );
    assert.strictEqual(
      propertyDynamicValueHint("action:group", "actor_username", {
        type: "string",
        ui: { control: "user" },
      }),
      "Must resolve to a username."
    );
    assert.strictEqual(
      propertyDynamicValueHint("action:group", "actor_username", {
        type: "string",
        ui: { control: "actor" },
      }),
      "Must resolve to a username."
    );
  });

  test("supports plugin translation roots", function (assert) {
    const nodeDefinition = {
      identifier: "action:ai_agent",
      ui: {
        i18n_prefix: "discourse_ai.discourse_workflows",
      },
    };

    assert.strictEqual(
      i18nPrefix(nodeDefinition),
      "discourse_ai.discourse_workflows"
    );
    assert.strictEqual(propertyLabel(nodeDefinition, "agent_id"), "Agent");
    assert.strictEqual(
      propertySelectNoneKey(nodeDefinition, "agent_id"),
      "discourse_ai.discourse_workflows.ai_agent.select_agent"
    );
  });

  test("gets property schema from the saved node type version", function (assert) {
    const nodeTypes = [
      {
        identifier: "action:versioned",
        latest: {
          properties: {
            new_field: { type: "string" },
          },
        },
        versions: {
          "1.0": {
            properties: {
              old_field: { type: "string" },
            },
          },
          "2.0": {
            properties: {
              new_field: { type: "string" },
            },
          },
        },
      },
    ];

    assert.deepEqual(getPropertySchema(nodeTypes, "action:versioned", "1.0"), {
      old_field: { type: "string" },
    });
    assert.deepEqual(getPropertySchema(nodeTypes, "action:versioned"), {
      new_field: { type: "string" },
    });
  });

  test("normalizes options and option labels", function (assert) {
    const options = normalizeOptions(["GET", { value: "deny" }]);

    assert.deepEqual(options, [{ value: "GET" }, { value: "deny" }]);
    assert.strictEqual(
      propertyOptionLabel("flow:wait", "resume", {
        value: "webhook",
      }),
      "On webhook call"
    );
    assert.strictEqual(
      propertyOptionLabel("action:http_request", "method", { value: "GET" }),
      "GET"
    );
    assert.strictEqual(
      propertyOptionLabel(ifNodeType, "combinator", { value: "and" }),
      "All conditions must pass"
    );
    assert.strictEqual(
      propertyOptionLabel("condition:filter", "combinator", { value: "or" }),
      "Any condition can pass"
    );
    assert.strictEqual(
      propertyOptionLabel(dataTableNodeType, "operation", {
        value: "insert",
      }),
      "Insert"
    );
    assert.strictEqual(
      propertyOptionLabel("action:code", "mode", {
        value: "runOnceForEachItem",
      }),
      "Run once for each item"
    );
    assert.strictEqual(
      propertyOptionLabel("trigger:schedule", "field", {
        value: "cronExpression",
      }),
      "Custom (Cron)"
    );
    assert.strictEqual(
      propertyOptionLabel("trigger:form", "field_type", {
        value: "hiddenField",
      }),
      "Hidden field"
    );
    assert.strictEqual(
      propertyOptionLabel("trigger:post_edited", "trust_levels", {
        value: "0",
        label_key: "trust_levels.names.newuser",
      }),
      "new user"
    );
  });

  test("normalizes camelCase values for locale key lookup", function (assert) {
    assert.strictEqual(localeKeyPart("fooBarBaz"), "foo_bar_baz");
    assert.strictEqual(localeKeyPart("cronExpression"), "cron_expression");
    assert.strictEqual(
      localeKeyPart("runOnceForAllItems"),
      "run_once_for_all_items"
    );
  });

  test("uses defaults and sensible fallbacks for field values", function (assert) {
    assert.strictEqual(fieldValue({ type: "string", default: "GET" }), "GET");
    assert.false(fieldValue({ type: "boolean" }));
    assert.deepEqual(fieldValue({ type: "collection" }), {});
    assert.deepEqual(fieldValue({ type: "fixed_collection" }), {});
    assert.deepEqual(fieldValue({ type: "assignment_collection" }), {
      assignments: [],
    });
    assert.strictEqual(fieldValue({ type: "string" }, "custom"), "custom");
  });

  test("builds empty collection items from item schema defaults", function (assert) {
    assert.deepEqual(
      emptyCollectionItem({
        key: { type: "string" },
        enabled: { type: "boolean", default: true },
      }),
      { key: "", enabled: true }
    );
  });

  test("respects UI control and expression hints", function (assert) {
    assert.strictEqual(
      fieldControl({ type: "string", ui: { control: "textarea" } }),
      "textarea"
    );
    assert.strictEqual(fieldControl({ type: "icon" }), "icon");
    assert.strictEqual(fieldControl({ type: "emoji" }), "emoji");
    assert.strictEqual(
      fieldControl({ type: "multi_options" }),
      "multi_combo_box"
    );
    assert.strictEqual(fieldControl({ type: "collection" }), "collection");
    assert.strictEqual(
      fieldControl({ type: "fixed_collection" }),
      "fixed_collection"
    );
    assert.strictEqual(
      fieldControl({ type: "assignment_collection" }),
      "assignment_collection"
    );
    assert.strictEqual(fieldControl({ type: "fixedCollection" }), "input");
    assert.strictEqual(fieldFormat({ type: "string" }), "full");
    assert.strictEqual(
      fieldFormat({ type: "string", ui: { format: "small" } }),
      "small"
    );
    assert.true(fieldSupportsExpression({ type: "integer" }));
    assert.true(fieldSupportsExpression({ type: "icon" }));
    assert.true(fieldSupportsExpression({ type: "emoji" }));
    assert.false(fieldSupportsExpression({ type: "multi_options" }));
    assert.false(
      fieldSupportsExpression({ type: "string", no_data_expression: true })
    );
    assert.true(
      fieldSupportsExpression({ type: "options", ui: { expression: true } })
    );
    assert.false(fieldSupportsExpression({ type: "boolean" }));
    assert.true(
      fieldSupportsExpression({ type: "boolean", ui: { expression: true } })
    );
  });

  test("multi_options defaults to an empty array", function (assert) {
    assert.deepEqual(fieldValue({ type: "multi_options" }), []);
    assert.deepEqual(
      fieldValue({ type: "multi_options", default: [1, 2] }),
      [1, 2]
    );
  });

  test("evaluates simple visibility rules against the current configuration", function (assert) {
    const schema = {
      type: "string",
      display_options: {
        show: {
          method: ["POST", "PUT"],
        },
      },
    };

    assert.true(fieldVisible(schema, { method: "POST" }));
    assert.false(fieldVisible(schema, { method: "GET" }));
    assert.false(fieldVisible({ type: "string", ui: { hidden: true } }, {}));
  });

  test("supports the exists condition for empty checks", function (assert) {
    const schema = {
      type: "notice",
      display_options: { hide: { columns: [{ condition: { exists: true } }] } },
    };

    assert.true(fieldVisible(schema, {}));
    assert.true(fieldVisible(schema, { columns: null }));
    assert.true(fieldVisible(schema, { columns: [] }));
    assert.true(fieldVisible(schema, { columns: "" }));
    assert.false(fieldVisible(schema, { columns: [{ header: "A" }] }));
    assert.false(fieldVisible(schema, { columns: "value" }));

    const presentSchema = {
      display_options: { show: { columns: [{ condition: { exists: true } }] } },
    };
    assert.false(fieldVisible(presentSchema, {}));
    assert.true(fieldVisible(presentSchema, { columns: [{ header: "A" }] }));
  });

  test("supports the not condition", function (assert) {
    const schema = {
      display_options: {
        show: { operation: [{ condition: { not: "delete" } }] },
      },
    };
    assert.true(fieldVisible(schema, { operation: "insert" }));
    assert.true(fieldVisible(schema, {}));
    assert.false(fieldVisible(schema, { operation: "delete" }));
  });

  test("display_options.hide hides a field when its rules match", function (assert) {
    const schema = { display_options: { hide: { method: ["GET", "HEAD"] } } };
    assert.false(fieldVisible(schema, { method: "GET" }));
    assert.true(fieldVisible(schema, { method: "POST" }));

    const combined = {
      display_options: {
        show: { method: ["POST", "PUT", "PATCH"] },
        hide: { content_type: "raw" },
      },
    };
    assert.true(
      fieldVisible(combined, { method: "POST", content_type: "json" })
    );
    assert.false(
      fieldVisible(combined, { method: "GET", content_type: "json" })
    );
    assert.false(
      fieldVisible(combined, { method: "POST", content_type: "raw" })
    );
  });

  test("tests membership when the anchor is a multi-select", function (assert) {
    const shown = { display_options: { show: { extensions: ["stats"] } } };

    assert.true(fieldVisible(shown, { extensions: ["stats", "ips"] }));
    assert.true(fieldVisible(shown, { extensions: ["stats"] }));
    assert.false(fieldVisible(shown, { extensions: ["ips"] }));
    assert.false(fieldVisible(shown, { extensions: [] }));
    assert.strictEqual(
      fieldDisplayState(shown, { extensions: "={{ $json.extensions }}" }),
      "indeterminate",
      "an expression anchor stays indeterminate for multi-selects too"
    );
  });

  test("treats an expression anchor as indeterminate rather than a failed rule", function (assert) {
    const expression = "={{ $json.op }}";
    const state = fieldDisplayState;

    const shown = {
      display_options: { show: { operation: ["add", "remove"] } },
    };
    assert.strictEqual(state(shown, { operation: "add" }), "visible");
    assert.strictEqual(state(shown, { operation: "get" }), "hidden");
    assert.strictEqual(
      state(shown, { operation: expression }),
      "indeterminate"
    );
    assert.true(
      fieldVisible(shown, { operation: expression }),
      "an indeterminate field is still rendered"
    );

    const hidden = { display_options: { hide: { operation: ["get"] } } };
    assert.strictEqual(
      state(hidden, { operation: expression }),
      "indeterminate",
      "an expression anchor does not trigger a hide rule either"
    );

    const twoRules = {
      display_options: { show: { operation: ["add"], source: ["csv"] } },
    };
    assert.strictEqual(
      state(twoRules, { operation: expression, source: "json" }),
      "hidden",
      "a rule that definitely fails settles the field despite the expression"
    );
    assert.strictEqual(
      state(twoRules, { operation: expression, source: "csv" }),
      "indeterminate"
    );

    assert.strictEqual(
      state({ ...shown, ui: { hidden: true } }, { operation: expression }),
      "hidden",
      "ui.hidden is not a rule and stays definite"
    );
  });

  test("reuses field-specific add labels before falling back to a generic one", function (assert) {
    assert.strictEqual(
      collectionAddLabel("action:http_request", "headers"),
      "Add header"
    );
    assert.strictEqual(
      collectionAddLabel("action:http_request", "query_params"),
      "Add parameter"
    );
    assert.strictEqual(
      collectionAddLabel("action:topic", "attachments"),
      "Add item"
    );
  });

  test("lets ui.singular_name override the derived singular", function (assert) {
    assert.strictEqual(
      collectionAddLabel("action:http_request", "attachments", {
        ui: { singular_name: "header" },
      }),
      "Add header"
    );
    assert.strictEqual(
      collectionAddLabel("action:http_request", "attachments"),
      "Add item"
    );
  });

  test("normalizes object values for JSON code controls", function (assert) {
    assert.strictEqual(
      normalizeCodeEditorValue({ "x-broccoli": { enabled: true } }, "json"),
      '{\n  "x-broccoli": {\n    "enabled": true\n  }\n}'
    );
    assert.strictEqual(
      normalizeCodeEditorValue(["alpha", "beta"], "json"),
      '[\n  "alpha",\n  "beta"\n]'
    );
    assert.strictEqual(normalizeCodeEditorValue("plain", "json"), "plain");
  });

  test("wholeExpressionBody", function (assert) {
    [
      ["={{ $json.id }}", "$json.id"],
      ["={{ { val: 'x' } }}", "{ val: 'x' }"],
      ["={{ {a: {b: 1} } }}", "{a: {b: 1} }"],
      ["={{ `${x}` }}", "`${x}`"],
      ["={{ (() => { return 1 })() }}", "(() => { return 1 })()"],
      ["= {{ a }} ", "a"],
      ["={{ a }} x {{ b }}", null],
      ["=a {{ b }} c {{ d }}", null],
      ["={{ a", null],
      ["={{  }}", null],
      ["{{ a }}", null],
      [42, null],
    ].forEach(([input, expected]) => {
      assert.strictEqual(wholeExpressionBody(input), expected, String(input));
    });
  });

  test("isEmptyExpression", function (assert) {
    [
      ["=", true],
      ["=  ", true],
      ["={{ }}", true],
      ["={{   }}", true],
      ["= {{ }} ", true],
      ["={{ x }}", false],
      ["={{ }}{{ x }}", false],
      ["", false],
      [null, false],
      [false, false],
    ].forEach(([input, expected]) => {
      assert.strictEqual(isEmptyExpression(input), expected, String(input));
    });
  });
});
