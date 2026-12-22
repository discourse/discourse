import DBreadcrumbsItem from "discourse/ui-kit/d-breadcrumbs-item";
import { i18n } from "discourse-i18n";
import BlogThemesList from "../../../../components/blog-themes-list.gjs";

export default <template>
  <DBreadcrumbsItem
    @label={{i18n "blog.admin.themes"}}
    @path="/admin/plugins/blog/themes"
  />
  <BlogThemesList @model={{@model}} />
</template>
