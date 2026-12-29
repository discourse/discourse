import ApiKeysNew from "discourse/admin/components/admin-config-areas/api-keys-new";

export default <template>
  {{#each (array @model) key="@identity" as |model|}}
    <ApiKeysNew
      @generatedApiKey={{model.generatedApiKey}}
      @user={{model.user}}
      @username={{model.username}}
    />
  {{/each}}
</template>
