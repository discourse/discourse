# frozen_string_literal: true

class TopicListingQuery
  VIEWS = %w[filtered top hot].freeze
  TOP_PERIODS = %w[daily weekly monthly quarterly yearly all].freeze
  MAX_RESULTS = 50
  DEFAULT_LIMIT = 30
  DEFAULT_PER_PAGE = 20
  MAX_FILTER_LENGTH = 1_000
  MAX_OFFSET = 9_223_372_036_854_775_807

  Page = Data.define(:topics, :top_period, :has_more)

  class InvalidFilter < StandardError
    attr_reader :reason

    def initialize(reason)
      @reason = reason
      super(reason.to_s)
    end
  end

  def self.latest(guardian:, limit: DEFAULT_LIMIT)
    limit = Discourse::Utils.exact_integer(limit)
    raise Discourse::InvalidParameters unless limit&.between?(1, MAX_RESULTS)

    TopicQuery.new(guardian.user, guardian:, per_page: limit).list_latest.topics
  end

  def self.filter(
    guardian:,
    view: "filtered",
    filter: nil,
    top_period: nil,
    page: 0,
    per_page: DEFAULT_PER_PAGE
  )
    page = Discourse::Utils.exact_integer(page)
    per_page = Discourse::Utils.exact_integer(per_page)
    if VIEWS.exclude?(view) || (!top_period.nil? && TOP_PERIODS.exclude?(top_period)) ||
         (!filter.nil? && (!filter.is_a?(String) || filter.length > MAX_FILTER_LENGTH)) || !page ||
         page.negative? || !per_page&.between?(1, MAX_RESULTS) || (page + 1) * per_page > MAX_OFFSET
      raise Discourse::InvalidParameters
    end

    filter = filter&.strip
    raise InvalidFilter.new(:filter_required) if view == "filtered" && filter.blank?
    raise InvalidFilter.new(:filter_only_for_filtered_view) if view != "filtered" && filter.present?
    raise InvalidFilter.new(:top_period_only_for_top_view) if view != "top" && top_period

    period = view == "hot" ? "daily" : (top_period || "weekly" if view == "top")
    topics = topic_page(guardian, page:, per_page:, filter:, period:)
    next_page = topic_page(guardian, page: (page + 1) * per_page, per_page: 1, filter:, period:)

    Page.new(topics:, top_period: period, has_more: next_page.present?)
  end

  def self.topic_page(guardian, page:, per_page:, filter:, period:)
    query =
      TopicQuery.new(
        guardian.user,
        guardian:,
        page:,
        per_page:,
        q: filter,
        include_filter_option_info: false,
      )
    list = period ? query.list_top_for(period.to_sym) : query.list_filter
    list.topics
  end
  private_class_method :topic_page
end
