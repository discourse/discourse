import AdminFeatureCard from "discourse/admin/components/admin-feature-card";

const AdminFeatureGrid = <template>
  <div class="admin-feature-grid">
    {{#each @items as |item|}}
      <AdminFeatureCard
        @hideModeratorBadge={{@hideModeratorBadge}}
        @item={{item}}
        @sectionId={{@sectionId}}
      />
    {{/each}}
  </div>
</template>;

export default AdminFeatureGrid;
