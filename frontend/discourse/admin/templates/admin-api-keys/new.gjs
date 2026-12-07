import { array } from "@ember/helper";
import ApiKeysNew from "discourse/admin/components/admin-config-areas/api-keys-new";

export default <template>
  {{#each (array @model) key="@identity" as |model|}}
    <ApiKeysNew @user={{model.user}} @username={{model.username}} />
  {{/each}}
</template>
