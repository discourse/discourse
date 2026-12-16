# frozen_string_literal: true

class PostSerializer < BasicPostSerializer
  # To pass in additional information we might need
  INSTANCE_VARS = %i[
    parent_post
    add_raw
    add_title
    single_post_link_counts
    draft_sequence
    post_actions
    all_post_actions
    add_excerpt
    notice_created_by_users
    ignored_user_like_counts
    base_can_act_opts
    post_ids_replying_to_non_visible_post_types
  ]

  INSTANCE_VARS.each { |v| public_send(:attr_accessor, v) }

  attributes :post_number,
             :post_type,
             :posts_count,
             :updated_at,
             :reply_count,
             :reply_to_post_number,
             :quote_count,
             :incoming_link_count,
             :reads,
             :readers_count,
             :score,
             :yours,
             :topic_id,
             :topic_slug,
             :topic_title,
             :topic_html_title,
             :category_id,
             :display_username,
             :primary_group_name,
             :flair_name,
             :flair_url,
             :flair_bg_color,
             :flair_color,
             :flair_group_id,
             :badges_granted,
             :version,
             :can_edit,
             :can_delete,
             :can_permanently_delete,
             :can_recover,
             :can_see_hidden_post,
             :can_wiki,
             :link_counts,
             :read,
             :user_title,
             :title_is_group,
             :reply_to_user,
             :bookmarked,
             :bookmark_reminder_at,
             :bookmark_id,
             :bookmark_name,
             :bookmark_auto_delete_preference,
             :raw,
             :actions_summary,
             :moderator?,
             :admin?,
             :staff?,
             :group_moderator,
             :user_id,
             :draft_sequence,
             :hidden,
             :hidden_reason_id,
             :trust_level,
             :deleted_at,
             :deleted_by,
             :user_deleted,
             :edit_reason,
             :can_view_edit_history,
             :wiki,
             :user_custom_fields,
             :static_doc,
             :via_email,
             :is_auto_generated,
             :action_code,
             :action_code_who,
             :action_code_path,
             :notice,
             :notice_created_by_user,
             :last_wiki_edit,
             :locked,
             :excerpt,
             :truncated,
             :reviewable_id,
             :reviewable_score_count,
             :reviewable_score_pending_count,
             :user_suspended,
             :user_locale,
             :user_status,
             :mentioned_users,
             :post_url,
             :post_localizations_count,
             :can_localize_post,
             :locale,
             :is_localized,
             :language,
             :localization_outdated,
             :localized_oneboxes,
             :video_assets

  def initialize(object, opts)
    super(object, opts)

    PostSerializer::INSTANCE_VARS.each do |name|
      public_send("#{name}=", opts[name]) if opts.include? name
    end
  end

  def post_url
    object&.url
  end

  def topic_slug
    topic&.slug
  end

  def include_topic_title?
    @add_title
  end

  def include_topic_html_title?
    @add_title
  end

  def include_category_id?
    @add_title
  end

  def include_excerpt?
    @add_excerpt
  end

  def include_truncated?
    @add_excerpt
  end

  def truncated
    true
  end

  def topic_title
    ContentLocalization.translated_topic_title(topic, scope) || topic&.title
  end

  def topic_html_title
    ContentLocalization.translated_topic_fancy_title(topic, scope) || topic&.fancy_title
  end

  def excerpt
    translated_cooked = ContentLocalization.translated_post_cooked(object, scope)
    return object.excerpt if !translated_cooked

    Post.excerpt(translated_cooked, nil, post: object)
  end

  def posts_count
    topic&.posts_count
  end

  def category_id
    topic&.category_id
  end

  def moderator?
    !!object&.user&.moderator?
  end

  def admin?
    !!object&.user&.admin?
  end

  def staff?
    !!object&.user&.staff?
  end

  def group_moderator
    !!@group_moderator
  end

  def include_group_moderator?
    @group_moderator ||=
      if @topic_view
        @topic_view.category_group_moderator_user_ids.include?(object.user_id)
      else
        object&.user&.guardian&.is_category_group_moderator?(object&.topic&.category)
      end
  end

  def yours
    scope.user == object.user
  end

  def can_edit
    scope.can_edit?(object)
  end

  def can_delete
    scope.can_delete?(object)
  end

  def can_permanently_delete
    true
  end

  def include_can_permanently_delete?
    SiteSetting.can_permanently_delete && scope.is_admin? && object.deleted_at
  end

  def can_recover
    scope.can_recover_post?(object)
  end

  def can_see_hidden_post
    scope.can_see_hidden_post?(object)
  end

  def can_wiki
    scope.can_wiki?(object)
  end

  def display_username
    object.user&.name
  end

  def primary_group_name
    return nil unless object.user && object.user.primary_group_id

    if @topic_view
      @topic_view.primary_group_names[object.user.primary_group_id]
    else
      object.user.primary_group.name if object.user.primary_group
    end
  end

  def flair_name
    object.user&.flair_group&.name
  end

  def flair_url
    object.user&.flair_group&.flair_url
  end

  def flair_bg_color
    object.user&.flair_group&.flair_bg_color
  end

  def flair_color
    object.user&.flair_group&.flair_color
  end

  def flair_group_id
    object.user&.flair_group_id
  end

  def badges_granted
    return [] unless SiteSetting.enable_badges && SiteSetting.show_badges_in_post_header

    if @topic_view
      user_badges = @topic_view.post_user_badges[object.id] || []
    else
      user_badges = UserBadge.for_post_header_badges([object])
    end

    user_badges.map { |user_badge| BasicUserBadgeSerializer.new(user_badge, scope: scope).as_json }
  end

  def link_counts
    return @single_post_link_counts if @single_post_link_counts.present?

    # TODO: This could be better, just porting the old one over
    @topic_view.link_counts[object.id].map do |link|
      result = {}
      result[:url] = link[:url]
      result[:internal] = link[:internal]
      result[:reflection] = link[:reflection]
      result[:title] = link[:title] if link[:title].present?
      result[:clicks] = link[:clicks] || 0
      result
    end
  end

  def localized_oneboxes
    @topic_view.localized_oneboxes[object.id]
  end

  def include_localized_oneboxes?
    SiteSetting.content_localization_enabled && @topic_view.present? &&
      ContentLocalization.automatically_translate?(scope) &&
      @topic_view.localized_oneboxes[object.id].present?
  end

  def video_assets
    @serialized_video_assets ||=
      post_video_assets_records.map do |asset|
        VideoAssetSerializer.new(asset, scope: scope, root: false).as_json
      end
  end

  def include_video_assets?
    post_video_assets_records.present?
  end

  def post_video_assets_records
    return @post_video_assets_records if defined?(@post_video_assets_records)
    return @post_video_assets_records = [] if object.hidden? && !scope.can_see_hidden_post?(object)

    assets =
      if @topic_view.present?
        @topic_view.post_video_assets[object.id] || []
      elsif object.cooked&.include?("video-placeholder-container")
        upload_ids =
          UploadReference.where(target_type: "Post", target_id: object.id).pluck(:upload_id)
        if upload_ids.empty?
          []
        else
          VideoAsset
            .active
            .where(upload_id: upload_ids)
            .includes(:upload, :poster_upload, :video_provider, :video_tracks)
            .to_a
        end
      else
        []
      end

    # A post can refer to a video kept for another post, one its reader may not see.
    @post_video_assets_records =
      assets.select do |asset|
        post_id = asset.upload.access_control_post_id
        post_id.blank? || post_id == object.id || scope.can_see_upload?(asset.upload)
      end
  end

  def read
    @topic_view.read?(object.post_number)
  end

  def score
    object.score || 0
  end

  def user_title
    object&.user&.title
  end

  def title_is_group
    object&.user&.title == object.user&.primary_group&.title
  end

  def include_title_is_group?
    object&.user&.title.present?
  end

  def trust_level
    object&.user&.trust_level
  end

  def reply_to_user
    BasicUserSerializer.new(object.reply_to_user, root: false).as_json
  end

  def deleted_by
    BasicUserSerializer.new(object.deleted_by, root: false).as_json
  end

  def include_deleted_by?
    scope.is_staff? && object.deleted_by.present?
  end

  # Helper function to decide between #post_actions and @all_post_actions
  def actions
    return post_actions if post_actions.present?
    return all_post_actions[object.id] if all_post_actions.present?
    nil
  end

  # Summary of the actions taken on this post
  def actions_summary
    result = []
    can_see_post = scope.can_see_post?(object)

    @post_action_type_view =
      @topic_view ? @topic_view.post_action_type_view : PostActionTypeView.new

    public_flag_type_ids = @post_action_type_view.public_types.values
    ignored_like_count = ignored_like_count_for_viewer
    post_actions = actions
    has_actions = post_actions.present?
    is_staff = scope.is_staff?
    already_did_flagging =
      has_actions && post_actions.keys.intersect?(@post_action_type_view.notify_flag_type_ids)

    can_act_opts =
      if @base_can_act_opts
        @base_can_act_opts.merge(
          taken_actions: post_actions,
          already_did_flagging: already_did_flagging,
        )
      else
        {
          taken_actions: post_actions,
          already_did_flagging: already_did_flagging,
          notify_flag_types: @post_action_type_view.notify_flag_types,
          additional_message_types: @post_action_type_view.additional_message_types,
          disabled_flag_types: @post_action_type_view.disabled_flag_types,
          post_action_type_view: @post_action_type_view,
        }
      end

    @post_action_type_view.types.each do |sym, id|
      count_col = :"#{sym}_count"

      count = object.public_send(count_col) if object.respond_to?(count_col)
      count = [count.to_i - ignored_like_count, 0].max if count && sym == :like
      summary = { id: id, count: count }

      can_act_opts[:action_type_id] = id
      if scope.post_can_act?(object, sym, opts: can_act_opts, can_see_post: can_see_post)
        summary[:can_act] = true
      end

      if sym == :notify_user &&
           (
             (scope.current_user.present? && scope.current_user == object.user) ||
               (object.user && object.user.bot?)
           )
        summary.delete(:can_act)
      end

      if sym == :like && has_actions &&
           can_act_opts.fetch(:allow_likes_in_anonymous_mode) {
             SiteSetting.allow_likes_in_anonymous_mode
           } && !scope.can_delete_post_action?(post_actions[id])
        summary.delete(:can_act)
      end

      if has_actions && post_actions.has_key?(id)
        summary[:acted] = true

        summary[:can_undo] = true if scope.can_delete?(post_actions[id])
      end

      # only show public data
      summary[:count] = summary[:acted] ? 1 : 0 unless is_staff || public_flag_type_ids.include?(id)

      summary.delete(:count) if summary[:count].to_i.zero?

      # Only include it if the user can do it, it has a count, or the user has acted
      result << summary if summary[:can_act] || summary[:count] || summary[:acted]
    end

    result
  end

  def ignored_like_count_for_viewer
    return 0 if scope.user.blank?
    return @topic_view.ignored_user_like_counts[object.id].to_i if @topic_view
    return @ignored_user_like_counts[object.id].to_i if @ignored_user_like_counts

    ignored_ids = scope.user.ignored_user_ids
    return 0 if ignored_ids.empty?

    PostAction.where(
      post_id: object.id,
      user_id: ignored_ids,
      post_action_type_id: PostActionType::LIKE_POST_ACTION_ID,
      deleted_at: nil,
    ).count
  end

  def include_draft_sequence?
    @draft_sequence.present?
  end

  def include_slug_title?
    @topic_slug.present?
  end

  def include_raw?
    @add_raw.present? && (!object.hidden || scope.user&.staff? || yours)
  end

  def include_link_counts?
    return false if object.hidden? && !scope.can_see_hidden_post?(object)
    return true if @single_post_link_counts.present?

    @topic_view.present? && @topic_view.link_counts.present? &&
      @topic_view.link_counts[object.id].present?
  end

  def include_read?
    @topic_view.present?
  end

  def include_reply_to_user?
    !(SiteSetting.suppress_reply_when_quoting && object.reply_quoted?) && object.reply_to_user &&
      !replying_to_non_visible_post_type?
  end

  def include_reply_to_post_number?
    !replying_to_non_visible_post_type?
  end

  def bookmarked
    @bookmarked ||= post_bookmark.present?
  end

  def include_bookmark_reminder_at?
    bookmarked
  end

  def include_bookmark_name?
    bookmarked
  end

  def include_bookmark_auto_delete_preference?
    bookmarked
  end

  def include_bookmark_id?
    bookmarked
  end

  def post_bookmark
    return @post_bookmark if defined?(@post_bookmark)

    if @topic_view.present?
      @post_bookmark = @topic_view.bookmarks.find { |bookmark| bookmark.bookmarkable == object }
    else
      @post_bookmark = Bookmark.find_by(user: scope.user, bookmarkable: object)
    end
  end

  def bookmark_reminder_at
    post_bookmark&.reminder_at
  end

  def bookmark_name
    post_bookmark&.name
  end

  def bookmark_auto_delete_preference
    post_bookmark&.auto_delete_preference
  end

  def bookmark_id
    post_bookmark&.id
  end

  def include_display_username?
    SiteSetting.enable_names?
  end

  def can_view_edit_history
    scope.can_view_edit_history?(object)
  end

  def user_custom_fields
    user_custom_fields_object[object.user_id]
  end

  def include_user_custom_fields?
    user_custom_fields_object[object.user_id]
  end

  def static_doc
    true
  end

  def include_static_doc?
    object.is_first_post? && Discourse.static_doc_topic_ids.include?(object.topic_id)
  end

  def include_via_email?
    object.via_email?
  end

  def is_auto_generated
    object.incoming_email&.is_auto_generated
  end

  def include_is_auto_generated?
    object.via_email? && is_auto_generated
  end

  def version
    return 1 if object.hidden && !scope.can_view_hidden_post_revisions?

    scope.is_staff? ? object.version : object.public_version
  end

  def action_code
    return "open_topic" if object.action_code == "public_topic" && SiteSetting.login_required?
    object.action_code
  end

  def include_action_code?
    object.action_code.present?
  end

  def action_code_who
    post_custom_fields["action_code_who"]
  end

  def include_action_code_who?
    include_action_code? && action_code_who.present?
  end

  def action_code_path
    post_custom_fields["action_code_path"]
  end

  def include_action_code_path?
    include_action_code? && action_code_path.present?
  end

  def include_notice_created_by_user?
    scope.is_staff? && notice.present? && notice_created_by_users.present?
  end

  def notice_created_by_user
    return if notice.blank?
    return if notice["type"] != Post.notices[:custom]
    return if notice["created_by_user_id"].blank?
    found_user = notice_created_by_users&.find { |user| user.id == notice["created_by_user_id"] }
    return if !found_user
    BasicUserSerializer.new(found_user, root: false).as_json
  end

  def notice
    post_custom_fields[Post::NOTICE]
  end

  def include_notice?
    return false if notice.blank?

    case notice["type"]
    when Post.notices[:custom]
      return true
    when Post.notices[:new_user]
      min_trust_level = SiteSetting.new_user_notice_tl
    when Post.notices[:returning_user]
      min_trust_level = SiteSetting.returning_user_notice_tl
    else
      return false
    end

    scope.user && scope.user.id != object.user_id && scope.user.has_trust_level?(min_trust_level)
  end

  def locked
    true
  end

  # Only show locked posts to the users who made the post and staff
  def include_locked?
    object.locked? && (yours || scope.is_staff?)
  end

  def last_wiki_edit
    object.revisions.last.updated_at
  end

  def include_last_wiki_edit?
    object.wiki && object.post_number == 1 && object.revisions.size > 0
  end

  def include_hidden_reason_id?
    object.hidden
  end

  # If we have a topic view, it has bulk values for the reviewable content we can use
  def reviewable_id
    if @topic_view.present?
      for_post = @topic_view.reviewable_counts[object.id]
      return for_post ? for_post[:reviewable_id] : 0
    end

    reviewable&.id
  end

  def include_reviewable_id?
    can_review_topic?
  end

  def reviewable_score_count
    if @topic_view.present?
      for_post = @topic_view.reviewable_counts[object.id]
      return for_post ? for_post[:total] : 0
    end

    reviewable_scores.size
  end

  def include_reviewable_score_count?
    can_review_topic?
  end

  def reviewable_score_pending_count
    if @topic_view.present?
      for_post = @topic_view.reviewable_counts[object.id]
      return for_post ? for_post[:pending] : 0
    end

    reviewable_scores.count { |rs| rs.pending? }
  end

  def include_reviewable_score_pending_count?
    can_review_topic?
  end

  def user_suspended
    true
  end

  def include_user_suspended?
    object.user&.suspended?
  end

  def user_locale
    object.user&.locale
  end

  def include_user_locale?
    SiteSetting.allowed_user_locales.present? && scope.is_admin? && user_locale.present?
  end

  def include_user_status?
    SiteSetting.enable_user_status && object.user&.has_status? &&
      scope&.can_see_user_status?(object.user)
  end

  def user_status
    UserStatusSerializer.new(object.user&.user_status, root: false)
  end

  def mentioned_users
    users =
      if @topic_view && (mentioned_users = @topic_view.mentioned_users[object.id])
        mentioned_users
      else
        query = User.includes(:user_option)
        query = query.includes(:user_status) if SiteSetting.enable_user_status
        query = query.where(username_lower: object.mentions)
      end

    users.map { |user| BasicUserSerializer.new(user, root: false, include_status: true).as_json }
  end

  def include_mentioned_users?
    SiteSetting.enable_user_status
  end

  def post_localizations_count
    object.localizations.size
  end

  def include_post_localizations_count?
    SiteSetting.content_localization_enabled && scope.can_localize_post?(object)
  end

  def can_localize_post
    true
  end

  def include_can_localize_post?
    SiteSetting.content_localization_enabled && scope.can_localize_post?(object)
  end

  def raw
    object.raw
  end

  def include_locale?
    SiteSetting.content_localization_enabled
  end

  def is_localized
    ContentLocalization.show_translated_post?(object, scope) && object.has_localization?
  end

  def include_is_localized?
    SiteSetting.content_localization_enabled
  end

  def language
    locale
  end

  def include_language?
    SiteSetting.content_localization_enabled && object.locale.present?
  end

  def localization_outdated
    object.has_localization? && object.get_localization.post_version != object.version
  end

  def include_localization_outdated?
    include_is_localized? && is_localized
  end

  private

  def replying_to_non_visible_post_type?
    return @replying_to_non_visible_post_type if defined?(@replying_to_non_visible_post_type)

    @replying_to_non_visible_post_type =
      object.reply_to_post_number.present? &&
        (
          @post_ids_replying_to_non_visible_post_types ||
            @topic_view&.post_ids_replying_to_non_visible_post_types ||
            scope.post_ids_replying_to_non_visible_post_types([object])
        ).include?(object.id)
  end

  def can_review_topic?
    return @can_review_topic unless @can_review_topic.nil?
    @can_review_topic = @topic_view&.can_review_topic
    @can_review_topic ||= scope.can_review_topic?(object.topic)
    @can_review_topic
  end

  def reviewable
    return @reviewable if defined?(@reviewable)

    @reviewable =
      Reviewable
        .where(target: object, type: Reviewable.sti_names)
        .includes(:reviewable_scores)
        .first
  end

  def reviewable_scores
    reviewable&.reviewable_scores.to_a
  end

  def user_custom_fields_object
    @topic_view&.user_custom_fields || @options[:user_custom_fields] || {}
  end

  def topic
    @topic = object.topic
    @topic ||= Topic.with_deleted.find_by(id: object.topic_id) if scope.is_staff?
    @topic
  end

  def post_actions
    @post_actions ||= (@topic_view&.all_post_actions || {})[object.id]
  end
end
