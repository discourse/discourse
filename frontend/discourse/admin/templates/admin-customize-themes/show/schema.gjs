import { LinkTo } from "@ember/routing";
import Editor from "discourse/admin/components/schema-setting/editor";
import hasTranslatableFields from "discourse/admin/lib/has-translatable-fields";
import BackButton from "discourse/components/back-button";
import { i18n } from "discourse-i18n";

export default <template>
  <div class="customize-show-schema__header row">
    <BackButton
      class="customize-show-schema__back"
      @model={{@model.theme.id}}
      @route="adminCustomizeThemes.show"
      @translatedLabel={{@model.theme.name}}
    />
    <h2>
      {{i18n "admin.customize.schema.title" (hash name=@model.setting.setting)}}
    </h2>
    {{#if (hasTranslatableFields @model.setting.objects_schema)}}
      <LinkTo
        @models={{array "site" "localization" "site-texts"}}
        @query={{hash theme_id=@model.theme.id}}
        @route="adminFeatures.item.tab"
      >
        {{i18n "admin.site_text.manage_translations"}}
      </LinkTo>
    {{/if}}
  </div>

  <Editor
    @id={{@model.theme.id}}
    @routeToRedirect="adminCustomizeThemes.show"
    @schema={{@model.setting.objects_schema}}
    @sendTagIds={{true}}
    @setting={{@model.setting}}
  />
</template>
