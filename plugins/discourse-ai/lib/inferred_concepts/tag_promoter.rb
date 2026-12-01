# frozen_string_literal: true

module DiscourseAi
  module InferredConcepts
    class TagPromoter
      Result = Data.define(:tag, :eligible_topics_count)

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

        unless tag_name.is_a?(String)
          raise InvalidTagError, I18n.t("discourse_ai.concepts.errors.invalid_tag_name")
        end

        cleaned_name = DiscourseTagging.clean_tag(tag_name, truncate: false)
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

        cleaned_description = tag_description.is_a?(String) ? tag_description.strip.presence : nil
        tag = create_tag!(name: cleaned_name, description: cleaned_description)

        eligible_count = self.class.eligible_topic_links(concept, guardian: guardian).count

        if eligible_count > 0
          Jobs.enqueue(
            :promote_inferred_concept_to_tag,
            concept_id: concept.id,
            tag_id: tag.id,
            user_id: guardian.user&.id || Discourse.system_user.id,
          )
        end

        Result.new(tag: tag.reload, eligible_topics_count: eligible_count)
      end

      def apply_tag_to_topics!(concept:, tag:, guardian:)
        max_tags = SiteSetting.max_tags_per_topic
        return 0 if max_tags <= 0

        eligible_topic_ids =
          self.class.eligible_topic_links(concept, guardian: guardian).select(:topic_id)

        tagged_count = 0

        Topic
          .where(id: eligible_topic_ids)
          .where.not(id: TopicTag.where(tag_id: tag.id).select(:topic_id))
          .includes(:category)
          .find_each do |topic|
            break unless Tag.exists?(tag.id)
            next if TopicTag.where(topic_id: topic.id).count >= max_tags
            next unless DiscourseTagging.tag_topic_by_ids(topic, guardian, [tag.id], append: true)
            next unless topic.tags.any? { |t| t.id == tag.id }

            topic.save(validate: false)
            tagged_count += 1
          end

        tagged_count
      end

      private

      def create_tag!(name:, description:)
        tag = Tag.new(name: name, description: description)
        raise InvalidTagError, tag.errors.full_messages.join(", ") if !tag.save
        tag
      rescue ActiveRecord::RecordNotUnique
        raise InvalidTagError, I18n.t("discourse_ai.concepts.errors.tag_already_exists", name: name)
      end
    end
  end
end
