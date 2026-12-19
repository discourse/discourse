import Component from "@glimmer/component";
import { service } from "@ember/service";
import GroupChooser from "discourse/select-kit/components/group-chooser";
import { i18n } from "discourse-i18n";

export default class AdminConfigAreasAboutExtraGroups extends Component {
  @service site;

  get orderings() {
    return this.args.settings.find(
      (s) => s.setting === "about_page_extra_groups_order"
    )?.choices;
  }

  <template>
    <@form.Field
      @format="max"
      @name="about_page_extra_groups"
      @showOptional={{false}}
      @title={{i18n "admin.config_areas.about.extra_groups.groups"}}
      @type="custom"
      as |field|
    >
      <field.Control>
        <GroupChooser
          @content={{this.site.groups}}
          @onChange={{field.set}}
          @value={{field.value}}
        />
      </field.Control>
    </@form.Field>

    <@form.Field
      @description={{i18n
        "admin.config_areas.about.extra_groups.initial_members_description"
      }}
      @format="small"
      @labelFormat="max"
      @name="about_page_extra_groups_initial_members"
      @showOptional={{false}}
      @title={{i18n "admin.config_areas.about.extra_groups.initial_members"}}
      @type="input-number"
      @validation="required"
      as |field|
    >
      <field.Control />
    </@form.Field>

    <@form.Field
      @format="medium"
      @name="about_page_extra_groups_order"
      @showOptional={{false}}
      @title={{i18n "admin.config_areas.about.extra_groups.order"}}
      @type="select"
      @validation="required"
      as |field|
    >
      <field.Control as |select|>
        {{#each this.orderings as |ordering|}}
          <select.Option @value={{ordering}}>
            {{ordering}}
          </select.Option>
        {{/each}}
      </field.Control>
    </@form.Field>

    <@form.Field
      @format="max"
      @name="about_page_extra_groups_show_description"
      @showOptional={{false}}
      @title={{i18n "admin.config_areas.about.extra_groups.show_description"}}
      @type="checkbox"
      as |field|
    >
      <field.Control />
    </@form.Field>

    <@form.Field
      @description={{i18n "admin.config_areas.about.hidden_groups_description"}}
      @format="max"
      @name="about_page_hidden_groups"
      @showOptional={{false}}
      @title={{i18n "admin.config_areas.about.hidden_groups"}}
      @type="custom"
      as |field|
    >
      <field.Control>
        <GroupChooser
          @content={{this.site.groups}}
          @onChange={{field.set}}
          @value={{field.value}}
        />
      </field.Control>
    </@form.Field>
  </template>
}
