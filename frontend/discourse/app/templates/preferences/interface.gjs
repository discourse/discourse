import { fn, hash } from "@ember/helper";
import { on } from "@ember/modifier";
import PluginOutlet from "discourse/components/plugin-outlet";
import PreferenceCheckbox from "discourse/components/preference-checkbox";
import lazyHash from "discourse/helpers/lazy-hash";
import ColorPalettePicker from "discourse/select-kit/components/color-palette-picker";
import ComboBox from "discourse/select-kit/components/combo-box";
import MultiSelect from "discourse/select-kit/components/multi-select";
import DButton from "discourse/ui-kit/d-button";
import DSaveControls from "discourse/ui-kit/d-save-controls";
import DSelect from "discourse/ui-kit/select/d-select";
import DSelectColorPalette from "discourse/ui-kit/select/recipes/color-palettes/d-select-color-palette";
import DSelectLocale from "discourse/ui-kit/select/recipes/locales/d-select-locale";
import { i18n } from "discourse-i18n";

function updateTheme(controller, value) {
  controller.set("themeId", value);
}

/** The light/dark mode control; a block shows under it. */
const InterfaceColorMode = <template>
  <div class="control-subgroup interface-color-mode">
    <div class="instructions" id="user-interface-color-mode-label">{{i18n
        "user.color_schemes.interface_mode"
      }}</div>
    <div class="controls">
      {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
      {{#if @controller.siteSettings.enable_new_select_controls}}
        <DSelect
          @ariaLabelledBy="user-interface-color-mode-label"
          @clearMode="never"
          @onChange={{@controller.selectColorMode}}
          @options={{@controller.interfaceColorModes}}
          @value={{@controller.selectedInterfaceColorMode}}
          @variant="static"
        />
      {{else}}
        <ComboBox
          @content={{@controller.interfaceColorModes}}
          @onChange={{@controller.selectColorMode}}
          @value={{@controller.selectedInterfaceColorMode}}
        />
      {{/if}}
    </div>
    {{yield}}
  </div>
</template>;

export default <template>
  <span>
    <PluginOutlet
      @connectorTagName="div"
      @name="user-preferences-interface-top"
      @outletArgs={{lazyHash model=@controller.model save=@controller.save}}
    />
  </span>

  {{#if @controller.showThemeSelector}}
    <div class="control-group theme" data-setting-name="user-theme">
      <label class="control-label" id="user-theme-label">{{i18n
          "user.theme"
        }}</label>
      <div class="controls">
        {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
        {{#if @controller.siteSettings.enable_new_select_controls}}
          <DSelect
            @ariaLabelledBy="user-theme-label"
            @clearMode="never"
            @onChange={{fn updateTheme @controller}}
            @options={{@controller.userSelectableThemes}}
            @value={{@controller.themeId}}
            @variant="static"
          />
        {{else}}
          <ComboBox
            @content={{@controller.userSelectableThemes}}
            @onChange={{fn updateTheme @controller}}
            @value={{@controller.themeId}}
          />
        {{/if}}
      </div>
      {{#if @controller.themeIdChanged}}
        <p class="alert alert-success save-theme-alert">{{i18n
            "user.save_to_change_theme"
            save_text=(i18n "save")
          }}</p>
      {{/if}}
      {{#if @controller.showThemeSetDefault}}
        <div class="controls">
          <PreferenceCheckbox
            @checked={{@controller.makeThemeDefault}}
            @labelKey="user.theme_default_on_all_devices"
          />
        </div>
      {{/if}}
    </div>
  {{/if}}

  {{#if @controller.showColorSchemeSelector}}
    {{! TODO (select-kit-replacement-cleanup): Keep only the mode-first layout after rollout. }}
    <fieldset
      class="control-group color-scheme
        {{if
          @controller.siteSettings.enable_new_select_controls
          '--mode-first'
        }}"
      data-setting-name="user-color-scheme"
    >
      <legend class="control-label">{{i18n "user.color_scheme"}}</legend>
      <div class="controls">
        {{#if @controller.siteSettings.enable_new_select_controls}}
          {{#if @controller.showInterfaceColorModeSelector}}
            <InterfaceColorMode @controller={{@controller}}>
              {{#if @controller.showDarkColorSchemeSelector}}
                <div class="instructions">
                  {{i18n "user.color_schemes.interface_mode_instructions"}}
                </div>
              {{/if}}
            </InterfaceColorMode>
          {{/if}}
        {{/if}}
        {{#if @controller.showLightColorSchemeSelector}}
          <div class="control-subgroup light-color-scheme">
            <div class="instructions">{{i18n
                "user.color_schemes.regular"
              }}</div>
            <div class="controls">
              {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
              {{#if @controller.siteSettings.enable_new_select_controls}}
                <DSelectColorPalette
                  @activeIds={{@controller.activeColorSchemeIds}}
                  @onChange={{@controller.loadColorScheme}}
                  @palettes={{@controller.userSelectableColorSchemes}}
                  @texts={{hash ariaLabel=(i18n "user.color_schemes.regular")}}
                  @value={{@controller.heldColorSchemeId}}
                />
              {{else}}
                <ColorPalettePicker
                  @content={{@controller.userSelectableColorSchemes}}
                  @onChange={{@controller.loadColorScheme}}
                  @value={{@controller.selectedColorSchemeId}}
                />
              {{/if}}
            </div>
          </div>
        {{/if}}
        {{#if @controller.showDarkColorSchemeSelector}}
          <div class="control-subgroup dark-color-scheme">
            <div class="instructions">{{i18n "user.color_schemes.dark"}}</div>
            <div class="controls">
              {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
              {{#if @controller.siteSettings.enable_new_select_controls}}
                <DSelectColorPalette
                  @activeIds={{@controller.activeDarkColorSchemeIds}}
                  @onChange={{@controller.loadDarkColorScheme}}
                  @palettes={{@controller.userSelectableDarkColorSchemes}}
                  @texts={{hash ariaLabel=(i18n "user.color_schemes.dark")}}
                  @value={{@controller.heldDarkColorSchemeId}}
                />
              {{else}}
                <ColorPalettePicker
                  @content={{@controller.userSelectableDarkColorSchemes}}
                  @onChange={{@controller.loadDarkColorScheme}}
                  @value={{@controller.selectedDarkColorSchemeId}}
                />
              {{/if}}
            </div>
          </div>
        {{/if}}
        {{#unless @controller.siteSettings.enable_new_select_controls}}
          {{#if @controller.showInterfaceColorModeSelector}}
            <InterfaceColorMode @controller={{@controller}} />
          {{/if}}
        {{/unless}}
      </div>
      {{#if @controller.previewingColorScheme}}
        {{#if @controller.previewingColorScheme}}
          <DButton
            class="btn-default btn-small undo-preview"
            @action={{@controller.undoColorSchemePreview}}
            @icon="arrow-rotate-left"
            @label="user.color_schemes.undo"
          />
        {{/if}}
        <div class="controls color-scheme-checkbox">
          <PreferenceCheckbox
            @checked={{@controller.makeColorSchemeDefault}}
            @labelKey="user.color_scheme_default_on_all_devices"
          />
        </div>
      {{/if}}
      {{#if @controller.showDarkColorSchemeSelector}}
        {{#unless
          (and
            @controller.siteSettings.enable_new_select_controls
            @controller.showInterfaceColorModeSelector
          )
        }}
          <div class="instructions">
            {{i18n "user.color_schemes.interface_mode_instructions"}}
          </div>
        {{/unless}}
      {{/if}}
    </fieldset>
  {{/if}}

  <div class="control-group text-size" data-setting-name="user-text-size">
    <label
      class="control-label"
      for="text-size-selector"
      id="text-size-selector-label"
    >{{i18n "user.text_size.title"}}</label>
    <div class="controls">
      {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
      {{#if @controller.siteSettings.enable_new_select_controls}}
        <DSelect
          @ariaLabelledBy="text-size-selector-label"
          @clearMode="never"
          @id="text-size-selector"
          @onChange={{@controller.selectTextSize}}
          @options={{@controller.textSizes}}
          @value={{@controller.textSize}}
          @valueField="value"
          @variant="static"
        />
      {{else}}
        <ComboBox
          @content={{@controller.textSizes}}
          @id="text-size-selector"
          @onChange={{@controller.selectTextSize}}
          @value={{@controller.textSize}}
          @valueProperty="value"
        />
      {{/if}}
    </div>
    {{#if @controller.showTextSetDefault}}
      <div class="controls">
        <PreferenceCheckbox
          @checked={{@controller.makeTextSizeDefault}}
          @labelKey="user.text_size_default_on_all_devices"
        />
      </div>
    {{/if}}
  </div>

  {{#if @controller.siteSettings.allowed_user_locales}}
    <div class="control-group pref-locale" data-setting-name="user-locale">
      <label
        class="control-label"
        for="locale-selector"
        id="locale-selector-label"
      >{{i18n "user.locale.title"}}</label>
      <div class="controls">
        {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
        {{#if @controller.siteSettings.enable_new_select_controls}}
          <DSelectLocale
            @ariaLabelledBy="locale-selector-label"
            @id="locale-selector"
            @locales={{@controller.availableInterfaceLocales}}
            @noneOption={{true}}
            @onChange={{@controller.setInterfaceLanguage}}
            @texts={{hash noneLabel=(i18n "user.locale.default")}}
            @value={{@controller.model.locale}}
          />
        {{else}}
          <ComboBox
            @content={{@controller.availableInterfaceLocales}}
            @id="locale-selector"
            @langProperty="value"
            @onChange={{@controller.setInterfaceLanguage}}
            @options={{hash filterable=true none="user.locale.default"}}
            @value={{@controller.model.locale}}
            @valueProperty="value"
          />
        {{/if}}
      </div>
      <div class="instructions">
        {{i18n "user.locale.instructions"}}
      </div>
    </div>
  {{/if}}

  {{#if @controller.siteSettings.content_localization_enabled}}
    <fieldset
      class="control-group pref-content-languages"
      data-setting-name="user-content-languages"
    >
      <legend class="control-label">{{i18n
          "user.content_languages.title"
        }}</legend>
      <div class="controls controls-dropdown pref-understood-languages">
        <label
          for="understood-languages-selector"
          id="understood-languages-selector-label"
        >{{i18n "user.content_languages.understood"}}</label>
        {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
        {{#if @controller.siteSettings.enable_new_select_controls}}
          <DSelectLocale
            @ariaLabelledBy="understood-languages-selector-label"
            @id="understood-languages-selector"
            @multiple={{true}}
            @onChange={{@controller.setUnderstoodLanguages}}
            @value={{@controller.understoodLanguages}}
          />
        {{else}}
          <MultiSelect
            @content={{@controller.availableLocales}}
            @id="understood-languages-selector"
            @langProperty="value"
            @onChange={{@controller.setUnderstoodLanguages}}
            @options={{hash filterable=true}}
            @value={{@controller.understoodLanguages}}
            @valueProperty="value"
          />
        {{/if}}
        <div class="instructions">
          {{i18n "user.content_languages.understood_description"}}
        </div>
      </div>
      <PreferenceCheckbox
        class="pref-automatically-translate"
        data-setting-name="user-automatically-translate"
        @checked={{@controller.model.user_option.automatically_translate}}
        @labelKey="user.automatically_translate"
      />
    </fieldset>
  {{/if}}

  <div class="control-group home" data-setting-name="user-home">
    <label
      class="control-label"
      for="home-selector"
      id="home-selector-label"
    >{{i18n "user.home"}}</label>
    <div class="controls">
      {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
      {{#if @controller.siteSettings.enable_new_select_controls}}
        <DSelect
          @ariaLabelledBy="home-selector-label"
          @clearMode="never"
          @id="home-selector"
          @onChange={{fn (mut @controller.model.user_option.homepage_id)}}
          @options={{@controller.userSelectableHome}}
          @value={{@controller.homepageId}}
          @valueField="value"
          @variant="static"
        />
      {{else}}
        <ComboBox
          @content={{@controller.userSelectableHome}}
          @id="home-selector"
          @onChange={{fn (mut @controller.model.user_option.homepage_id)}}
          @value={{@controller.homepageId}}
          @valueProperty="value"
        />
      {{/if}}
    </div>
  </div>

  {{#if @controller.siteSettings.enable_composer_toolbar_customization}}
    <fieldset
      class="control-group pref-composer-toolbar"
      data-setting-name="user-composer-toolbar"
    >
      <legend class="control-label">{{i18n
          "user.composer_toolbar.title"
        }}</legend>
      <div class="instructions">
        {{i18n "user.composer_toolbar.instructions"}}
      </div>
      {{#each @controller.composerToolbarButtons key="id" as |button|}}
        <div class="controls">
          <label class="checkbox-label">
            <input
              checked={{button.shown}}
              type="checkbox"
              {{on
                "change"
                (fn @controller.toggleComposerToolbarButton button.id)
              }}
            />
            {{i18n button.label}}
          </label>
        </div>
      {{/each}}
    </fieldset>
  {{/if}}

  <fieldset class="control-group other" data-setting-name="user-other-settings">
    <legend class="control-label">{{i18n "user.other_settings"}}</legend>

    <PreferenceCheckbox
      class="pref-external-links"
      data-setting-name="user-external-links"
      @checked={{@controller.model.user_option.external_links_in_new_tab}}
      @labelKey="user.external_links_in_new_tab"
    />
    <PreferenceCheckbox
      class="pref-enable-quoting"
      data-setting-name="user-enable-quoting"
      @checked={{@controller.model.user_option.enable_quoting}}
      @labelKey="user.enable_quoting"
    />
    <PreferenceCheckbox
      class="pref-enable-smart-lists"
      data-setting-name="user-enable-smart-lists"
      @checked={{@controller.model.user_option.enable_smart_lists}}
      @labelKey="user.enable_smart_lists"
    />
    {{#if @controller.siteSettings.automatically_unpin_topics}}
      <PreferenceCheckbox
        class="pref-auto-unpin"
        data-setting-name="user-auto-unpin"
        @checked={{@controller.model.user_option.automatically_unpin_topics}}
        @labelKey="user.automatically_unpin_topics"
      />
    {{/if}}
    <PreferenceCheckbox
      class="pref-dynamic-favicon"
      data-setting-name="user-dynamic-favicon"
      @checked={{@controller.model.user_option.dynamic_favicon}}
      @labelKey="user.dynamic_favicon"
    />
    <PreferenceCheckbox
      class="pref-enable-markdown-monospace-font"
      data-setting-name="user-enable-markdown-monospace-font"
      @checked={{@controller.model.user_option.enable_markdown_monospace_font}}
      @labelKey="user.enable_markdown_monospace_font"
    />
    <div
      class="controls controls-dropdown pref-page-title"
      data-setting-name="user-page-title"
    >
      <label for="user-title-count-mode" id="user-title-count-mode-label">{{i18n
          "user.title_count_mode.title"
        }}</label>
      {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
      {{#if @controller.siteSettings.enable_new_select_controls}}
        <DSelect
          @ariaLabelledBy="user-title-count-mode-label"
          @clearMode="never"
          @id="user-title-count-mode"
          @onChange={{fn (mut @controller.model.user_option.title_count_mode)}}
          @options={{@controller.titleCountModes}}
          @value={{@controller.model.user_option.title_count_mode}}
          @valueField="value"
          @variant="static"
        />
      {{else}}
        <ComboBox
          @content={{@controller.titleCountModes}}
          @id="user-title-count-mode"
          @onChange={{fn (mut @controller.model.user_option.title_count_mode)}}
          @value={{@controller.model.user_option.title_count_mode}}
          @valueProperty="value"
        />
      {{/if}}
    </div>
    <div
      class="controls controls-dropdown pref-send-shortcut"
      data-setting-name="user-send-shortcut"
    >
      <label for="user-send-shortcut" id="user-send-shortcut-label">{{i18n
          "user.send_shortcut.title"
        }}</label>
      {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
      {{#if @controller.siteSettings.enable_new_select_controls}}
        <DSelect
          @ariaLabelledBy="user-send-shortcut-label"
          @clearMode="never"
          @id="user-send-shortcut"
          @onChange={{fn (mut @controller.model.user_option.send_shortcut)}}
          @options={{@controller.sendShortcutOptions}}
          @value={{@controller.model.user_option.send_shortcut}}
          @valueField="value"
          @variant="static"
        />
      {{else}}
        <ComboBox
          @content={{@controller.sendShortcutOptions}}
          @id="user-send-shortcut"
          @onChange={{fn (mut @controller.model.user_option.send_shortcut)}}
          @value={{@controller.model.user_option.send_shortcut}}
          @valueProperty="value"
        />
      {{/if}}
    </div>
    <div
      class="controls controls-dropdown pref-bookmark-after-notification"
      data-setting-name="user-bookmark-after-notification"
    >
      <label
        for="bookmark-after-notification-mode"
        id="bookmark-after-notification-mode-label"
      >{{i18n "user.bookmark_after_notification.title"}}</label>
      {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
      {{#if @controller.siteSettings.enable_new_select_controls}}
        <DSelect
          @ariaLabelledBy="bookmark-after-notification-mode-label"
          @clearMode="never"
          @id="bookmark-after-notification-mode"
          @onChange={{fn
            (mut @controller.model.user_option.bookmark_auto_delete_preference)
          }}
          @options={{@controller.bookmarkAfterNotificationModes}}
          @value={{@controller.model.user_option.bookmark_auto_delete_preference}}
          @valueField="value"
          @variant="static"
        />
      {{else}}
        <ComboBox
          @content={{@controller.bookmarkAfterNotificationModes}}
          @id="bookmark-after-notification-mode"
          @onChange={{fn
            (mut @controller.model.user_option.bookmark_auto_delete_preference)
          }}
          @value={{@controller.model.user_option.bookmark_auto_delete_preference}}
          @valueProperty="value"
        />
      {{/if}}
    </div>
    <PreferenceCheckbox
      class="pref-new-user-tips"
      data-setting-name="user-new-user-tips"
      @checked={{@controller.model.user_option.skip_new_user_tips}}
      @labelKey="user.skip_new_user_tips.description"
    />
    {{#if @controller.site.user_tips}}
      <DButton
        class="btn-default pref-reset-seen-user-tips"
        data-setting-name="user-reset-seen-user-tips"
        @action={{@controller.resetSeenUserTips}}
      >{{i18n "user.reset_seen_user_tips"}}</DButton>
    {{/if}}
  </fieldset>

  <span>
    <PluginOutlet
      @connectorTagName="div"
      @name="user-preferences-interface"
      @outletArgs={{lazyHash model=@controller.model save=@controller.save}}
    />
  </span>

  <br />

  <span>
    <PluginOutlet
      @connectorTagName="div"
      @name="user-custom-controls"
      @outletArgs={{lazyHash model=@controller.model}}
    />
  </span>

  <DSaveControls
    @action={{@controller.save}}
    @model={{@controller.model}}
    @saved={{@controller.saved}}
  />
</template>
