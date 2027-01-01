import AdminConfigAreasAboutForm from "discourse/admin/components/admin-config-areas/about-form";
import AdminPageBreadcrumbs from "discourse/admin/components/admin-page-breadcrumbs";
import DPageHeader from "discourse/ui-kit/d-page-header";
import dBasePath from "discourse/ui-kit/helpers/d-base-path";
import { i18n } from "discourse-i18n";

const AdminConfigAreasAbout = <template>
  <DPageHeader
    @collapseActionsOnMobile={{false}}
    @descriptionLabel={{i18n
      "admin.config.about.header_description"
      (hash basePath=(dBasePath))
    }}
    @hideTabs={{true}}
    @learnMoreUrl="https://meta.discourse.org/t/understanding-and-customizing-the-about-page/332161"
    @titleLabel={{i18n "admin.config.about.title"}}
  >
    <:breadcrumbs>
      <AdminPageBreadcrumbs
        @label={{i18n "admin.config.about.title"}}
        @path="/admin/config/about"
      />
    </:breadcrumbs>
  </DPageHeader>

  <AdminConfigAreasAboutForm @data={{@data}} />
</template>;

export default AdminConfigAreasAbout;
