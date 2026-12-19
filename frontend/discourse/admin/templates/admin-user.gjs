import DBreadcrumbsContainer from "discourse/ui-kit/d-breadcrumbs-container";

export default <template>
  <div class="d-page-header">
    <DBreadcrumbsContainer />
  </div>
  <section>{{outlet}}</section>
</template>
