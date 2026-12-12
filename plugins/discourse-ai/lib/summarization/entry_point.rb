# frozen_string_literal: true

module DiscourseAi
  module Summarization
    class EntryPoint
      def inject_into(plugin)
        plugin.register_html_builder("server:topic-show-before-posts") do |controller, topic_view:|
          publication =
            DiscourseAi::Summarization::PublishedSummary.new(
              topic_view,
              guardian: controller.guardian,
            )
          next if !publication.summary&.summarized_cooked.present?

          controller.render_to_string(
            partial: "discourse_ai/summarization/published_summary",
            locals: {
              publication:,
            },
          )
        end

        # markdown is a machine format, so agents get the summary whatever their user agent
        plugin.register_modifier(
          :markdown_topic_header_sections,
        ) do |sections, topic_view, guardian|
          publication =
            DiscourseAi::Summarization::PublishedSummary.new(
              topic_view,
              guardian:,
              crawler_only: false,
            )
          next sections if !publication.summary

          sections + [publication.markdown]
        end

        plugin.add_to_serializer(:current_user, :can_request_gists) { scope.can_request_gists? }

        plugin.add_to_serializer(:current_user, :can_summarize) do
          return false if !SiteSetting.ai_summarization_enabled

          if (ai_agent = AiAgent.find_by_id_from_cache(SiteSetting.ai_summarization_agent)).blank?
            return false
          end
          scope.user.in_any_groups?(ai_agent.allowed_group_ids.to_a)
        end

        plugin.add_to_serializer(:current_user, :can_summarize_chat) do
          scope.can_request_chat_summary?
        end

        plugin.add_to_serializer(:topic_view, :summarizable) do
          scope.can_see_summary?(object.topic, cached_summary: ai_summary_record)
        end

        plugin.add_to_serializer(:topic_view, :has_cached_summary) { ai_summary_record.present? }

        plugin.add_to_serializer(:web_hook_topic_view, :summarizable) do
          cached_summary =
            DiscourseAi::TopicSummarization.for(object.topic, scope.user, scope:).cached_summary
          scope.can_see_summary?(object.topic, cached_summary: cached_summary)
        end

        plugin.add_to_serializer(
          :topic_view,
          :ai_summary_record,
          include_condition: -> { false },
        ) do
          return @ai_summary_record if defined?(@ai_summary_record)
          @ai_summary_record =
            DiscourseAi::TopicSummarization.for(object.topic, scope.user, scope:).cached_summary
        end

        plugin.add_to_serializer(
          :topic_view,
          :ai_summary,
          include_condition: -> do
            next false if !DiscoursePluginRegistry.apply_modifier(:serialize_ai_summary, false)

            summary_record = ai_summary_record
            scope.can_see_summary?(object.topic, cached_summary: summary_record) &&
              summary_record.present?
          end,
        ) do
          {
            id: ai_summary_record.id,
            summarized_text: ai_summary_record.summarized_text,
            algorithm: ai_summary_record.algorithm,
            outdated: ai_summary_record.outdated,
            created_at: ai_summary_record.created_at,
            updated_at: ai_summary_record.updated_at,
          }
        end

        plugin.register_modifier(:topic_query_create_list_topics) do |topics, options|
          unless SiteSetting.ai_summarization_enabled && SiteSetting.ai_summary_gists_enabled
            next topics
          end

          if topics.respond_to?(:includes)
            # For ActiveRecord relations, use includes to preload gists
            topics.includes(:ai_gist_summaries)
          elsif topics.is_a?(Array) && topics.present?
            # For Arrays (like suggested topics), preload associations manually
            ActiveRecord::Associations::Preloader.new(
              records: topics,
              associations: :ai_gist_summaries,
            ).call
            topics
          else
            topics
          end
        end

        plugin.add_to_serializer(
          :topic_list_item,
          :ai_topic_gist,
          include_condition: -> { scope.can_see_gists? },
        ) { DiscourseAi::Summarization.gist_for(object, scope:)&.summarized_text }

        plugin.add_to_serializer(
          :suggested_topic,
          :ai_topic_gist,
          include_condition: -> { scope.can_see_gists? },
        ) { DiscourseAi::Summarization.gist_for(object, scope:)&.summarized_text }

        # As this event can be triggered quite often, let's be overly cautious enqueueing
        # jobs if the feature is disabled.
        plugin.on(:post_created) do |post|
          if SiteSetting.discourse_ai_enabled && SiteSetting.ai_summarization_enabled &&
               SiteSetting.ai_summary_gists_enabled && post.topic
            enqueue_gist_jobs(post.topic, minimum_target_number: post.post_number)
          end
        end

        plugin.on(:post_destroyed) { |post, _, user| invalidate_summaries(post, actor: user) }

        # Stored summaries survive disabling the plugin.
        DiscourseEvent.on(:before_bulk_post_hidden) do |topic_ids| # rubocop:disable Discourse/Plugins/UsePluginInstanceOn
          AiSummary.lock_for_topics!(topic_ids)
        end

        DiscourseEvent.on(:post_hidden) do |post| # rubocop:disable Discourse/Plugins/UsePluginInstanceOn
          AiSummary.drop_for_hidden_post!(post)
        end

        plugin.on(:post_revision_hidden) do |post_revision|
          AiSummary.drop_for_post!(post_revision.post_id)
        end

        plugin.add_model_callback(PostRevision, :after_destroy) do
          AiSummary.drop_for_post!(post_id)
        end

        plugin.on(:post_edited) do |post, _, revisor|
          next if !revisor.post_changes.key?("raw")

          revision = revisor.post_revision
          next if revision && revision.modifications.dig("raw", 0) == post.raw_before_last_save

          invalidate_summaries(
            post,
            actor: revisor.editor,
            since: revision ? post.created_at : post.last_version_at,
          )
        end

        # Wait until all replies have moved before locking summaries shared with hides.
        DiscourseEvent.on(:posts_moved) do |args| # rubocop:disable Discourse/Plugins/UsePluginInstanceOn
          backfill =
            SiteSetting.discourse_ai_enabled && SiteSetting.ai_summarization_enabled &&
              !SiteSetting.ai_summary_backfill_maximum_topics_per_hour.zero?
          topic_ids = [args[:original_topic_id], args[:destination_topic_id]].compact.uniq
          AiSummary.lock_for_topics!(backfill ? topic_ids : [args[:original_topic_id]])

          if args[:min_moved_regular_reply_number]
            AiSummary.drop_for_moved_replies!(
              args[:original_topic_id],
              args[:min_moved_regular_reply_number],
              args[:earliest_moved_regular_reply_at],
            )
          end

          if backfill
            # Mark existing summaries for regeneration by resetting highest_target_number
            AiSummary.where(target_type: "Topic", target_id: topic_ids).update_all(
              highest_target_number: 0,
            )

            # Fast-track gist regeneration since they appear in topic lists
            if SiteSetting.ai_summary_gists_enabled
              Topic
                .where(id: topic_ids)
                .find_each { |topic| enqueue_gist_jobs(topic, force_regenerate: true) }
            end
          end
        end
      end

      private

      SUMMARY_REPLACEMENTS_PER_POST = 3

      # Intended behavior, not an oversight: stale summaries and gists stay visible until
      # their replacement is stored, even though they may briefly reflect content that was
      # just removed. Deleting them up front leaves topics without a gist in topic lists,
      # and without a summary, until the next backfill. Exposure is bounded: the
      # replacement job drops whatever it can't replace, and rate-limited posts fall back
      # to dropping immediately. Acting on someone else's post also drops immediately, as
      # that content is most likely being removed on purpose.
      def invalidate_summaries(post, actor:, since: nil)
        AiSummary
          .drop_since!(post.topic_id, since) { replace_summaries?(post, actor) }
          .map { |summary| [summary.summary_type, summary.locale] }
          .uniq
          .each do |summary_type, locale|
            Jobs.enqueue(
              :replace_stale_topic_summary,
              topic_id: post.topic_id,
              summary_type:,
              locale:,
            )
          end
      end

      def replace_summaries?(post, actor)
        return false if !SiteSetting.discourse_ai_enabled
        return false if !SiteSetting.ai_summarization_enabled
        return false if post.topic.blank? || post.topic.trashed?
        return false if moderating?(post, actor)

        RateLimiter.new(
          nil,
          "ai-summary-replacement-#{post.id}",
          SUMMARY_REPLACEMENTS_PER_POST,
          1.hour,
        ).performed!(raise_error: false)
      end

      # Anyone acting on a post they didn't write is moderating it, whichever permission
      # allowed them to.
      def moderating?(post, actor)
        return true if actor.blank?
        return false if actor.id == post.user_id
        # the delayed removal of a post its author already deleted
        return false if actor.is_system_user? && post.user_deleted?

        true
      end

      def enqueue_gist_jobs(topic, force_regenerate: false, minimum_target_number: nil)
        locales = DiscourseAi::Summarization.gist_locales(topic)
        return if locales.empty?

        target_number = [topic.highest_post_number, minimum_target_number].compact.max
        existing_gists =
          AiSummary.gist.where(target: topic).select(:locale, :created_at, :highest_target_number)

        locales.each do |locale|
          existing_gist =
            existing_gists.find do |gist|
              gist.locale == locale ||
                (
                  gist.locale.present? && locale.present? &&
                    LocaleNormalizer.is_same?(gist.locale, locale)
                )
            end
          if existing_gist && !force_regenerate
            gist_is_current = existing_gist.highest_target_number >= target_number
            gist_is_recent = existing_gist.created_at >= 5.minutes.ago
            next if gist_is_current || gist_is_recent
          end

          Jobs.enqueue(:fast_track_topic_gist, topic_id: topic.id, locale:, force_regenerate:)
        end
      end
    end
  end
end
