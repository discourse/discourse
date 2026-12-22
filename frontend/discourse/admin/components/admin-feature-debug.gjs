import AdminConfigAreaCard from "discourse/admin/components/admin-config-area-card";
import AdminFeatureToggle from "discourse/admin/components/admin-feature-toggle";
import getURL from "discourse/lib/get-url";
import DButton from "discourse/ui-kit/d-button";
import { i18n } from "discourse-i18n";

// Spike: Developer › Debug, one card per tool that leaves the admin (safe
// mode, Sidekiq, Logster). Sidekiq isn't an Ember route, so its link is a
// raw link (a full page load). Safe mode's card also switches whether members can
// use it (`enable_safe_mode`), with the shared feature switch.
const AdminFeatureDebug = <template>
  <div class="admin-feature-debug">
    <AdminConfigAreaCard
      class="admin-feature-debug__safe-mode"
      @description="admin.new_navigation.debug.safe_mode.description"
      @heading="admin.new_navigation.debug.safe_mode.title"
    >
      <:headerAction>
        <AdminFeatureToggle
          @name={{i18n "admin.new_navigation.debug.safe_mode.title"}}
          @setting="enable_safe_mode"
        />
      </:headerAction>
      <:content>
        <DButton
          class="btn-default"
          @href={{getURL "/safe-mode"}}
          @label="admin.new_navigation.debug.safe_mode.open"
        />
      </:content>
    </AdminConfigAreaCard>
    <AdminConfigAreaCard
      class="admin-feature-debug__background-jobs"
      @description="admin.new_navigation.debug.background_jobs.description"
      @heading="admin.new_navigation.debug.background_jobs.title"
    >
      <:content>
        <DButton
          class="btn-default raw-link"
          @href={{getURL "/sidekiq"}}
          @label="admin.new_navigation.debug.background_jobs.open"
        />
      </:content>
    </AdminConfigAreaCard>
    <AdminConfigAreaCard
      class="admin-feature-debug__error-logs"
      @description="admin.new_navigation.debug.error_logs.description"
      @heading="admin.new_navigation.debug.error_logs.title"
    >
      <:content>
        <DButton
          class="btn-default"
          @href={{getURL "/logs"}}
          @label="admin.new_navigation.debug.error_logs.open"
        />
      </:content>
    </AdminConfigAreaCard>
  </div>
</template>;

export default AdminFeatureDebug;
