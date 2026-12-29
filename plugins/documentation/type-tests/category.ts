import type { CategoryFields } from "discourse/models/category";

declare const category: CategoryFields;
category.doc_category_index?.[0]?.text satisfies string | undefined;
category.doc_sidebar_placement_enabled satisfies boolean | undefined;
category.doc_index_section_limit_reached satisfies boolean | undefined;
category.doc_index_auto_section_id satisfies number | null | undefined;
category.doc_index_editor_sections?.[0]?.id satisfies number | undefined;
category.doc_index_hidden_link_counts?.["1"] satisfies number | undefined;
category.doc_index_revision satisfies string | undefined;
// @ts-expect-error Sidebar revisions are opaque strings.
category.doc_index_revision = 1;
