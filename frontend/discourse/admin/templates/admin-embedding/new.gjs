import AdminEmbeddingHostForm from "discourse/admin/components/admin-embedding-host-form";

export default <template>
  <AdminEmbeddingHostForm @onCreated={{@controller.addHost}} />
</template>
