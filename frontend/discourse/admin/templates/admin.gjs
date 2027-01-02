import AdminFeatureBreadcrumbs from "discourse/admin/components/admin-feature-breadcrumbs";
import bodyClass from "discourse/helpers/body-class";
import hideApplicationFooter from "discourse/helpers/hide-application-footer";
import htmlClass from "discourse/helpers/html-class";

export default <template>
  {{hideApplicationFooter}}
  {{htmlClass "admin-area"}}
  {{bodyClass "admin-interface"}}

  <div class="row">
    <div class="full-width">
      <div class="boxed white admin-content">
        <div class="admin-contents {{@controller.adminContentsClassName}}">
          <AdminFeatureBreadcrumbs />
          {{outlet}}
        </div>
      </div>
    </div>
  </div>
</template>
