import type User from "discourse/models/user";
import DUserInfo from "discourse/ui-kit/d-user-info";

declare const user: User;

const Positives = <template>
  <DUserInfo @user={{user}} />
  <DUserInfo
    class="x"
    @headingLevel={{2}}
    @includeLink={{false}}
    @showStatus={{true}}
    @size="medium"
    @user={{user}}
  >details</DUserInfo>
</template>;

export default Positives;
