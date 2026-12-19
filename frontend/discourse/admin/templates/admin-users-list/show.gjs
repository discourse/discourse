import AdminUsersList from "discourse/admin/components/admin-users-list";

export default <template>
  <AdminUsersList @state={{@controller.list}} />
</template>
