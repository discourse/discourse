# frozen_string_literal: true

module NestedTopicResponses
  private

  def nested_list_roots_result(topic_view:, page: 0)
    result = nil
    desired_post = nil

    NestedTopic::ListRoots.call(
      service_params.deep_merge(
        params: {
          sort: validated_nested_sort,
          page: page,
        },
        topic_view: topic_view,
      ),
    ) do
      on_success do |response:, loader:|
        result = response
        desired_post = loader.op_post if page.zero?
      end
      on_failed_contract { raise Discourse::NotFound }
      on_failure { raise Discourse::NotFound }
    end

    [result, desired_post]
  end

  def nested_show_context_result(
    topic_view:,
    post_number:,
    context_depth: params[:context].presence&.to_i,
    fallback_to_roots: false
  )
    result = nil
    desired_post = nil
    target_missing = false

    NestedTopic::ShowContext.call(
      service_params.deep_merge(
        params: {
          target_post_number: post_number.to_i,
          sort: validated_nested_sort,
          context_depth: context_depth,
        },
        topic_view: topic_view,
      ),
    ) do
      on_success do |response:, target_post:|
        result = response
        desired_post = target_post
      end
      on_failed_contract { raise Discourse::NotFound }
      on_model_not_found(:target_post) do
        if fallback_to_roots
          target_missing = true
        else
          raise Discourse::NotFound
        end
      end
      on_failure { raise Discourse::NotFound }
    end

    if target_missing || result[:target_post][:post_number] == 1
      return nested_list_roots_result(topic_view: topic_view, page: 0)
    end

    [result, desired_post]
  end

  def validated_nested_sort
    sort = params[:sort].to_s.downcase
    NestedReplies::Sort.valid?(sort) ? sort : SiteSetting.nested_replies_default_sort
  end
end
