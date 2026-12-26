import AdminHistory from "discourse/admin/components/admin-history";
import AdminRecentActivityHeader from "discourse/admin/components/admin-recent-activity-header";

export default <template>
  <AdminRecentActivityHeader @showClearHistory={{true}} />
  <AdminHistory />
</template>
