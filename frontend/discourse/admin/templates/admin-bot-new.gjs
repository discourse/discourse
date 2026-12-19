import AdminBotForm from "discourse/admin/components/admin-bot-form";
import AdminConfigAreaCard from "discourse/admin/components/admin-config-area-card";
import AdminDetailPage from "discourse/admin/components/admin-detail-page";
import BackButton from "discourse/components/back-button";

export default <template>
  <AdminDetailPage @className="admin-bot-new">
    <BackButton
      @label="admin.users.bots.back"
      @models={{array "members" "users" "all-users"}}
      @query={{@model.backQuery}}
      @route="adminFeatures.item.tab"
    />
    <div class="admin-config-area">
      <div class="admin-config-area__primary-content">
        <AdminConfigAreaCard
          @description="admin.users.bots.help"
          @heading="admin.users.bots.new"
        >
          <:content>
            <AdminBotForm
              @apiKeyScopes={{@model.apiKeyScopes}}
              @defaultTrustLevel={{@model.default_trust_level}}
              @nameRequired={{@model.name_required}}
            />
          </:content>
        </AdminConfigAreaCard>
      </div>
    </div>
  </AdminDetailPage>
</template>
