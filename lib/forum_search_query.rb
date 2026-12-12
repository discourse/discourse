# frozen_string_literal: true

class ForumSearchQuery
  MAX_QUERY_LENGTH = 500
  MAX_TOPICS = 50
  DEFAULT_TOPICS = 10
  MAX_POST_PAGE = 10

  TopicPage = Data.define(:topics, :has_more)

  def self.topics(
    query:,
    guardian:,
    limit: DEFAULT_TOPICS,
    include_private_messages: false,
    only_requester_private_messages: false
  )
    validate_query!(query)
    limit = Discourse::Utils.exact_integer(limit)
    raise Discourse::InvalidParameters unless limit&.between?(1, MAX_TOPICS)

    results =
      Search.execute(
        query,
        guardian:,
        type_filter: "topic",
        result_limit: limit,
        unique_topics: true,
        exclude_private_messages: !include_private_messages,
        only_requester_private_messages:
          include_private_messages && only_requester_private_messages,
      )
    raise Discourse::InvalidParameters if results.blank?

    TopicPage.new(
      topics: results.posts.filter_map(&:topic),
      has_more: results.more_posts == true || results.more_full_page_results == true,
    )
  end

  def self.posts(
    query:,
    guardian:,
    page: 1,
    include_private_messages: false,
    only_requester_private_messages: false
  )
    validate_query!(query)
    page = Discourse::Utils.exact_integer(page)
    raise Discourse::InvalidParameters unless page&.between?(1, MAX_POST_PAGE)

    results =
      Search.execute(
        query,
        guardian:,
        type_filter: "topic",
        search_type: :full_page,
        page:,
        blurb_length: 300,
        exclude_private_messages: !include_private_messages,
        only_requester_private_messages:
          include_private_messages && only_requester_private_messages,
      )
    raise Discourse::InvalidParameters if results.blank?

    results
  end

  def self.validate_query!(query)
    unless query.is_a?(String) && query.length.between?(1, MAX_QUERY_LENGTH)
      raise Discourse::InvalidParameters
    end
  end
  private_class_method :validate_query!
end
