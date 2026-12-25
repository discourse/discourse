# frozen_string_literal: true

module DiscourseDataExplorer
  class QueryVersion < ActiveRecord::Base
    self.table_name = "data_explorer_query_versions"

    MAX_PER_QUERY = 30
    DEFINITION_ATTRIBUTES = %w[name description sql].freeze

    belongs_to :query, class_name: "DiscourseDataExplorer::Query"
    belongs_to :user, optional: true

    # Counts a run against the definition that ran, which is the latest version.
    def self.record_run(query_id)
      where(query_id:).order(version_number: :desc).limit(1).update_all("run_count = run_count + 1")
    end
  end
end

# == Schema Information
#
# Table name: data_explorer_query_versions
#
#  id             :bigint           not null, primary key
#  description    :text
#  name           :string
#  run_count      :integer          default(0), not null
#  sql            :text             not null
#  version_number :integer          not null
#  created_at     :datetime         not null
#  query_id       :bigint           not null
#  user_id        :integer
#
# Indexes
#
#  idx_data_explorer_query_versions_on_query_version  (query_id,version_number) UNIQUE
#
