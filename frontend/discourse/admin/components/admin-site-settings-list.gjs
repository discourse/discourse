import SiteSetting from "discourse/admin/components/site-setting";

// The dense list of setting rows, shared by All settings and the pages that
// list an area's or a plugin's settings. Each of `@groups`
// (`{ key, name, siteSettings }`) gets a subheading when it has a name. The
// caller owns the `.form-horizontal.settings` container around it.
const AdminSiteSettingsList = <template>
  {{#each @groups key="key" as |group|}}
    {{#if group.name}}
      <div class="form-kit__section-header" data-subheading={{group.key}}>
        <h2 class="form-kit__section-title">
          {{group.name}}
        </h2>
      </div>
    {{/if}}
    {{#each group.siteSettings as |setting|}}
      <SiteSetting @formKitRows={{@formKitRows}} @setting={{setting}} />
    {{/each}}
  {{/each}}
</template>;

export default AdminSiteSettingsList;
