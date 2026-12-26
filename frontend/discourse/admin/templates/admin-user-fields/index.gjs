import UserFields from "discourse/admin/components/admin-config-areas/user-fields";

export default <template>
  <UserFields @userFields={{@controller.model}} />
</template>
