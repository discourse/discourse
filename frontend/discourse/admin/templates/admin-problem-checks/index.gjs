import ProblemChecksList from "discourse/admin/components/admin-config-areas/problem-checks-list";

export default <template>
  <ProblemChecksList
    @onChange={{@controller.refresh}}
    @problemChecks={{@model}}
  />
</template>
