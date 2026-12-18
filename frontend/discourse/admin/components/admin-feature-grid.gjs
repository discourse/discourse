import AdminFeatureCard from "discourse/admin/components/admin-feature-card";

const AdminFeatureGrid = <template>
  <div class="admin-feature-grid">
    {{#each @items key="id" as |item|}}
      <AdminFeatureCard
        @hideModeratorBadge={{@hideModeratorBadge}}
        @item={{item}}
        @matches={{if @matchesFor (@matchesFor item)}}
        @sectionId={{@sectionId}}
      />
    {{/each}}
  </div>
</template>;

export default AdminFeatureGrid;
