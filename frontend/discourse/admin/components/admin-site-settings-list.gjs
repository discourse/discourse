import SiteSetting from "discourse/admin/components/site-setting";

// The dense list of setting rows, shared by All settings and the feature
// tabs' lists, so the row style is chosen in one place. Each of `@groups`
// (`{ key, name, siteSettings }`) gets a subheading when it has a name. The
// caller owns the `.form-horizontal.settings` container around it.
const AdminSiteSettingsList = <template>
  {{#each @groups key="key" as |group|}}
    {{#if group.name}}
      {{#if @formKitRows}}
        <div class="form-kit__section-header" data-subheading={{group.key}}>
          <h2 class="form-kit__section-title">{{group.name}}</h2>
        </div>
      {{else}}
        <h3
          class="admin-site-settings-list__subheading"
          data-subheading={{group.key}}
        >{{group.name}}</h3>
      {{/if}}
    {{/if}}
    {{#each group.siteSettings as |setting|}}
      <SiteSetting @formKitRows={{@formKitRows}} @setting={{setting}} />
    {{/each}}
  {{/each}}
</template>;

export default AdminSiteSettingsList;
