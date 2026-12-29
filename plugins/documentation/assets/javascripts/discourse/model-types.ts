interface SidebarLink {
  text: string;
  href: string;
  topic_id?: number;
  topic_title?: string;
  custom_title?: boolean;
}

interface SidebarSection {
  id: number;
  text: string;
  full?: true;
  links?: SidebarLink[];
  items?: (
    | (SidebarSection & { type: "section" })
    | (SidebarLink & { type: "link" })
  )[];
}

interface DocEditor {
  id: number;
  username: string;
  name?: string | null;
  avatar_template: string;
}

interface DocEditors {
  users: DocEditor[];
  total_count: number;
}

declare module "discourse/models/category" {
  interface CategoryFields {
    /** Visible sidebar sections. An empty array blocks inheritance from a parent category. */
    doc_category_index?: SidebarSection[] | null;
    doc_sidebar_placement_enabled?: boolean;
    doc_index_section_limit_reached?: boolean;
    doc_index_auto_section_id?: number | null;
    /** Full section tree when the public sidebar omits a saved section. */
    doc_index_editor_sections?: SidebarSection[] | null;
    /** Slots occupied by retained hidden links, keyed by section ID in the admin editor. */
    doc_index_hidden_link_counts?: Record<string, number>;
    doc_index_revision?: string;
  }
}

declare module "discourse/models/post" {
  interface PostFields {
    doc_editors?: DocEditors | null;
  }
}

export {};
