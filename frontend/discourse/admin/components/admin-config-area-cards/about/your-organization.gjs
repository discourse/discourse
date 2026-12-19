import { i18n } from "discourse-i18n";

const AdminConfigAreasAboutYourOrganization = <template>
  <@form.Field
    @format="large"
    @name="companyName"
    @title={{i18n "admin.config_areas.about.company_name"}}
    @type="input"
    as |field|
  >
    <field.Control
      placeholder={{i18n "admin.config_areas.about.company_name_placeholder"}}
    />
  </@form.Field>

  <@form.Field
    @format="large"
    @name="companyURL"
    @title={{i18n "admin.config_areas.about.company_url"}}
    @type="input-url"
    as |field|
  >
    <field.Control
      placeholder={{i18n "admin.config_areas.about.company_url_placeholder"}}
    />
  </@form.Field>
</template>;

export default AdminConfigAreasAboutYourOrganization;
