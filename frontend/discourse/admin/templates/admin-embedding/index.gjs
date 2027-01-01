import EmbeddingHosts from "discourse/admin/components/admin-config-areas/embedding-hosts";

export default <template>
  <EmbeddingHosts @embedding={{@controller.embedding}} />
</template>
