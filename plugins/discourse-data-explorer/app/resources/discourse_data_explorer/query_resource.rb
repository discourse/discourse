# frozen_string_literal: true

module DiscourseDataExplorer
  class QueryResource < JsonApiKit::Resource
    namespace "data-explorer"

    scope { Query.where(hidden: false).includes(:tags) }

    attribute :name, :string, writable: true
    attribute :description, :string, writable: true, nullable: true
    attribute :created_at, :datetime
    attribute :last_run_at, :datetime, nullable: true
    attribute(:tags, :array, element_type: :string, writable: true) { it.tag_names }
    attribute(:automatic_tags, :array, element_type: :string) { Query.automatic_tag_names(it.id) }
    attribute :sql, :string, writable: true, readable: :is_admin?.to_proc
    attribute(:param_info, :array, element_type: :hash) do
      it.params.uniq(&:identifier).map(&:to_hash)
    end
    attribute(:is_default, :boolean) { it.id.negative? }

    attribute :dashboard_mountable, :boolean, readable: :is_admin?.to_proc do |query|
      AdminDashboardReportProvider.mountable?(query)
    end

    attribute :dashboard_mounted, :boolean, readable: :is_admin?.to_proc do |query|
      query.dashboard_report.present?
    end

    has_one :user
    has_one :cached_result

    has_many :groups, writable: true

    sort :name
    sort :last_run_at
    sort "user.username"
    default_sort last_run_at: :desc

    anchor :id
    anchor :name
    anchor :last_run_at

    page default: 50

    filter :search do |scope, value|
      pattern = "%#{Query.sanitize_sql_like(value)}%"
      table = Query.arel_table
      scope.where(table[:name].matches(pattern).or(table[:description].matches(pattern)))
    end

    filter :tag do |scope, value|
      scope.filter_by_tags(QueryTag.normalize_all(value))
    end
  end
end
