import ApiKeysNew from "discourse/admin/components/admin-config-areas/api-keys-new";
import AdminDetailPage from "discourse/admin/components/admin-detail-page";

export default <template>
  <AdminDetailPage @className="admin-api-keys" @outlet="admin-api-keys">
    {{#each (array @model) key="@identity" as |model|}}
      <ApiKeysNew
        @generatedApiKey={{model.generatedApiKey}}
        @user={{model.user}}
        @username={{model.username}}
      />
    {{/each}}
  </AdminDetailPage>
</template>
