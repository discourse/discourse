import AdminDetailPage from "discourse/admin/components/admin-detail-page";

export default <template>
  <AdminDetailPage @className="admin-customize-themes">
    {{outlet}}
  </AdminDetailPage>
</template>
