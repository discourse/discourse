import DatePickerPast from "discourse/components/date-picker-past";
import PluginOutlet from "discourse/components/plugin-outlet";
import legacyPickOne from "discourse/lib/legacy-pick-one";
import ComboBox from "discourse/select-kit/components/combo-box";
import EmailGroupUserChooser from "discourse/select-kit/components/email-group-user-chooser";
import DButton from "discourse/ui-kit/d-button";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
import DTextField from "discourse/ui-kit/d-text-field";
import DSelect from "discourse/ui-kit/select/d-select";
import DSelectLocale from "discourse/ui-kit/select/recipes/locales/d-select-locale";
import DSelectUser from "discourse/ui-kit/select/recipes/users/d-select-user";
import { i18n } from "discourse-i18n";

export default <template>
  <PluginOutlet @name="admin-email-preview-digest">
    <DPageSubheader
      @descriptionLabel={{i18n
        "admin.config.email.sub_pages.preview_summary.header_description"
      }}
    />

    <div class="admin-controls email-preview">
      <div class="controls">
        <div class="inline-form">
          <label for="email-preview-type-selector">{{i18n
              "admin.email.preview_type"
            }}</label>
          {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
          {{#if @controller.siteSettings.enable_new_select_controls}}
            <DSelect
              class="email-preview__type-selector"
              @clearMode="never"
              @id="email-preview-type-selector"
              @onChange={{@controller.updateEmailType}}
              @options={{@controller.emailTypes}}
              @value={{@controller.emailType}}
              @valueField="value"
            />
          {{else}}
            <ComboBox
              class="email-preview__type-selector"
              @content={{@controller.emailTypes}}
              @id="email-preview-type-selector"
              @onChange={{@controller.updateEmailType}}
              @options={{hash
                filterable=true
                headerAriaLabel=(i18n "admin.email.preview_type")
              }}
              @value={{@controller.emailType}}
              @valueProperty="value"
            />
          {{/if}}
          {{#if @controller.isDigest}}
            <label for="last-seen">{{i18n "admin.email.last_seen_user"}}</label>
            <DatePickerPast
              @id="last-seen"
              @onSelect={{fn (mut @controller.lastSeen)}}
              @value={{@controller.lastSeen}}
            />
          {{/if}}
          <label>{{i18n "admin.email.user"}}:</label>
          {{! TODO (select-kit-replacement-cleanup) }}
          {{#if @controller.siteSettings.enable_new_select_controls}}
            <DSelectUser
              class="email-preview__user-selector"
              @clearMode="button"
              @onChange={{legacyPickOne @controller.updateUsername}}
              @texts={{hash ariaLabel=(i18n "admin.email.user")}}
              @value={{@controller.username}}
            />
          {{else}}
            {{! TODO (select-kit-replacement-cleanup) }}
            <EmailGroupUserChooser
              @onChange={{@controller.updateUsername}}
              @options={{hash
                maximum=1
                caretDownIcon="angle-down"
                caretUpIcon="angle-up"
              }}
              @value={{@controller.username}}
            />
          {{/if}}
          <label for="digest-locale-selector">{{i18n
              "admin.email.preview_locale"
            }}</label>
          {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
          {{#if @controller.siteSettings.enable_new_select_controls}}
            <DSelectLocale
              class="email-preview__locale-selector"
              @id="digest-locale-selector"
              @noneOption={{true}}
              @onChange={{@controller.updateLocale}}
              @texts={{hash noneLabel=(i18n "admin.email.preview_user_locale")}}
              @value={{@controller.locale}}
            />
          {{else}}
            <ComboBox
              class="email-preview__locale-selector"
              @content={{@controller.availableLocales}}
              @id="digest-locale-selector"
              @onChange={{@controller.updateLocale}}
              @options={{hash
                filterable=true
                headerAriaLabel=(i18n "admin.email.preview_locale")
                none="admin.email.preview_user_locale"
                clearable=true
              }}
              @value={{@controller.locale}}
              @valueProperty="value"
            />
          {{/if}}
          <label for="email-preview-theme-selector">{{i18n
              "admin.email.preview_theme"
            }}</label>
          {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
          {{#if @controller.siteSettings.enable_new_select_controls}}
            <DSelect
              class="email-preview__theme-selector"
              @id="email-preview-theme-selector"
              @noneOption={{true}}
              @onChange={{@controller.updateTheme}}
              @options={{@controller.brandingThemes}}
              @texts={{hash
                noneLabel=(i18n "admin.email.preview_default_theme")
              }}
              @value={{@controller.themeValue}}
              @valueField="value"
            />
          {{else}}
            <ComboBox
              class="email-preview__theme-selector"
              @content={{@controller.brandingThemes}}
              @id="email-preview-theme-selector"
              @onChange={{@controller.updateTheme}}
              @options={{hash
                clearable=true
                filterable=true
                headerAriaLabel=(i18n "admin.email.preview_theme")
                none="admin.email.preview_default_theme"
              }}
              @value={{@controller.themeId}}
              @valueProperty="value"
            />
          {{/if}}
          <DButton
            class="btn-primary digest-refresh-button"
            @action={{@controller.refresh}}
            @label="admin.email.refresh"
          />
          <div class="toggle">
            <label>{{i18n "admin.email.format"}}</label>
            {{#if @controller.showHtml}}
              <span>{{i18n "admin.email.html"}}</span>
              |
              <a
                class="show-text-link"
                href
                {{on "click" @controller.toggleShowHtml}}
              >
                {{i18n "admin.email.text"}}
              </a>
            {{else}}
              <a
                class="show-html-link"
                href
                {{on "click" @controller.toggleShowHtml}}
              >{{i18n "admin.email.html"}}</a>
              |
              <span>{{i18n "admin.email.text"}}</span>
            {{/if}}
          </div>
        </div>
      </div>
    </div>

    <DConditionalLoadingSpinner @condition={{@controller.loading}}>

      <div class="email-preview-digest">
        {{#if @controller.previewStale}}
          <p class="email-preview__stale alert alert-info">{{i18n
              "admin.email.preview_stale"
            }}</p>
        {{/if}}
        {{#if @controller.isTemplatePreview}}
          <div class="email-preview__template-notice alert alert-info">
            {{i18n "admin.email.template_preview_notice"}}
          </div>
        {{/if}}
        {{#if @controller.missingTranslationsWarning}}
          <div class="email-preview__missing-translations alert alert-warning">
            {{@controller.missingTranslationsWarning}}
          </div>
        {{/if}}

        {{#if @controller.model.subject}}
          <p class="email-preview__subject">
            <strong>{{i18n "admin.email.preview_subject"}}:</strong>
            <span>{{@controller.model.subject}}</span>
          </p>
        {{/if}}

        {{#unless @controller.htmlEmpty}}
          <div class="controls">
            <div class="inline-form">
              {{#if @controller.sendingEmail}}
                {{i18n "admin.email.sending_test"}}
              {{else}}
                <label>{{i18n "admin.email.send_digest_label"}}</label>
                <DTextField
                  @placeholderKey="admin.email.test_email_address"
                  @value={{@controller.email}}
                />
                <DButton
                  class="btn-default"
                  @action={{@controller.sendEmail}}
                  @disabled={{@controller.sendEmailDisabled}}
                  @label="admin.email.send_digest"
                />
                {{#if @controller.sentEmail}}
                  <span class="result-message">{{i18n
                      "admin.email.sent_test"
                    }}</span>
                {{/if}}
              {{/if}}
            </div>
          </div>
        {{/unless}}

        <div class="preview-output">
          {{#if @controller.showHtml}}
            {{#if @controller.htmlEmpty}}
              <p>{{i18n "admin.email.no_result"}}</p>
            {{else}}
              <iframe
                referrerpolicy="no-referrer"
                sandbox=""
                srcdoc={{@controller.model.html_content}}
                title={{i18n "admin.email.html_preview"}}
              ></iframe>
            {{/if}}
          {{else}}
            <pre>{{@controller.model.text_content}}</pre>
          {{/if}}
        </div>
      </div>

    </DConditionalLoadingSpinner>
  </PluginOutlet>
</template>
