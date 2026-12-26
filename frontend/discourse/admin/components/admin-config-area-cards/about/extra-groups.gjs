import Component from "@glimmer/component";
import { cached } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import Form from "discourse/components/form";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import GroupChooser from "discourse/select-kit/components/group-chooser";
import DSelectGroup from "discourse/ui-kit/select/recipes/groups/d-select-group";
import { i18n } from "discourse-i18n";

const OWN_SETTINGS = [
  "about_page_extra_groups",
  "about_page_extra_groups_initial_members",
  "about_page_extra_groups_order",
  "about_page_extra_groups_show_description",
];

export default class AdminConfigAreasAboutExtraGroups extends Component {
  @service site;
  @service toasts;
  @service siteSettings;

  @cached
  get data() {
    return {
      aboutPageExtraGroups: this.args.extraGroups.aboutPageExtraGroups.value
        .split("|")
        .filter(Boolean)
        .map(Number),
      aboutPageExtraGroupsInitialMembers:
        this.args.extraGroups.aboutPageExtraGroupsInitialMembers.value,
      aboutPageExtraGroupsOrder:
        this.args.extraGroups.aboutPageExtraGroupsOrder.value,
      aboutPageExtraGroupsShowDescription:
        this.args.extraGroups.aboutPageExtraGroupsShowDescription.value ===
        "true",
    };
  }

  // The settings form's other settings in this card (e.g. the groups the
  // About page leaves out) keep their settings list field.
  get otherSettings() {
    return (this.args.settings ?? []).filter(
      (s) => !OWN_SETTINGS.includes(s.setting)
    );
  }

  get orderingOptions() {
    const { choices } = this.args.form
      ? this.args.settings.find(
          (s) => s.setting === "about_page_extra_groups_order"
        )
      : this.args.extraGroups.aboutPageExtraGroupsOrder;

    return choices.map((ordering) => ({ id: ordering, name: ordering }));
  }

  @action
  async save(data) {
    this.args.setGlobalSavingStatus(true);
    try {
      await ajax("/admin/config/about.json", {
        type: "PUT",
        data: {
          extra_groups: {
            groups: data.aboutPageExtraGroups.join("|"),
            initial_members: data.aboutPageExtraGroupsInitialMembers,
            order: data.aboutPageExtraGroupsOrder,
            show_description: data.aboutPageExtraGroupsShowDescription,
          },
        },
      });
      this.toasts.success({
        duration: "short",
        data: {
          message: i18n("admin.config_areas.about.toasts.extra_groups_saved"),
        },
      });
    } catch (err) {
      popupAjaxError(err);
    } finally {
      this.args.setGlobalSavingStatus(false);
    }
  }

  <template>
    {{#if @form}}
      {{! Fields of the settings form that renders the card, named after the
          settings; that form saves them. }}
      <@form.Field
        @format="max"
        @name="about_page_extra_groups"
        @showOptional={{false}}
        @title={{i18n "admin.config_areas.about.extra_groups.groups"}}
        @type="custom"
        as |field|
      >
        <field.Control>
          {{! TODO (select-kit-replacement-cleanup) }}
          {{#if this.siteSettings.enable_new_select_controls}}
            <DSelectGroup
              @describedBy={{field.describedBy}}
              @disabled={{field.disabled}}
              @id={{field.id}}
              @invalid={{if field.error true false}}
              @multiple={{true}}
              @onChange={{field.set}}
              @texts={{hash ariaLabel=field.title}}
              @value={{field.value}}
            />
          {{else}}
            {{! TODO (select-kit-replacement-cleanup) }}
            <GroupChooser
              @content={{this.site.groups}}
              @onChange={{field.set}}
              @value={{field.value}}
            />
          {{/if}}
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
        <field.Control @options={{this.orderingOptions}} @variant="static" />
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

      {{#each this.otherSettings as |setting|}}
        <@field @setting={{setting}} />
      {{/each}}
    {{else}}
      <Form @data={{this.data}} @onSubmit={{this.save}} as |form|>
        <form.Field
          @format="large"
          @name="aboutPageExtraGroups"
          @title={{i18n "admin.config_areas.about.extra_groups.groups"}}
          @type="custom"
          as |field|
        >
          <field.Control>
            {{! TODO (select-kit-replacement-cleanup) }}
            {{#if this.siteSettings.enable_new_select_controls}}
              <DSelectGroup
                @describedBy={{field.describedBy}}
                @disabled={{field.disabled}}
                @id={{field.id}}
                @invalid={{if field.error true false}}
                @multiple={{true}}
                @onChange={{field.set}}
                @texts={{hash ariaLabel=field.title}}
                @value={{field.value}}
              />
            {{else}}
              {{! TODO (select-kit-replacement-cleanup) }}
              <GroupChooser
                @content={{this.site.groups}}
                @onChange={{field.set}}
                @value={{field.value}}
              />
            {{/if}}
          </field.Control>
        </form.Field>

        <form.Field
          @description={{i18n
            "admin.config_areas.about.extra_groups.initial_members_description"
          }}
          @format="large"
          @name="aboutPageExtraGroupsInitialMembers"
          @title={{i18n
            "admin.config_areas.about.extra_groups.initial_members"
          }}
          @type="input-number"
          @validation="required"
          as |field|
        >
          <field.Control />
        </form.Field>

        <form.Field
          @format="large"
          @name="aboutPageExtraGroupsOrder"
          @title={{i18n "admin.config_areas.about.extra_groups.order"}}
          @type="select"
          @validation="required"
          as |field|
        >
          <field.Control @options={{this.orderingOptions}} @variant="static" />
        </form.Field>

        <form.Field
          @format="large"
          @name="aboutPageExtraGroupsShowDescription"
          @title={{i18n
            "admin.config_areas.about.extra_groups.show_description"
          }}
          @type="checkbox"
          as |field|
        >
          <field.Control />
        </form.Field>

        <form.Submit
          @disabled={{@globalSavingStatus}}
          @label="admin.config_areas.about.update"
        />
      </Form>
    {{/if}}
  </template>
}
