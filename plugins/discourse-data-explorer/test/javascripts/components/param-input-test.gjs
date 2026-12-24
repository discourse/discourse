/* eslint-disable qunit/no-conditional-assertions */
import { fillIn, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import formKit from "discourse/tests/helpers/form-kit-helper";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import { NO_VALUE_OPTION } from "discourse/ui-kit/d-native-select";
import ParamInputForm, {
  ERRORS,
} from "discourse/plugins/discourse-data-explorer/discourse/components/param-input-form";

const InputTestCases = [
  {
    type: "string",
    default: "foo",
    initial: "bar",
    tests: [
      { input: "", data_null: "", error: ERRORS.REQUIRED },
      { input: " ", data_null: " ", error: ERRORS.REQUIRED },
      { input: "str", data: "str" },
    ],
  },
  {
    type: "int",
    default: "123",
    initial: "456",
    tests: [
      { input: "", data_null: "", error: ERRORS.REQUIRED },
      { input: "1234", data: "1234" },
      { input: "0", data: "0" },
      { input: "-2147483648", data: "-2147483648" },
      { input: "2147483649", error: ERRORS.OVERFLOW_HIGH },
      { input: "-2147483649", error: ERRORS.OVERFLOW_LOW },
    ],
  },
  {
    type: "bigint",
    default: "123",
    initial: "456",
    tests: [
      { input: "", data_null: undefined, error: ERRORS.REQUIRED },
      { input: "123", data: "123" },
      { input: "0", data: "0" },
      { input: "-2147483649", data: "-2147483649" },
      { input: "2147483649", data: "2147483649" },
      { input: "abcd", error: ERRORS.NOT_A_NUMBER },
      { input: "114.514", error: ERRORS.NOT_AN_INTEGER },
    ],
  },
  {
    type: "category_id",
    default: "4",
    initial: "3",
    tests: [
      {
        input: null,
        data_null: "",
        error: ERRORS.REQUIRED,
      },
      {
        input: async () => {
          const categoryChooser = selectKit(".category-chooser");

          await categoryChooser.expand();
          await categoryChooser.selectRowByValue(2);
        },
        data: "2",
      },
    ],
  },
  {
    type: "group_id",
    default: "trust_level_1",
    initial: "trust_level_3",
    tests: [
      {
        input: null,
        data_null: undefined,
        error: ERRORS.REQUIRED,
      },
      {
        input: async () => {
          const groupChooser = selectKit(".group-chooser");
          await groupChooser.expand();
          await groupChooser.selectRowByValue("trust_level_2");
        },
        data: "trust_level_2",
      },
    ],
  },
  {
    type: "group_list",
    default: "trust_level_1",
    initial: "trust_level_3,trust_level_4",
    tests: [
      {
        input: null,
        data_null: "",
        error: ERRORS.REQUIRED,
      },
    ],
  },
  {
    type: "date",
    default: "2024-07-13",
    initial: "1970-01-01",
    tests: [
      {
        input: null,
        data_null: undefined,
        error: ERRORS.REQUIRED,
      },
      {
        input: "2038-01-20",
        data: "2038-01-20",
      },
    ],
  },
  {
    type: "time",
    default: "12:34",
    initial: "11:45",
    tests: [
      {
        input: null,
        data_null: undefined,
        error: ERRORS.REQUIRED,
      },
      {
        input: "03:14",
        data: "03:14",
      },
    ],
  },
  {
    type: "datetime",
    default: "2024-07-13 12:00",
    initial: "1970-01-01 00:00",
    tests: [
      {
        input: null,
        data_null: undefined,
        error: ERRORS.REQUIRED,
      },
      {
        input: "2038-01-19 03:15",
        data: "2038-01-19 03:15",
      },
    ],
  },
];

module("Component | ParamInput", function (hooks) {
  setupRenderingTest(hooks);

  for (const testcase of InputTestCases) {
    for (const config of [
      { default: testcase.default },
      { nullable: false, initial: testcase.initial },
      { nullable: false, default: testcase.default, initial: testcase.initial },
      { nullable: true },
    ]) {
      const testName = ["type"];
      if (config.nullable) {
        testName.push("nullable");
      }
      testName.push(testcase.type);
      if (config.initial) {
        testName.push("with initial value");
      }
      if (config.initial) {
        testName.push("with default");
      }

      test(testName.join(" "), async function (assert) {
        this.param_info = [
          {
            identifier: testcase.type,
            type: testcase.type,
            default: config.default ?? null,
            nullable: config.nullable,
          },
        ];
        this.initialValues = config.initial
          ? { [testcase.type]: config.initial }
          : {};
        this.onRegisterApi = ({ submit, allNormalized }) => {
          this.submit = submit;
          this.allNormalized = allNormalized;
        };

        await render(
          <template>
            <ParamInputForm
              @hasParams="true"
              @initialValues={{this.initialValues}}
              @onRegisterApi={{this.onRegisterApi}}
              @paramInfo={{this.param_info}}
            />
          </template>
        );

        await this.allNormalized;

        if (config.initial || config.default) {
          const data = await this.submit();
          const val = config.initial || config.default;
          assert.strictEqual(
            data[testcase.type],
            val,
            `has initial/default value "${val}"`
          );
        }

        for (const t of testcase.tests) {
          if (t.input == null && (config.initial || config.default)) {
            continue;
          }
          await formKit().reset();
          if (t.input != null) {
            if (typeof t.input === "function") {
              await t.input();
            } else {
              await fillIn(`[name="${testcase.type}"]`, t.input);
            }
          }

          if (config.nullable && "data_null" in t) {
            const data = await this.submit();
            assert.strictEqual(
              data[testcase.type],
              t.data_null,
              `should have null data`
            );
          } else if (t.error) {
            await formKit().submit();
            assert.form().field(testcase.type).hasError(t.error);
          } else {
            const data = await this.submit();
            assert.strictEqual(
              data[testcase.type],
              t.data,
              `data should be "${t.data}"`
            );
          }
        }
      });
    }
  }

  test("empty form will reject submit", async function (assert) {
    this.param_info = [
      {
        identifier: "string",
        type: "string",
        default: null,
        nullable: false,
      },
    ];
    this.initialValues = {};
    this.onRegisterApi = ({ submit }) => {
      this.submit = submit;
    };

    await render(
      <template>
        <ParamInputForm
          @initialValues={{this.initialValues}}
          @onRegisterApi={{this.onRegisterApi}}
          @paramInfo={{this.param_info}}
        />
      </template>
    );

    assert.rejects(this.submit());

    // After successfully submitting the test once, edit and submit again.
    await fillIn(`[name="string"]`, "foo");
    await this.submit();
    await fillIn(`[name="string"]`, "");
    assert.rejects(this.submit());
  });

  test("async normalization", async function (assert) {
    this.param_info = [
      {
        identifier: "category_id",
        type: "category_id",
        default: "support",
        nullable: false,
      },
    ];
    this.initialValues = {};
    this.onRegisterApi = (paramInputApi) => {
      this.paramInputApi = paramInputApi;
    };

    await render(
      <template>
        <ParamInputForm
          @initialValues={{this.initialValues}}
          @onRegisterApi={{this.onRegisterApi}}
          @paramInfo={{this.param_info}}
        />
      </template>
    );

    await this.paramInputApi.allNormalized;

    this.paramInputApi.submit().then((res) => {
      assert.strictEqual(res.category_id, "1003");
    });
  });

  test("show error message when default value is invalid", async function (assert) {
    this.param_info = [
      {
        identifier: "group_id",
        type: "group_id",
        default: "invalid_group_name",
        nullable: false,
      },
    ];
    this.initialValues = {};
    this.onRegisterApi = () => {};

    await render(
      <template>
        <ParamInputForm
          @initialValues={{this.initialValues}}
          @onRegisterApi={{this.onRegisterApi}}
          @paramInfo={{this.param_info}}
        />
      </template>
    );

    assert
      .form()
      .field("group_id")
      .hasError(`${ERRORS.NO_SUCH_GROUP}: invalid_group_name`);
  });

  test("date initial values reject native-only formats", async function (assert) {
    this.param_info = [
      {
        identifier: "date",
        type: "date",
        default: null,
        nullable: false,
      },
    ];
    this.initialValues = {
      date: "01/19/2038",
    };
    this.onRegisterApi = ({ submit }) => {
      this.submit = submit;
    };

    await render(
      <template>
        <ParamInputForm
          @initialValues={{this.initialValues}}
          @onRegisterApi={{this.onRegisterApi}}
          @paramInfo={{this.param_info}}
        />
      </template>
    );

    assert.form().field("date").hasError(ERRORS.INVALID_DATE("01/19/2038"));
    await assert.rejects(this.submit());
  });

  test("date, time, datetime with initial value in other formats", async function (assert) {
    this.param_info = [
      {
        identifier: "date",
        type: "date",
        default: null,
        nullable: false,
      },
      {
        identifier: "time",
        type: "time",
        default: null,
        nullable: false,
      },
      {
        identifier: "datetime",
        type: "datetime",
        default: null,
        nullable: false,
      },
    ];
    this.initialValues = {
      date: "19 January 2038",
      time: "3:15 am",
      datetime: "19 January 2038 3:15 am",
    };
    this.onRegisterApi = ({ submit }) => {
      this.submit = submit;
    };

    await render(
      <template>
        <ParamInputForm
          @initialValues={{this.initialValues}}
          @onRegisterApi={{this.onRegisterApi}}
          @paramInfo={{this.param_info}}
        />
      </template>
    );

    this.submit().then((res) => {
      assert.deepEqual(res, {
        date: "2038-01-19",
        time: "03:15",
        datetime: "2038-01-19 03:15",
      });
    });
  });

  for (const newControls of [false, true]) {
    const mode = newControls ? "new controls" : "old controls";

    test(`a nullable boolean param picks yes, no or null, ${mode}`, async function (assert) {
      this.siteSettings.enable_new_select_controls = newControls;
      this.param_info = [
        {
          identifier: "flag",
          type: "boolean",
          default: null,
          nullable: true,
        },
      ];
      this.initialValues = {};
      this.onRegisterApi = ({ submit }) => {
        this.submit = submit;
      };

      await render(
        <template>
          <ParamInputForm
            @initialValues={{this.initialValues}}
            @onRegisterApi={{this.onRegisterApi}}
            @paramInfo={{this.param_info}}
          />
        </template>
      );

      if (newControls) {
        assert
          .dom("[data-name='flag'] .d-select")
          .hasAttribute("role", "combobox", "a static select is drawn");
        assert.dSelect("[data-name='flag'] .d-select").hasNoSearchField();
      }
      const offered = (await formKit().field("flag").options()).filter(
        (value) => value !== NO_VALUE_OPTION
      );
      assert.deepEqual(offered, ["Y", "N", "#null"], "yes, no and null");

      await formKit().field("flag").select("N");
      const data = await this.submit();
      assert.strictEqual(data.flag, "N", "the pick is submitted");
    });
  }

  test("with the new select controls, group and user params submit the picked names", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    pretender.get("/u/search/users", () =>
      response({
        users: [
          { username: "bob", name: "Bob", avatar_template: "/a/{size}" },
          { username: "alice", name: "Alice", avatar_template: "/a/{size}" },
        ],
      })
    );
    this.param_info = ["group_id", "group_list", "user_id", "user_list"].map(
      (type) => ({ identifier: type, type, default: null, nullable: false })
    );
    this.initialValues = {};
    this.onRegisterApi = ({ submit }) => {
      this.submit = submit;
    };

    await render(
      <template>
        <ParamInputForm
          @initialValues={{this.initialValues}}
          @onRegisterApi={{this.onRegisterApi}}
          @paramInfo={{this.param_info}}
        />
      </template>
    );
    const picker = (name) => dSelect(`[data-name='${name}'] .d-select`);

    await picker("group_id").selectByName("Trust Level 2");
    const groups = picker("group_list");
    await groups.selectByName("Trust Level 2");
    await groups.selectByName("Trust Level 3");
    await groups.close();
    const user = picker("user_id");
    await user.search("bo");
    await user.selectByName("bob");
    const users = picker("user_list");
    await users.search("a");
    await users.selectByName("alice");
    await users.search("b");
    await users.selectByName("bob");
    await users.close();

    const data = await this.submit();
    assert.strictEqual(data.group_id, "trust_level_2");
    assert.strictEqual(data.group_list, "trust_level_2,trust_level_3");
    assert.strictEqual(data.user_id, "bob");
    assert.strictEqual(data.user_list, "alice,bob");
  });
});
