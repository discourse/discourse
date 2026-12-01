# frozen_string_literal: true

module DiscourseAi
  module InferredConcepts
    class TagPromoter
      SYNC_TOPIC_LIMIT = 100

      Result = Data.define(:tag, :tagged_topics_count, :queued)

      class InvalidTagError < StandardError
      end

      def self.eligible_topic_links(concept, guardian:)
        InferredConceptTopic
          .where(inferred_concept_id: concept.id)
          .joins(:topic)
          .where(topics: { deleted_at: nil, archetype: Archetype.default })
          .merge(Topic.secured(guardian))
      end

      def promote!(concept:, tag_name:, guardian:, tag_description: nil)
        unless SiteSetting.tagging_enabled?
          raise InvalidTagError, I18n.t("discourse_ai.concepts.errors.tagging_disabled")
        end

        if concept.nil? || concept.retired?
          raise InvalidTagError, I18n.t("discourse_ai.concepts.errors.invalid_promote_to_tag")
        end

        cleaned_name = DiscourseTagging.clean_tag(tag_name.to_s, truncate: false)
        if cleaned_name.blank?
          raise InvalidTagError, I18n.t("discourse_ai.concepts.errors.invalid_tag_name")
        end

        if cleaned_name.length > SiteSetting.max_tag_length
          raise InvalidTagError,
                I18n.t(
                  "discourse_ai.concepts.errors.tag_name_too_long",
                  max: SiteSetting.max_tag_length,
                )
        end

        if Tag.where_name(cleaned_name).exists?
          raise InvalidTagError,
                I18n.t("discourse_ai.concepts.errors.tag_already_exists", name: cleaned_name)
        end

        cleaned_description = tag_description.to_s.strip.presence
        tag = Tag.new(name: cleaned_name, description: cleaned_description)
        raise InvalidTagError, tag.errors.full_messages.join(", ") if !tag.save

        eligible_count = self.class.eligible_topic_links(concept, guardian: guardian).count

        if eligible_count > SYNC_TOPIC_LIMIT
          Jobs.enqueue(
            :promote_inferred_concept_to_tag,
            concept_id: concept.id,
            tag_id: tag.id,
            user_id: guardian.user&.id || Discourse.system_user.id,
          )
          return Result.new(tag: tag.reload, tagged_topics_count: eligible_count, queued: true)
        end

        tagged_count = apply_tag_to_topics!(concept: concept, tag: tag, guardian: guardian)

        Result.new(tag: tag.reload, tagged_topics_count: tagged_count, queued: false)
      rescue ActiveRecord::RecordNotUnique
        raise InvalidTagError,
              I18n.t("discourse_ai.concepts.errors.tag_already_exists", name: cleaned_name)
      end

      def apply_tag_to_topics!(concept:, tag:, guardian:)
        eligible_topic_ids =
          self.class.eligible_topic_links(concept, guardian: guardian).select(:topic_id)

        tagged_count = 0

        Topic
          .where(id: eligible_topic_ids)
          .where.not(id: TopicTag.where(tag_id: tag.id).select(:topic_id))
          .includes(:category, :tags)
          .find_each do |topic|
            unless DiscourseTagging.tag_topic_by_names(topic, guardian, [tag.name], append: true)
              next
            end
            next unless topic.tags.any? { |t| t.id == tag.id }

            topic.save(validate: false)
            tagged_count += 1
          end

        tagged_count
      end
    end
  end
end
