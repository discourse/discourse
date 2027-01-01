import AdminPermalinksList from "discourse/admin/components/admin-permalinks-list";

export default <template>
  <AdminPermalinksList @permalinks={{@controller.model}} />
</template>
