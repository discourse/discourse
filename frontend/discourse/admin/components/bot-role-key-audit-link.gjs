import { hash } from "@ember/helper";
import { LinkTo } from "@ember/routing";

export default <template>
  <LinkTo
    @query={{hash
      created_by_id=@audit.created_by_id
      created_from=@audit.created_from
      created_through=@audit.created_through
      username=null
    }}
    @route="adminApiKeys.index"
  >{{yield}}</LinkTo>
</template>
