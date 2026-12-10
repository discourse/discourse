# frozen_string_literal: true

Fabricator(:documentation_sidebar_section, class_name: "Documentation::SidebarSection") do
  index { Fabricate(:documentation_index) }
  title { sequence(:title) { |n| "Section Title #{n}" } }
  position { sequence(:position) { |n| n } }
end
