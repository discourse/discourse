import DiscourseRecommended from "@discourse/lint-configs/eslint";

// Admin modules that initial-load code already imports statically, so further
// imports of them add nothing to the initial load.
const INITIAL_LOAD_ADMIN_MODULES = [
  // reviewable/item, reviewable/user: staff scrub a rejected user.
  "components/modal/scrub-rejected-user",
  // reviewable/ip-lookup: the accounts that share an IP.
  "components/ip-lookup-accounts-table",
  "models/admin-user",
  // admin-onboarding/banner: saves site settings.
  "models/site-setting",
  // design-wizard: fonts and color schemes.
  "lib/constants",
  "lib/color-scheme-manager",
  // plugin-api: plugins register dashboard sections and report renderers at boot.
  "lib/admin-dashboard-sections",
  "lib/admin-report-related-items",
];

/** Any DSelect part's class, matched as a selector inside a string. */
const DSELECT_PART_CLASS = "/d-select__[a-z]/";

/** A lookup by the option role, matched as a selector inside a string. */
const OPTION_ROLE = "/\\[role=['\"]?option['\"]?\\]/";

/** A test module that reaches a DSelect through the helpers. */
const USES_DSELECT_HELPERS =
  'Program:has(ImportDeclaration[source.value=/d-select-helper$/], MemberExpression[property.name="dSelect"])';

export default [
  ...DiscourseRecommended,
  {
    rules: {
      "ember/template-no-capital-arguments": "off",
      "ember/template-require-button-type": "off",
    },
  },
  {
    ignores: [
      "plugins/**/lib/javascripts/locale",
      "plugins/blog/vendor/",
      "plugins/discourse-math/public",
      "public/",
      "vendor/",
      "**/node_modules/",
      "spec/",
      "frontend/discourse/dist/",
      "**/*.d.ts",
      "**/*.d.*.ts",
      "frontend/discourse-types/external-types",
      "frontend/discourse-types/dts-generator.{js,ts}",
      "tmp/",
    ],
  },
  {
    files: ["themes/**/*.{js,gjs,ts,gts}"],
    languageOptions: {
      globals: {
        settings: "readonly",
        themePrefix: "readonly",
      },
    },
  },
  {
    files: [
      "frontend/discourse/admin/models/**/*.{js,gjs}",
      "frontend/discourse/app/blocks/**/*.{js,gjs}",
      "frontend/discourse/app/lib/-internals/**/*.{js,gjs}",
      "frontend/discourse/app/lib/blocks/**/*.{js,gjs}",
      "frontend/discourse/app/models/**/*.{js,gjs}",
      "frontend/discourse/app/static/dev-tools/block-debug/**/*.{js,gjs}",
      "frontend/discourse/app/ui-kit/**/*.{js,gjs}",
      "frontend/discourse/float-kit/**/*.{js,gjs}",
      "frontend/discourse/pretty-text/**/*.{js,gjs}",
      "frontend/discourse/truth-helpers/**/*.{js,gjs}",
    ],
    ignores: [
      // Module loaders that `app.js` imports.
      "frontend/discourse/float-kit/compat-modules.js",
      "frontend/discourse/truth-helpers/compat-modules.js",

      // These files predate the rule. Remove each one once it is converted.
      "frontend/discourse/app/ui-kit/d-access-control-field.gjs",
      "frontend/discourse/app/ui-kit/d-access-control-permission-menu.gjs",
      "frontend/discourse/app/ui-kit/d-access-control.gjs",
      "frontend/discourse/app/ui-kit/d-access-control/-internals/grantee-chooser.gjs",
      "frontend/discourse/app/ui-kit/d-autocomplete-results.gjs",
      "frontend/discourse/app/ui-kit/d-calendar-date-time-input.gjs",
      "frontend/discourse/app/ui-kit/d-editor.gjs",
      "frontend/discourse/app/ui-kit/d-icon-grid-picker/content.gjs",
      "frontend/discourse/app/ui-kit/d-icon-grid-picker/index.gjs",
      "frontend/discourse/app/ui-kit/d-multi-select.gjs",
      "frontend/discourse/app/ui-kit/d-password-field.js",
      "frontend/discourse/app/ui-kit/d-relative-time-picker.gjs",
      "frontend/discourse/app/ui-kit/d-text-field.js",
      "frontend/discourse/app/ui-kit/d-textarea.gjs",
      "frontend/discourse/app/ui-kit/d-time-shortcut-picker.gjs",
      "frontend/discourse/app/ui-kit/modifiers/d-autocomplete.js",
      "frontend/discourse/app/ui-kit/modifiers/d-draggable.js",
    ],
    rules: {
      "no-restricted-syntax": [
        "error",
        {
          selector: "Program",
          message: "Write this module in TypeScript (.ts or .gts).",
        },
      ],
    },
  },
  {
    files: ["frontend/discourse/app/**/*.{js,gjs,ts,gts}"],
    rules: {
      "no-restricted-imports": [
        "error",
        {
          patterns: [
            {
              regex: `^discourse/admin/(?!(${INITIAL_LOAD_ADMIN_MODULES.join("|")})$)`,
              message:
                "A static import moves this admin module, and everything it imports, into the initial load. Use `loadAdminModule` (discourse/lib/load-admin-module) instead.",
            },
          ],
        },
      ],
    },
  },
  {
    files: [
      "frontend/discourse/tests/**/*.{js,gjs,ts,gts}",
      "plugins/*/test/**/*.{js,gjs,ts,gts}",
      "themes/*/test/**/*.{js,gjs,ts,gts}",
    ],
    ignores: [
      // The select's helpers map the markup, and the engine's own tests pin it.
      "frontend/discourse/tests/helpers/ui-kit/select/**",
      "frontend/discourse/tests/integration/ui-kit/select/d-select/**",
      "frontend/discourse/tests/integration/ui-kit/select/d-select-list/**",
      "frontend/discourse/tests/unit/ui-kit/select/**",
    ],
    rules: {
      "no-restricted-syntax": [
        "error",
        {
          selector: `Literal[value=${DSELECT_PART_CLASS}], TemplateElement[value.raw=${DSELECT_PART_CLASS}]`,
          message:
            "Reach DSelect parts through dSelect() and assert.dSelect() instead of their classes. The select guide's Testing section lists the helpers.",
        },
        {
          // Other components' tests read rows by their role for good reasons, so only tests that
          // use the DSelect helpers are held to them.
          selector: `${USES_DSELECT_HELPERS} :matches(Literal[value=${OPTION_ROLE}], TemplateElement[value.raw=${OPTION_ROLE}])`,
          message:
            "Reach DSelect rows through dSelect().optionElements(), optionElement() and the row checks instead of their role. The select guide's Testing section lists the helpers.",
        },
      ],
    },
  },
  {
    languageOptions: {
      parserOptions: {
        babelOptions: {
          configFile: false,
        },
      },
    },
  },
];
