import SiteSetting from "discourse/admin/components/site-setting";

// The dense list of setting rows, shared by All settings and the feature
// tabs' lists, so the row style is chosen in one place: FormKit horizontal
// rows (HR1). Each of `@groups` (`{ key, name, siteSettings }`) gets a
// subheading when it has a name. The caller owns the `.form-horizontal.settings`
// container around it.
const AdminSiteSettingsList = <template>
  {{#each @groups key="key" as |group|}}
    {{#if group.name}}
      <div class="form-kit__section-header" data-subheading={{group.key}}>
        <h2
          class="form-kit__section-title admin-site-settings-list__subheading"
        >
          {{group.name}}
        </h2>
      </div>
    {{/if}}
    {{#each group.siteSettings as |setting|}}
      <SiteSetting @formKitRows={{true}} @setting={{setting}} />
    {{/each}}
  {{/each}}
</template>;

export default AdminSiteSettingsList;
