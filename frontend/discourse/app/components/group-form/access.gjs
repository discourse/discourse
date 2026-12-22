import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import PluginOutlet from "discourse/components/plugin-outlet";
import lazyHash from "discourse/helpers/lazy-hash";
import { GROUP_VISIBILITY_LEVELS } from "discourse/lib/constants";
import AssociatedGroup from "discourse/models/associated-group";
import ListSetting from "discourse/select-kit/components/list-setting";
import { i18n } from "discourse-i18n";

const ALIAS_LEVELS = [
  { key: "nobody", value: 0 },
  { key: "only_admins", value: 1 },
  { key: "mods_and_admins", value: 2 },
  { key: "members_mods_and_admins", value: 3 },
  { key: "owners_mods_and_admins", value: 4 },
  { key: "everyone", value: 99 },
];

export default class GroupFormAccess extends Component {
  @service currentUser;
  @service site;
  @service siteSettings;

  @tracked associatedGroups;

  aliasLevels = ALIAS_LEVELS.map(({ key, value }) => ({
    name: i18n(`groups.alias_levels.${key}`),
    value,
  }));

  visibilityLevels = Object.entries(GROUP_VISIBILITY_LEVELS).map(
    ([key, value]) => ({
      name: i18n(`admin.groups.manage.interaction.visibility_levels.${key}`),
      value,
    })
  );

  constructor() {
    super(...arguments);

    if (this.site.can_associate_groups) {
      AssociatedGroup.list().then((groups) => (this.associatedGroups = groups));
    }
  }

  /**
   * Joining freely or by request needs a group that users can see, so the
   * restricted levels are only offered to invite-only groups.
   */
  get groupVisibilityLevels() {
    if (this.args.transientData.join_method === "invite") {
      return this.visibilityLevels;
    }

    return this.visibilityLevels.filter(
      ({ value }) => value <= GROUP_VISIBILITY_LEVELS.logged_on_users
    );
  }

  get membersVisibilityHelpText() {
    if (
      this.args.transientData.members_visibility_level !==
      GROUP_VISIBILITY_LEVELS.public
    ) {
      return i18n(
        "admin.groups.manage.interaction.members_visibility_levels.description"
      );
    }
  }

  get showIncomingEmail() {
    return this.siteSettings.email_in && this.currentUser.admin;
  }

  @action
  setLevel(value, { set, name }) {
    return set(name, Number(value));
  }

  <template>
    <@form.Section ...attributes>
      <@form.Field
        @helpText={{i18n
          "admin.groups.manage.interaction.visibility_levels.description"
        }}
        @name="visibility_level"
        @onSet={{this.setLevel}}
        @showOptional={{false}}
        @title={{i18n
          "admin.groups.manage.interaction.visibility_levels.title"
        }}
        @type="select"
        as |field|
      >
        <field.Control @includeNone={{false}} as |select|>
          {{#each this.groupVisibilityLevels as |level|}}
            <select.Option @value={{level.value}}>{{level.name}}</select.Option>
          {{/each}}
        </field.Control>
      </@form.Field>

      <@form.Field
        @helpText={{this.membersVisibilityHelpText}}
        @name="members_visibility_level"
        @onSet={{this.setLevel}}
        @showOptional={{false}}
        @title={{i18n
          "admin.groups.manage.interaction.members_visibility_levels.title"
        }}
        @type="select"
        as |field|
      >
        <field.Control @includeNone={{false}} as |select|>
          {{#each this.visibilityLevels as |level|}}
            <select.Option @value={{level.value}}>{{level.name}}</select.Option>
          {{/each}}
        </field.Control>
      </@form.Field>

      <@form.Field
        @name="mentionable_level"
        @onSet={{this.setLevel}}
        @showOptional={{false}}
        @title={{i18n "groups.alias_levels.mentionable"}}
        @type="select"
        as |field|
      >
        <field.Control @includeNone={{false}} as |select|>
          {{#each this.aliasLevels as |level|}}
            <select.Option @value={{level.value}}>{{level.name}}</select.Option>
          {{/each}}
        </field.Control>
      </@form.Field>

      <@form.Field
        @name="messageable_level"
        @onSet={{this.setLevel}}
        @showOptional={{false}}
        @title={{i18n "groups.alias_levels.messageable"}}
        @type="select"
        as |field|
      >
        <field.Control @includeNone={{false}} as |select|>
          {{#each this.aliasLevels as |level|}}
            <select.Option @value={{level.value}}>{{level.name}}</select.Option>
          {{/each}}
        </field.Control>
      </@form.Field>

      <PluginOutlet
        @name="groups-interaction-custom-options"
        @outletArgs={{lazyHash
          form=@form
          model=@group
          transientData=@transientData
        }}
      />

      <@form.Field
        @description={{i18n
          "admin.groups.manage.membership.automatic_membership_email_domains"
        }}
        @format="full"
        @helpText={{i18n
          "admin.groups.manage.membership.automatic_membership_email_domains_instructions"
        }}
        @name="automatic_membership_email_domains"
        @showOptional={{false}}
        @title={{i18n "groups.form.automatic_joining"}}
        @type="custom"
        as |field|
      >
        <field.Control>
          <ListSetting
            class="group-form__email-domains"
            @choices={{field.value}}
            @nameProperty={{null}}
            @onChange={{field.set}}
            @options={{hash allowAny=true}}
            @settingName="name"
            @value={{field.value}}
            @valueProperty={{null}}
          />
        </field.Control>
      </@form.Field>

      {{#if this.site.can_associate_groups}}
        <@form.Field
          @description={{i18n
            "admin.groups.manage.membership.automatic_membership_associated_groups"
          }}
          @format="full"
          @name="associated_group_ids"
          @showOptional={{false}}
          @title={{i18n "groups.form.associated_groups"}}
          @type="custom"
          as |field|
        >
          <field.Control>
            <ListSetting
              class="group-form__associated-groups"
              @choices={{this.associatedGroups}}
              @nameProperty="label"
              @onChange={{field.set}}
              @settingName="name"
              @value={{field.value}}
              @valueProperty="id"
            />
          </field.Control>
        </@form.Field>
      {{/if}}

      <PluginOutlet
        @name="groups-form-membership-below-automatic"
        @outletArgs={{lazyHash
          form=@form
          model=@group
          transientData=@transientData
        }}
      />

      {{#if this.showIncomingEmail}}
        <@form.Field
          @helpText={{i18n
            "admin.groups.manage.interaction.incoming_email_tooltip"
          }}
          @name="incoming_email"
          @placeholder={{i18n
            "admin.groups.manage.interaction.incoming_email_placeholder"
          }}
          @showOptional={{false}}
          @title={{i18n "admin.groups.manage.interaction.incoming_email"}}
          @type="input"
          as |field|
        >
          <field.Control />
        </@form.Field>

        <PluginOutlet
          @name="group-email-in"
          @outletArgs={{lazyHash
            form=@form
            model=@group
            transientData=@transientData
          }}
        />
      {{/if}}
    </@form.Section>
  </template>
}
