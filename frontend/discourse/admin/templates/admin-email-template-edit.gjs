import { Input } from "@ember/component";
import didInsert from "@ember/render-modifiers/modifiers/did-insert";
import { LinkTo } from "@ember/routing";
import AdminDetailPage from "discourse/admin/components/admin-detail-page";
import AdminInterpolationKeys from "discourse/admin/components/admin-interpolation-keys";
import BackButton from "discourse/components/back-button";
import PluginOutlet from "discourse/components/plugin-outlet";
import { USER_OPTION_COMPOSITION_MODES } from "discourse/lib/constants";
import DButton from "discourse/ui-kit/d-button";
import DEditor from "discourse/ui-kit/d-editor";
import DSaveControls from "discourse/ui-kit/d-save-controls";
import { i18n } from "discourse-i18n";

export default <template>
  <AdminDetailPage @className="admin-email-templates">
    <PluginOutlet @name="admin-email-templates-edit">
      <div class="email-template">
        <div class="back-to-email-templates">
          <BackButton
            @label="admin.customize.email_templates.back"
            @models={{array "site" "email-settings" "templates"}}
            @route="adminFeatures.item.tab"
          />
        </div>
        <label>{{i18n "admin.customize.email_templates.subject"}}</label>
        {{#if @controller.hasMultipleSubjects}}
          <h3><LinkTo
              class="email-template__has-multiple-subjects"
              @query={{hash q=@controller.hasMultipleSubjects}}
              @route="adminSiteText"
            >{{i18n
                "admin.customize.email_templates.multiple_subjects"
              }}</LinkTo></h3>
        {{else}}
          <Input
            class="email-template__subject"
            @value={{@controller.buffered.subject}}
            {{on "focusin" @controller.trackTextarea}}
            {{on "focusout" @controller.saveCursorPos}}
          />
        {{/if}}
        <br />

        <label>{{i18n "admin.customize.email_templates.body"}}</label>

        {{#if @controller.hasMultipleBodyTemplates}}
          <h3><LinkTo
              class="email-template__has-multiple-bodies"
              @query={{hash q=@controller.hasMultipleBodyTemplates}}
              @route="adminSiteText"
            >{{i18n
                "admin.customize.email_templates.multiple_bodies"
              }}</LinkTo></h3>
        {{else}}
          <DEditor
            class="email-template__body"
            @forceEditorMode={{USER_OPTION_COMPOSITION_MODES.markdown}}
            @value={{@controller.buffered.body}}
            {{didInsert @controller.registerTextarea}}
            {{on "focusin" @controller.trackTextarea}}
            {{on "focusout" @controller.saveCursorPos}}
          />
        {{/if}}

        <AdminInterpolationKeys
          @keys={{@controller.interpolationKeysWithStatus}}
          @onInsertKey={{@controller.insertInterpolationKey}}
        />

        <DSaveControls
          @action={{@controller.saveChanges}}
          @model={{@controller.emailTemplate}}
          @saved={{@controller.saved}}
          @saveDisabled={{@controller.saveDisabled}}
        >
          <DButton
            class="btn-default email-template__preview"
            rel="noopener noreferrer"
            target="_blank"
            @href={{@controller.previewUrl}}
            @label="admin.email.preview_saved_template"
          />
          {{#if @controller.emailTemplate.can_revert}}
            <DButton
              @action={{@controller.revertChanges}}
              @label="admin.customize.email_templates.revert"
            />
          {{/if}}
        </DSaveControls>
      </div>
    </PluginOutlet>
  </AdminDetailPage>
</template>
