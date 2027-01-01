import AdminDetailPage from "discourse/admin/components/admin-detail-page";
import AdminUserFieldsForm from "discourse/admin/components/admin-user-fields-form";
import BackButton from "discourse/components/back-button";

const TAB = ["members", "user-fields", "user-fields"];

export default <template>
  <AdminDetailPage @className="admin-user_fields user-fields">
    <BackButton
      @label="admin.user_fields.back"
      @models={{TAB}}
      @route="adminFeatures.item.tab"
    />
    <div class="admin-config-area user-field">
      <div class="admin-config-area__primary-content">
        <div class="admin-config-area-card">
          <AdminUserFieldsForm @userField={{@model}} />
        </div>
      </div>
    </div>
  </AdminDetailPage>
</template>
