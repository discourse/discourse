import { withPluginApi } from "discourse/lib/plugin-api";
import AdminReportEmotion from "discourse/plugins/discourse-ai/discourse/components/admin-report-emotion";
import AdminReportConceptActivity, {
  DASHBOARD_SOURCE,
} from "../components/admin-report-concept-activity.gjs";
import AdminReportSentimentAnalysis from "../components/admin-report-sentiment-analysis.gjs";
import AiConceptActivityDashboardCard from "../components/ai-concept-activity-dashboard-card.gjs";

export default {
  name: "discourse-ai-admin-reports",

  initialize(container) {
    const currentUser = container.lookup("service:current-user");
    if (!currentUser || !currentUser.staff) {
      return;
    }

    withPluginApi((api) => {
      api.registerReportModeComponent("emotion", AdminReportEmotion);
      api.registerReportModeComponent(
        "sentiment_analysis",
        AdminReportSentimentAnalysis
      );
      api.registerReportModeComponent(
        "concept_activity",
        AdminReportConceptActivity
      );
      api.registerAdminDashboardReportRenderer(
        DASHBOARD_SOURCE,
        AiConceptActivityDashboardCard
      );

      api.registerValueTransformer(
        "admin-reports-show-query-params",
        ({ value }) => {
          return [...value, "selectedChart"];
        }
      );
    });
  },
};
