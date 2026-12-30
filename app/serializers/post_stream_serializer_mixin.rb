# frozen_string_literal: true

module PostStreamSerializerMixin
  def self.included(klass)
    klass.attributes :post_stream
    klass.attributes :timeline_lookup
    klass.attributes :user_badges
  end

  def include_post_stream?
    !@options[:skip_post_stream]
  end

  def include_stream?
    true
  end

  def include_gaps?
    true
  end

  def include_user_badges?
    !@options[:skip_post_stream] && badges_to_include.present?
  end

  def user_badges
    object.user_badges(badges_to_include)
  end

  def badges_to_include
    @badges_to_include ||= theme_modifier_helper.serialize_post_user_badges
  end

  def post_stream
    result = { posts: posts }

    if include_stream?
      if !object.is_mega_topic?
        result[:stream] = object.filtered_post_ids
      else
        result[:isMegaTopic] = true
        result[:lastId] = object.last_post_id
      end
    end

    if include_gaps? && object.gaps.present?
      result[:gaps] = GapSerializer.new(object.gaps, root: false)
    end

    result
  end

  def include_timeline_lookup?
    !@options[:skip_post_stream] && !object.is_mega_topic?
  end

  def timeline_lookup
    TimelineLookup.build(object.filtered_post_stream)
  end

  def posts
    @posts ||=
      begin
        post_list = object.posts || []
        base_can_act_opts = build_base_can_act_opts if post_list.present?

        post_list.map do |post|
          post.topic = object.topic

          serializer = PostSerializer.new(post, scope: scope, root: false)
          serializer.add_raw = true if @options[:include_raw]
          serializer.topic_view = object
          serializer.base_can_act_opts = base_can_act_opts

          serializer.notice_created_by_users = post_notice_created_by_users if scope.is_staff?

          serializer.as_json
        end
      end
  end

  def self.build_base_can_act_opts(topic_view, guardian)
    post_action_type_view = topic_view.post_action_type_view
    opts = {
      post_action_type_view: post_action_type_view,
      notify_flag_types: post_action_type_view.notify_flag_types,
      additional_message_types: post_action_type_view.additional_message_types,
      disabled_flag_types: post_action_type_view.disabled_flag_types,
      dsa_reporting_enabled: SiteSetting.dsa_reporting_enabled,
      allow_flagging_staff: SiteSetting.allow_flagging_staff?,
      allow_all_users_to_flag_illegal_content: SiteSetting.allow_all_users_to_flag_illegal_content,
      allow_likes_in_anonymous_mode: SiteSetting.allow_likes_in_anonymous_mode?,
    }

    if guardian.authenticated?
      user = guardian.user
      opts[:is_anonymous] = user.anonymous?
      if !opts[:is_anonymous]
        opts[:is_silenced] = user.silenced?
        if !opts[:is_silenced]
          opts[:can_send_pm] = user.in_any_groups?(SiteSetting.personal_message_enabled_groups_map)
          opts[:can_flag_post] = user.in_any_groups?(SiteSetting.flag_post_allowed_groups_map)
        end
      end
    end

    opts
  end

  def build_base_can_act_opts
    PostStreamSerializerMixin.build_base_can_act_opts(object, scope)
  end

  def post_notice_created_by_users
    @post_notice_created_by_users ||=
      begin
        user_ids =
          object
            .post_custom_fields
            .filter_map { |_, custom_fields| custom_fields.dig(Post::NOTICE, "created_by_user_id") }
            .uniq
        User.real.where(id: user_ids)
      end
  end

  def theme_modifier_helper
    @theme_modifier_helper ||= ThemeModifierHelper.new(request: scope.request)
  end
end
