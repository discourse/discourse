# frozen_string_literal: true

module DiscourseDataExplorer
  class QueryVersion < ActiveRecord::Base
    self.table_name = "data_explorer_query_versions"

    MAX_PER_QUERY = 30
    DEFINITION_ATTRIBUTES = %w[name description sql].freeze

    belongs_to :query, class_name: "DiscourseDataExplorer::Query"
    belongs_to :user, optional: true
  end
end

# == Schema Information
#
# Table name: data_explorer_query_versions
#
#  id             :bigint           not null, primary key
#  description    :text
#  name           :string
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
