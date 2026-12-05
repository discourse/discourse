/* eslint-disable ember/no-tracked-properties-from-args */
import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { fn } from "@ember/helper";
import { on } from "@ember/modifier";
import { action } from "@ember/object";
import didInsert from "@ember/render-modifiers/modifiers/did-insert";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import InstallThemeItem from "discourse/admin/components/install-theme-item";
import { COMPONENTS, THEMES } from "discourse/admin/models/theme";
import withEventValue from "discourse/helpers/with-event-value";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import discourseLater from "discourse/lib/later";
import ComboBox from "discourse/select-kit/components/combo-box";
import DButton from "discourse/ui-kit/d-button";
import DConditionalLoadingSection from "discourse/ui-kit/d-conditional-loading-section";
import DCopyButton from "discourse/ui-kit/d-copy-button";
import DInterpolatedTranslation from "discourse/ui-kit/d-interpolated-translation";
import DModal from "discourse/ui-kit/d-modal";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";

const MIN_NAME_LENGTH = 4;
const CREATE_TYPES = [
  { name: i18n("admin.customize.theme.theme"), value: THEMES },
  { name: i18n("admin.customize.theme.component"), value: COMPONENTS },
];

class TypeSelect extends Component {
  @service siteSettings;

  <template>
    <div class="label" id="install-theme-type-label">
      {{i18n "admin.customize.theme.create_type"}}
    </div>
    {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
    {{#if this.siteSettings.enable_new_select_controls}}
      <DSelect
        @ariaLabelledBy="install-theme-type-label"
        @clearMode="never"
        @onChange={{@onChange}}
        @options={{CREATE_TYPES}}
        @value={{@value}}
        @valueField="value"
        @variant="static"
      />
    {{else}}
      <ComboBox
        @content={{CREATE_TYPES}}
        @onChange={{@onChange}}
        @value={{@value}}
        @valueProperty="value"
      />
    {{/if}}
  </template>
}

export default class InstallThemeModal extends Component {
  @service store;

  @tracked selection = this.args.model.selection || "popular";
  @tracked uploadUrl = this.args.model.uploadUrl;
  @tracked selectedType = this.args.model.selectedType;
  @tracked advancedVisible = false;
  @tracked loading = false;
  @tracked localFile;
  @tracked publicKey;
  @tracked branch;
  @tracked duplicateRemoteThemeWarning;
  @tracked themeCannotBeInstalled;
  @tracked name;
  @tracked loadingTimePassed;
  @tracked popularThemes = [];

  recordType = this.args.model.recordType || "theme";
  keyGenUrl = this.args.model.keyGenUrl || "/admin/themes/generate_key_pair";
  importUrl = this.args.model.importUrl || "/admin/themes/import";

  constructor() {
    super(...arguments);
    this.#loadPopularThemes();
  }

  willDestroy() {
    super.willDestroy(...arguments);
    this.args.model.clearParams?.();
  }

  get showPublicKey() {
    return this.uploadUrl?.match?.(/^ssh:\/\/.+@.+$|.+@.+:.+$/);
  }

  get showGithubDeployKeyHelp() {
    return /^(?:ssh:\/\/)?git@github\.com[:/]/.test(this.uploadUrl?.trim());
  }

  get submitLabel() {
    if (this.themeCannotBeInstalled) {
      return "admin.customize.theme.create_placeholder";
    }

    return `admin.customize.theme.${this.create ? "create" : "install"}`;
  }

  get showStageButton() {
    return this.remote && this.showPublicKey && !this.themeCannotBeInstalled;
  }

  get component() {
    return this.selectedType === COMPONENTS;
  }

  get local() {
    return this.selection === "local";
  }

  get remote() {
    return this.selection === "remote";
  }

  get create() {
    return this.selection === "create";
  }

  get directRepoInstall() {
    return this.selection === "directRepoInstall";
  }

  get popular() {
    return this.selection === "popular";
  }

  get nameTooShort() {
    return !this.name || this.name.length < MIN_NAME_LENGTH;
  }

  get installDisabled() {
    return (
      this.loading ||
      (this.remote && !this.uploadUrl) ||
      (this.remote && this.showPublicKey && !this.publicKey) ||
      (this.local && !this.localFile) ||
      (this.create && this.nameTooShort)
    );
  }

  get placeholder() {
    if (this.component) {
      return i18n("admin.customize.theme.component_name");
    } else {
      return i18n("admin.customize.theme.theme_name");
    }
  }

  get themes() {
    return this.popularThemes
      .filter((popularTheme) => {
        if (this.args.model.showComponentsOnly) {
          return popularTheme.component;
        } else if (this.args.model.showThemesOnly) {
          return !popularTheme.component;
        }
        return true;
      })
      .map((popularTheme) => ({
        ...popularTheme,
        installed: this.args.model.installedThemes.some((installedTheme) =>
          this.themeHasSameUrl(installedTheme, popularTheme.remote_url)
        ),
      }));
  }

  get installingMessage() {
    if (this.loadingTimePassed > 10) {
      return i18n("admin.customize.theme.installing_message_long_time");
    }

    return i18n("admin.customize.theme.installing_message");
  }

  themeHasSameUrl(theme, url) {
    const themeUrl = theme.remote_theme?.remote_url;
    return (
      themeUrl &&
      url &&
      url.replace(/\.git$/, "") === themeUrl.replace(/\.git$/, "")
    );
  }

  @action
  async generatePublicKey() {
    try {
      const pair = await ajax(this.keyGenUrl, {
        type: "POST",
      });
      this.publicKey = pair.public_key;
    } catch (err) {
      popupAjaxError(err);
    }
  }

  @action
  toggleAdvanced() {
    this.advancedVisible = !this.advancedVisible;
  }

  @action
  uploadLocaleFile(event) {
    this.localFile = event.target.files[0];
  }

  @action
  updateSelectedType(type) {
    this.args.model.updateSelectedType(type);
    this.selectedType = type;
  }

  @action
  installThemeFromList(url) {
    this.uploadUrl = url;
    this.installTheme();
  }

  @action
  async installTheme() {
    return this.#installTheme();
  }

  @action
  async stageTheme() {
    return this.#installTheme({ placeholder: true });
  }

  async #loadPopularThemes() {
    try {
      const result = await ajax("/admin/config/customize/popular-themes.json");
      if (this.isDestroying) {
        return;
      }
      this.popularThemes = result.popular_themes;
    } catch (err) {
      popupAjaxError(err);
    }
  }

  async #installTheme({ placeholder = false } = {}) {
    if (this.create) {
      return this.#createTheme();
    }

    let options = {
      type: "POST",
    };

    if (this.local) {
      options.processData = false;
      options.contentType = false;
      options.data = new FormData();
      options.data.append("theme", this.localFile);
    }

    if (this.remote || this.popular || this.directRepoInstall) {
      const duplicate =
        this.args.model.content &&
        this.args.model.content.find((theme) =>
          this.themeHasSameUrl(theme, this.uploadUrl)
        );
      if (duplicate && !this.duplicateRemoteThemeWarning) {
        const warning = i18n("admin.customize.theme.duplicate_remote_theme", {
          name: duplicate.name,
        });
        this.duplicateRemoteThemeWarning = warning;
        return;
      }
      options.data = {
        remote: this.uploadUrl,
        branch: this.branch,
        public_key: this.publicKey,
        component: this.component,
      };

      if (placeholder) {
        options.data.placeholder = true;
      }
    }

    // User knows that theme cannot be installed, but they want to continue
    // to force install it.
    if (this.themeCannotBeInstalled) {
      options.data["force"] = true;
    }

    // Used by theme-creator
    if (this.args.model.userId) {
      options.data["user_id"] = this.args.model.userId;
    }

    try {
      this.loading = true;
      this.loadingTimePassed = 0;
      this.#backgroundLoading();
      const result = await ajax(this.importUrl, options);
      const theme = this.store.createRecord(this.recordType, result.theme);
      this.args.model.addTheme(theme);
      this.args.closeModal();
    } catch (err) {
      if (placeholder || !this.publicKey || this.themeCannotBeInstalled) {
        return popupAjaxError(err);
      }
      this.themeCannotBeInstalled = i18n("admin.customize.theme.force_install");
    } finally {
      this.loadingTimePassed = 0;
      this.loading = false;
    }
  }

  #backgroundLoading() {
    if (this.loading) {
      discourseLater(() => {
        if (this.isDestroying) {
          return;
        }

        this.loadingTimePassed += 1;
        this.#backgroundLoading();
      }, 1000);
    }
  }

  async #createTheme() {
    this.loading = true;
    const theme = this.store.createRecord(this.recordType);
    try {
      await theme.save({ name: this.name, component: this.component });
      this.args.model.addTheme(theme);
      this.args.closeModal();
    } catch (err) {
      popupAjaxError(err);
    } finally {
      this.loading = false;
    }
  }

  <template>
    <DModal
      class="admin-install-theme-modal --large"
      @bodyClass="install-theme"
      @closeModal={{@closeModal}}
      @title={{i18n "admin.customize.theme.install"}}
    >
      <:body>
        {{#unless this.directRepoInstall}}
          <div class="install-theme-items">
            <InstallThemeItem
              @label="admin.customize.theme.install_popular"
              @onChange={{fn (mut this.selection)}}
              @selection={{this.selection}}
              @value="popular"
            />
            <InstallThemeItem
              @label="admin.customize.theme.install_upload"
              @onChange={{fn (mut this.selection)}}
              @selection={{this.selection}}
              @value="local"
            />
            <InstallThemeItem
              @label="admin.customize.theme.install_git_repo"
              @onChange={{fn (mut this.selection)}}
              @selection={{this.selection}}
              @value="remote"
            />
            <InstallThemeItem
              @label="admin.customize.theme.install_create"
              @onChange={{fn (mut this.selection)}}
              @selection={{this.selection}}
              @showIcon={{true}}
              @value="create"
            />
          </div>
        {{/unless}}
        <div class="install-theme-content">
          <DConditionalLoadingSection
            @isLoading={{this.loading}}
            @title={{this.installingMessage}}
          >
            {{#if this.popular}}
              <div class="popular-theme-items">
                {{#each this.themes as |theme|}}
                  <div class="popular-theme-item" data-name={{theme.name}}>
                    {{#if theme.screenshot_url}}
                      <div class="popular-theme-screenshot">
                        <img
                          alt={{i18n
                            "admin.customize.theme.screenshot"
                            name=theme.name
                          }}
                          loading="lazy"
                          src={{theme.screenshot_url}}
                        />
                      </div>
                    {{/if}}

                    <div class="popular-theme-name">
                      <a
                        href={{theme.meta_url}}
                        rel="noopener noreferrer"
                        target="_blank"
                      >
                        {{#if theme.component}}
                          {{dIcon
                            "puzzle-piece"
                            title="admin.customize.theme.component"
                          }}
                        {{/if}}
                        {{theme.name}}
                      </a>
                      <div class="popular-theme-description">
                        {{theme.description}}
                      </div>
                    </div>

                    <div class="popular-theme-buttons">
                      {{#if theme.installed}}
                        <span>{{i18n "admin.customize.theme.installed"}}</span>
                      {{else}}
                        <DButton
                          class="btn-primary"
                          @action={{fn
                            this.installThemeFromList
                            theme.remote_url
                          }}
                          @disabled={{this.installDisabled}}
                          @icon="upload"
                          @label="admin.customize.theme.install"
                        />

                        {{#if theme.preview_url}}
                          <a
                            href={{theme.preview_url}}
                            rel="noopener noreferrer"
                            target="_blank"
                          >
                            {{dIcon "desktop"}}
                            {{i18n "admin.customize.theme.preview"}}
                          </a>
                        {{/if}}
                      {{/if}}
                    </div>
                  </div>
                {{/each}}
              </div>
            {{/if}}
            {{#if this.local}}
              <div class="inputs">
                <input
                  accept=".tar.gz,application/x-gzip,.zip,application/zip"
                  id="file-input"
                  type="file"
                  {{on "change" this.uploadLocaleFile}}
                />
                <br />
                <span class="description">
                  {{i18n "admin.customize.theme.import_file_tip"}}
                </span>
              </div>
            {{/if}}
            {{#if this.remote}}
              <div class="inputs">
                <div class="repo">
                  <div class="label">
                    {{i18n "admin.customize.theme.import_web_tip"}}
                  </div>
                  <input
                    type="text"
                    value={{this.uploadUrl}}
                    {{on "input" (withEventValue (fn (mut this.uploadUrl)))}}
                  />
                </div>
                <DButton
                  class="btn-default btn-small advanced-repo"
                  @action={{this.toggleAdvanced}}
                  @label="admin.customize.theme.import_web_advanced"
                />
                {{#if this.advancedVisible}}
                  <div class="branch">
                    <div class="label">
                      {{i18n "admin.customize.theme.remote_branch"}}
                    </div>
                    <input
                      placeholder={{i18n
                        "admin.customize.theme.remote_branch_placeholder"
                      }}
                      type="text"
                      value={{this.branch}}
                      {{on "input" (withEventValue (fn (mut this.branch)))}}
                    />
                  </div>
                {{/if}}
                {{#if this.showPublicKey}}
                  <div class="public-key">
                    <div class="label">
                      {{#if this.showGithubDeployKeyHelp}}
                        <DInterpolatedTranslation
                          @key="admin.customize.theme.public_key_github"
                          as |Placeholder|
                        >
                          <Placeholder @name="link">
                            <a
                              href="https://docs.github.com/en/authentication/connecting-to-github-with-ssh/managing-deploy-keys#set-up-deploy-keys"
                              rel="noopener noreferrer"
                              target="_blank"
                            >{{i18n
                                "admin.customize.theme.deploy_key_instructions"
                              }}</a>
                          </Placeholder>
                        </DInterpolatedTranslation>
                      {{else}}
                        {{i18n "admin.customize.theme.public_key"}}
                      {{/if}}
                    </div>
                    <div class="public-key-text-wrapper">
                      <textarea
                        class="public-key-value"
                        readonly="true"
                        value={{this.publicKey}}
                        {{on
                          "input"
                          (withEventValue (fn (mut this.publicKey)))
                        }}
                        {{didInsert this.generatePublicKey}}
                      />
                      <DCopyButton @selector="textarea.public-key-value" />
                    </div>
                  </div>
                  <div class="install-theme-content__placeholder-type">
                    <TypeSelect
                      @onChange={{this.updateSelectedType}}
                      @value={{this.selectedType}}
                    />
                    <div class="install-theme-content__placeholder-type-tip">
                      {{i18n "admin.customize.theme.placeholder_type_tip"}}
                    </div>
                  </div>
                {{/if}}
              </div>
            {{/if}}
            {{#if this.create}}
              <div class="inputs">
                <div class="label">{{i18n
                    "admin.customize.theme.create_name"
                  }}</div>
                <input
                  class="install-theme-content__theme-name"
                  placeholder={{this.placeholder}}
                  type="text"
                  value={{this.name}}
                  {{on "input" (withEventValue (fn (mut this.name)))}}
                />
                <TypeSelect
                  @onChange={{this.updateSelectedType}}
                  @value={{this.selectedType}}
                />
              </div>
            {{/if}}
            {{#if this.directRepoInstall}}
              <div class="repo">
                <div class="label">
                  {{trustHTML
                    (i18n
                      "admin.customize.theme.direct_install_tip"
                      name=@model.uploadName
                    )
                  }}
                </div>
                <pre><code>{{this.uploadUrl}}</code></pre>
              </div>
            {{/if}}
          </DConditionalLoadingSection>
        </div>
      </:body>
      <:footer>
        {{#unless this.popular}}
          {{#if this.duplicateRemoteThemeWarning}}
            <div class="install-theme-warning">
              ⚠️
              {{this.duplicateRemoteThemeWarning}}
            </div>
          {{/if}}
          {{#if this.themeCannotBeInstalled}}
            <div class="install-theme-warning">
              ⚠️
              {{this.themeCannotBeInstalled}}
            </div>
          {{/if}}
          <DButton
            class={{if this.themeCannotBeInstalled "btn-default" "btn-primary"}}
            @action={{this.installTheme}}
            @disabled={{this.installDisabled}}
            @label={{this.submitLabel}}
          />
          {{#if this.showStageButton}}
            <DButton
              class="btn-default create-placeholder"
              @action={{this.stageTheme}}
              @disabled={{this.installDisabled}}
              @label="admin.customize.theme.create_placeholder"
            />
          {{/if}}
          <DButton
            class="btn-flat d-modal-cancel"
            @action={{@closeModal}}
            @label="cancel"
          />
        {{/unless}}
      </:footer>
    </DModal>
  </template>
}
