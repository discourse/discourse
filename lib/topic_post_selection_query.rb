# frozen_string_literal: true

class TopicPostSelectionQuery
  DEFAULT_LIMIT = 20
  MAX_LIMIT = 50
  SELECTION_KEYS = {
    "latest" => %i[limit replies_only],
    "earliest" => %i[limit replies_only],
    "post_ids" => %i[post_ids],
    "around_post" => %i[post_number limit],
    "usernames" => %i[usernames limit replies_only],
  }.freeze
  MODES = SELECTION_KEYS.keys.freeze
  OPTION_KEYS = SELECTION_KEYS.values.flatten.uniq.freeze
  REQUIRED_KEYS = {
    "post_ids" => :post_ids,
    "around_post" => :post_number,
    "usernames" => :usernames,
  }.freeze
  Result = Data.define(:topic, :selection_mode, :posts, :visible_stream_size, :selected)

  class InvalidSelection < StandardError
  end

  def self.call(topic_id:, guardian:, selection_mode:, **options)
    topic_id = Discourse::Utils.exact_integer(topic_id)
    options = options.compact
    %i[limit post_number].each do |key|
      options[key] = Discourse::Utils.exact_integer(options[key]) if options.key?(key)
    end
    if options[:post_ids].is_a?(Array)
      options[:post_ids] = options[:post_ids].map { |id| Discourse::Utils.exact_integer(id) }
    end
    validate_selection!(topic_id, selection_mode, options)

    topic = Topic.with_deleted.find_by(id: topic_id)
    return unless topic && guardian.can_see?(topic)

    yield topic if block_given?

    limit = options.fetch(:limit, DEFAULT_LIMIT)
    stream_size = nil
    case selection_mode
    when "post_ids"
      selected_ids = options.fetch(:post_ids)
      posts = posts_for_ids(topic, selected_ids, guardian)
    when "around_post"
      posts = posts_around(topic, options.fetch(:post_number), limit, guardian)
    else
      stream_size, selected_ids = stream_selection(topic, selection_mode, options, limit, guardian)
      posts = posts_for_ids(topic, selected_ids, guardian)
    end
    Result.new(
      topic:,
      selection_mode:,
      posts:,
      visible_stream_size: stream_size,
      selected: selected_ids&.length || posts.length,
    )
  end

  def self.validate_selection!(topic_id, mode, options)
    allowed_keys = SELECTION_KEYS[mode]
    required_key = REQUIRED_KEYS[mode]
    if !positive_integer?(topic_id) || !allowed_keys || (options.keys - allowed_keys).present? ||
         (required_key && !options.key?(required_key))
      raise InvalidSelection
    end

    options.each do |key, value|
      valid =
        case key
        when :limit
          positive_integer?(value) && value <= MAX_LIMIT
        when :post_ids
          bounded_array?(value) && value.all? { |id| positive_integer?(id) }
        when :post_number
          positive_integer?(value)
        when :usernames
          bounded_array?(value) &&
            value.all? { |name| name.is_a?(String) && name.length.between?(1, 60) }
        when :replies_only
          value == true || value == false
        end
      raise InvalidSelection unless valid
    end
  end
  private_class_method :validate_selection!

  def self.positive_integer?(value)
    value.is_a?(Integer) && value.positive?
  end
  private_class_method :positive_integer?

  def self.bounded_array?(value)
    value.is_a?(Array) && value.length.between?(1, MAX_LIMIT)
  end
  private_class_method :bounded_array?

  def self.stream_selection(topic, mode, options, limit, guardian)
    view_options = { limit: 1, include_suggested: false, include_related: false }
    view_options[:username_filters] = options.fetch(:usernames) if mode == "usernames"
    topic_view = TopicView.new(topic, guardian.user, view_options)
    posts = guardian.filter_hidden_posts(topic_view.filtered_posts, category: topic.category)
    stream_size = posts.count
    posts = posts.where("posts.post_number > 1") if options[:replies_only]
    selected_ids =
      if mode == "latest"
        posts.reorder(sort_order: :desc).limit(limit).pluck(:id).reverse
      else
        posts.reorder(sort_order: :asc).limit(limit).pluck(:id)
      end
    [stream_size, selected_ids]
  end
  private_class_method :stream_selection

  def self.posts_around(topic, post_number, limit, guardian)
    view =
      TopicView.new(
        topic,
        guardian.user,
        post_number:,
        limit:,
        include_suggested: false,
        include_related: false,
      )
    visible_posts(view.posts, topic, guardian).first(limit)
  end
  private_class_method :posts_around

  def self.posts_for_ids(topic, post_ids, guardian)
    return [] if post_ids.empty?

    view =
      TopicView.new(
        topic,
        guardian.user,
        post_ids:,
        limit: MAX_LIMIT,
        include_suggested: false,
        include_related: false,
      )
    posts = visible_posts(view.posts, topic, guardian).index_by(&:id)
    post_ids.filter_map { |id| posts[id] }
  end
  private_class_method :posts_for_ids

  def self.visible_posts(posts, topic, guardian)
    posts.select do |post|
      post.association(:topic).target = topic
      guardian.can_see?(post)
    end
  end
  private_class_method :visible_posts
end
