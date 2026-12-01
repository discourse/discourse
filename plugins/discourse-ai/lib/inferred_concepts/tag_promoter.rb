# frozen_string_literal: true

module DiscourseAi
  module InferredConcepts
    class TagPromoter
      Result = Data.define(:tag, :tagged_topics_count)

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
        tag = nil
        inserted_topic_ids = []

        ActiveRecord::Base.transaction do
          tag = Tag.new(name: cleaned_name, description: cleaned_description)
          raise InvalidTagError, tag.errors.full_messages.join(", ") if !tag.save

          eligible_topics_sql =
            self.class.eligible_topic_links(concept, guardian: guardian).select(:topic_id).to_sql

          inserted_topic_ids = DB.query_single(<<~SQL, tag_id: tag.id)
                INSERT INTO topic_tags (topic_id, tag_id, created_at, updated_at)
                SELECT DISTINCT eligible_topics.topic_id, :tag_id, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP
                FROM (#{eligible_topics_sql}) eligible_topics
                ON CONFLICT (topic_id, tag_id) DO NOTHING
                RETURNING topic_id
              SQL

          recalculate_tag_counts!(tag) if inserted_topic_ids.present?
        end

        Result.new(tag: tag.reload, tagged_topics_count: inserted_topic_ids.size)
      rescue ActiveRecord::RecordNotUnique
        raise InvalidTagError,
              I18n.t("discourse_ai.concepts.errors.tag_already_exists", name: cleaned_name)
      end

      private

      def recalculate_tag_counts!(tag)
        DB.exec(<<~SQL, tag_id: tag.id)
          UPDATE tags
          SET
            staff_topic_count = counts.staff_count,
            public_topic_count = counts.public_count
          FROM (
            SELECT
              COUNT(topics.id) AS staff_count,
              COUNT(topics.id) FILTER (WHERE categories.read_restricted IS FALSE) AS public_count
            FROM topic_tags
            INNER JOIN topics
              ON topics.id = topic_tags.topic_id
              AND topics.deleted_at IS NULL
              AND topics.archetype != 'private_message'
            LEFT JOIN categories ON categories.id = topics.category_id
            WHERE topic_tags.tag_id = :tag_id
          ) counts
          WHERE tags.id = :tag_id
        SQL

        DB.exec(<<~SQL, tag_id: tag.id)
          INSERT INTO category_tag_stats (category_id, tag_id, topic_count)
          SELECT topics.category_id, :tag_id, COUNT(topics.id)
          FROM topic_tags
          INNER JOIN topics
            ON topics.id = topic_tags.topic_id
            AND topics.deleted_at IS NULL
            AND topics.category_id IS NOT NULL
          WHERE topic_tags.tag_id = :tag_id
          GROUP BY topics.category_id
          ON CONFLICT (category_id, tag_id)
          DO UPDATE SET topic_count = EXCLUDED.topic_count
        SQL
      end
    end
  end
end
