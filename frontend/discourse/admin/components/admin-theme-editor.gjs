import Component from "@glimmer/component";
import { cached, tracked } from "@glimmer/tracking";
import { untrack } from "@glimmer/validator";
import { concat } from "@ember/helper";
import { action } from "@ember/object";
import { LinkTo } from "@ember/routing";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import CodeEditor from "discourse/components/code-editor";
import { isDocumentRTL } from "discourse/lib/text-direction";
import DButton from "discourse/ui-kit/d-button";
import DHorizontalOverflowNav from "discourse/ui-kit/d-horizontal-overflow-nav";
import DToggleSwitch from "discourse/ui-kit/d-toggle-switch";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

const JS_DEFAULT_VALUE = `import { apiInitializer } from "discourse/lib/api";

export default apiInitializer((api) => {
  // Your code here
});
`;

const ADVANCED_TARGETS = ["desktop", "mobile"];

const ADVANCED_FIELDS = [
  "embedded_scss",
  "embedded_header",
  "color_definitions",
  "body_tag",
];

const COLOR_VARS_REGEX =
  /\$(primary|secondary|tertiary|quaternary|header_background|header_primary|highlight|danger|success|love)(\s|;|-(low|medium|high))/g;

export default class AdminThemeEditor extends Component {
  @service router;

  @tracked showAdvanced;

  // Field values change in place, so edits bump this to rerender.
  #revision = tracked(0);

  // Fresh for each field that opens.
  @cached
  get openField() {
    void this.args.theme;
    void this.args.currentTargetName;
    void this.args.fieldName;
    return { edited: false };
  }

  get activeSection() {
    const { currentTargetName, fieldName, theme } = this.args;
    void this.#revision.value;
    // A save replaces the fields; rerendering then would overwrite newer typing.
    const themeValue = untrack(() =>
      theme.getField(currentTargetName, fieldName)
    );
    // Offer the starter code as an empty JS field opens, not once the user empties it.
    if (!themeValue && fieldName === "js" && !this.openField.edited) {
      return JS_DEFAULT_VALUE;
    }
    return themeValue;
  }

  /**
   * Lines using a theme color variable directly, which the color scheme
   * cannot override. `color_definitions` is where they are meant to be
   * declared, so it is exempt.
   */
  @cached
  get colorVariableWarnings() {
    if (
      this.activeSectionMode !== "scss" ||
      this.args.fieldName?.startsWith("color_definitions")
    ) {
      return [];
    }

    return (this.activeSection || "")
      .split("\n")
      .map((line, index) =>
        line.match(COLOR_VARS_REGEX)
          ? {
              line: index + 1,
              message: i18n("admin.customize.theme.scss_warning_inline"),
            }
          : null
      )
      .filter(Boolean);
  }

  get warning() {
    return this.colorVariableWarnings.length
      ? i18n("admin.customize.theme.scss_color_variables_warning")
      : null;
  }

  get visibleTargets() {
    return this.args.theme.targets.filter((target) => {
      if (target.edited) {
        return true;
      }
      if (!this.showAdvanced && ADVANCED_TARGETS.includes(target.name)) {
        return false;
      }
      return true;
    });
  }

  get visibleFields() {
    let fields = this.args.theme.fields[this.args.currentTargetName];
    if (!this.showAdvanced) {
      fields = fields.filter(
        (field) => field.edited || !ADVANCED_FIELDS.includes(field.name)
      );
    }
    return fields;
  }

  get currentField() {
    return this.args.theme.fields[this.args.currentTargetName].find(
      (field) => field.name === this.args.fieldName
    );
  }

  get activeSectionMode() {
    const { fieldName } = this.args;
    if (fieldName === "color_definitions") {
      return "scss";
    }
    if (fieldName === "js") {
      return "javascript";
    }
    return fieldName && fieldName.includes("scss") ? "scss" : "html";
  }

  get placeholder() {
    if (this.args.fieldName === "color_definitions") {
      const example =
        ":root {\n" +
        "  --mytheme-tertiary-or-highlight: #{dark-light-choose($tertiary, $highlight)};\n" +
        "}";

      return trustHTML(
        i18n("admin.customize.theme.color_definitions.placeholder", {
          example: isDocumentRTL()
            ? `<div dir="ltr">${example}</div>`
            : example,
        })
      );
    }
    return "";
  }

  get maximizeIcon() {
    return this.args.maximized ? "discourse-compress" : "discourse-expand";
  }

  get maximizeTitle() {
    return this.args.maximized
      ? "admin.customize.theme.minimize_editor"
      : "admin.customize.theme.maximize_editor";
  }

  get error() {
    return this.args.theme.getError(
      this.args.currentTargetName,
      this.args.fieldName
    );
  }

  @action
  setActiveSection(value) {
    if (this.args.fieldName === "js" && value === JS_DEFAULT_VALUE) {
      value = "";
    }
    this.args.theme.setField(
      this.args.currentTargetName,
      this.args.fieldName,
      value
    );
    this.openField.edited = true;
    this.#revision.value++;
  }

  @action
  toggleMaximize() {
    this.args.setMaximized?.(!this.args.maximized);
  }

  @action
  toggleShowAdvanced() {
    this.showAdvanced = !this.showAdvanced;
    if (
      !this.visibleTargets.some(
        (t) => t.name === this.args.currentTargetName
      ) ||
      !this.visibleFields.some((f) => f.name === this.args.fieldName)
    ) {
      this.router.replaceWith(
        this.args.editRouteName,
        this.args.theme.id,
        this.visibleTargets[0].name,
        this.visibleFields[0].name
      );
    }
  }

  <template>
    <div ...attributes>
      <div class="editor-information">
        <div class="editor-information__title">
          <DButton
            class="btn-default btn-small editor-back-button"
            @action={{@goBack}}
            @icon="chevron-left"
            @title="go_back"
          />

          <span class="editor-theme-name-wrapper">
            {{i18n "admin.customize.theme.edit_css_html"}}
            <LinkTo
              class="editor-theme-name"
              @model={{@theme.id}}
              @replace={{true}}
              @route={{@showRouteName}}
            >
              {{@theme.name}}
            </LinkTo>
          </span>
        </div>

        <div class="editor-information__admin-actions">
          <DToggleSwitch
            @label="admin.customize.theme.show_advanced"
            @state={{this.showAdvanced}}
            {{on "click" this.toggleShowAdvanced}}
          />

          <DButton
            class="btn-transparent theme-editor-maximize"
            @action={{this.toggleMaximize}}
            @icon={{this.maximizeIcon}}
            @title={{this.maximizeTitle}}
          />
        </div>
      </div>

      {{#if (gt this.visibleTargets.length 1)}}
        <div class="edit-main-nav admin-controls">
          <DHorizontalOverflowNav @className="target">
            {{#each this.visibleTargets as |target|}}
              <li>
                <LinkTo
                  class={{if target.edited "edited" "blank"}}
                  title={{this.field.title}}
                  @models={{array @theme.id target.name @fieldName}}
                  @replace={{true}}
                  @route={{@editRouteName}}
                >
                  {{#if target.error}}{{dIcon "triangle-exclamation"}}{{/if}}
                  {{#if target.icon}}{{dIcon target.icon}}{{/if}}
                  {{i18n (concat "admin.customize.theme." target.name)}}
                </LinkTo>
              </li>
            {{/each}}
          </DHorizontalOverflowNav>
        </div>
      {{/if}}

      <div class="admin-controls">
        <DHorizontalOverflowNav @className="fields">
          {{#each this.visibleFields as |field|}}
            <li>
              <LinkTo
                class={{if field.edited "edited" "blank"}}
                title={{field.title}}
                @models={{array @theme.id @currentTargetName field.name}}
                @replace={{true}}
                @route={{@editRouteName}}
              >
                {{#if field.error}}{{dIcon "triangle-exclamation"}}{{/if}}
                {{#if field.icon}}{{dIcon field.icon}}{{/if}}
                {{field.translatedName}}
              </LinkTo>
            </li>
          {{/each}}
        </DHorizontalOverflowNav>
      </div>

      {{#if this.error}}
        <pre class="field-error">{{this.error}}</pre>
      {{/if}}

      {{#if this.warning}}
        <pre class="field-warning">{{trustHTML this.warning}}</pre>
      {{/if}}

      <div class="field-info">
        {{this.currentField.title}}
      </div>

      <CodeEditor
        @autofocus={{true}}
        @language={{this.activeSectionMode}}
        @lineWarnings={{this.colorVariableWarnings}}
        @onChange={{this.setActiveSection}}
        @onSave={{@save}}
        @placeholder={{this.placeholder}}
        @value={{this.activeSection}}
      />
    </div>
  </template>
}
