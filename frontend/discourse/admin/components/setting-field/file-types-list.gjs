import { concat, fn, hash } from "@ember/helper";
import { action } from "@ember/object";
import { guidFor } from "@ember/object/internals";
import { service } from "@ember/service";
import { isEmpty } from "@ember/utils";
import SelectStringList from "discourse/components/setting-field/-internals/select-string-list";
import CompactListControl from "discourse/components/setting-field/compact-list";
import ListSetting from "discourse/select-kit/components/list-setting";
import DButton from "discourse/ui-kit/d-button";
import { i18n } from "discourse-i18n";

/** The groups whose default types a button adds, in button order. */
const TYPE_GROUPS = [
  {
    name: "image",
    label: "admin.site_settings.file_types_list.add_image_types",
    types: ["gif", "png", "jpeg", "jpg", "heic", "heif", "webp", "avif", "svg"],
  },
  {
    name: "video",
    label: "admin.site_settings.file_types_list.add_video_types",
    types: ["mov", "mp4", "webm", "m4v", "3gp", "ogv", "avi", "mpeg"],
  },
  {
    name: "audio",
    label: "admin.site_settings.file_types_list.add_audio_types",
    types: ["mp3", "ogg", "m4a", "wav", "aac", "flac"],
  },
  {
    name: "document",
    label: "admin.site_settings.file_types_list.add_document_types",
    types: ["txt", "pdf", "doc", "docx", "csv"],
  },
];

function listTypes(types) {
  return types.join(", ");
}

/** The buttons that add a group's default types to the list. */
const AddTypesButtons = <template>
  {{#each @buttons as |button|}}
    <DButton
      class={{concat @buttonClass " file-types-list__button " button.name}}
      @action={{fn @onInsert button.name}}
      @disabled={{button.disabled}}
      @label={{button.label}}
      @translatedTitle={{button.title}}
    />
  {{/each}}
</template>;

export default class SettingFieldFileTypesList extends CompactListControl {
  @service toasts;

  /** The id of the label that names the add-types buttons in the picker's footer. */
  addTypesLabelId = `${guidFor(this)}-add-types`;

  /**
   * One entry per add-types button: the types it would add, and whether it can add any. A button
   * whose types are all allowed already is disabled, and its title says so.
   */
  get addTypesButtons() {
    const held = this.settingValue;
    return TYPE_GROUPS.map(({ name, label, types }) => {
      const missing = types.filter((type) => !held.includes(type));
      const title = missing.length
        ? i18n("admin.site_settings.file_types_list.add_types_title", {
            types: listTypes(missing),
          })
        : i18n("admin.site_settings.file_types_list.already_allowed", {
            types: listTypes(types),
          });
      return {
        name,
        label,
        missing,
        title,
        disabled: Boolean(this.args.field.disabled) || missing.length === 0,
      };
    });
  }

  @action
  insertDefaultTypes(name) {
    const addedTypes = this.addTypesButtons.find(
      (button) => button.name === name
    ).missing;

    if (isEmpty(addedTypes)) {
      return;
    }

    this.toasts.success({
      data: {
        message: i18n("admin.site_settings.file_types_list.add_types_toast", {
          types: listTypes(addedTypes),
        }),
      },
    });

    this.onChange([...this.settingValue, ...addedTypes]);
  }

  <template>
    <@field.Control>
      <div class="file-types-list">
        {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
        {{#if this.siteSettings.enable_new_select_controls}}
          <SelectStringList
            @allowAny={{this.allowAny}}
            @ariaLabel={{@field.title}}
            @choices={{this.ownChoices}}
            @disabled={{@field.disabled}}
            @onChange={{this.onChange}}
            @values={{this.settingValue}}
          >
            <:footer>
              <div class="file-types-list__footer">
                <span
                  class="file-types-list__label"
                  id={{this.addTypesLabelId}}
                >
                  {{i18n
                    "admin.site_settings.file_types_list.add_common_types"
                  }}
                </span>
                <div
                  aria-labelledby={{this.addTypesLabelId}}
                  class="file-types-list__buttons"
                  role="group"
                >
                  <AddTypesButtons
                    @buttonClass="btn-default btn-small"
                    @buttons={{this.addTypesButtons}}
                    @onInsert={{this.insertDefaultTypes}}
                  />
                </div>
              </div>
            </:footer>
          </SelectStringList>
        {{else}}
          <ListSetting
            @choices={{this.choices}}
            @onChange={{this.onChange}}
            @onChangeChoices={{this.onChangeChoices}}
            @options={{hash allowAny=this.allowAny disabled=@field.disabled}}
            @settingName={{@definition.key}}
            @value={{this.settingValue}}
          />

          <AddTypesButtons
            @buttonClass="btn-small btn-default"
            @buttons={{this.addTypesButtons}}
            @onInsert={{this.insertDefaultTypes}}
          />
        {{/if}}
      </div>
    </@field.Control>
  </template>
}
