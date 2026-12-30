import AiConceptsActivityMap from "./ai-concepts-activity-map.gjs";

// Renders a concept activity map mounted on the admin dashboard. The filters
// come from the mounted preset; the date range from the dashboard.
const AiConceptActivityDashboardCard = <template>
  <AiConceptsActivityMap
    @compact={{true}}
    @data={{@payload}}
    @metric={{@payload.metric}}
  />
</template>;

export default AiConceptActivityDashboardCard;
