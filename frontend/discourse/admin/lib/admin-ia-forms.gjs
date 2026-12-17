// Spike: purpose-built forms for a tab, by `item/tab`. A form that `embedsPage`
// is today's page form moved into the tab: it replaces the tab's common
// settings and its "open today's page" button. Every setting stays reachable
// from the tab's link to All settings.
import AdminAboutYourSiteForm from "discourse/admin/components/admin-about-your-site-form";
import AdminAreaSettings from "discourse/admin/components/admin-area-settings";
import AdminHeatPresets from "discourse/admin/components/admin-heat-presets";

const areaForm = (area) => <template>
  <AdminAreaSettings @area={{area}} @showBreadcrumb={{false}} />
</template>;

export const ADMIN_IA_FORMS = {
  "about-your-site/general": {
    component: AdminAboutYourSiteForm,
    embedsPage: true,
  },
  "about-your-site/legal": { component: areaForm("legal"), embedsPage: true },
  "about-your-site/site-admin": {
    component: areaForm("site_admin"),
    embedsPage: true,
  },
  "discussion/posting": { component: AdminHeatPresets },
};
