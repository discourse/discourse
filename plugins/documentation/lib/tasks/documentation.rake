# frozen_string_literal: true

namespace :documentation do
  desc "Parse active doc index topics and populate sidebar sections/links"
  task build_sidebar: :environment do
    next if !SiteSetting.documentation_enabled

    Documentation::Index
      .includes(:category)
      .find_each do |index|
        category = index.category
        puts "Processing category ##{category.id} - #{category.name}"
        Documentation::IndexStructureRefresher.call(params: { category_id: category.id })
        index.reload
        puts " ⮑  Created #{index.sidebar_sections.count} sections and #{index.sidebar_sections.sum { |section| section.sidebar_links.count }} links"
        puts ""
      rescue => e
        puts "Failed to process category ##{category.id}: #{e.message}"
      end
  end
end

task "doc_categories:build_sidebar" => "documentation:build_sidebar"
