# frozen_string_literal: true

class AiSummary < ActiveRecord::Base
  belongs_to :target, polymorphic: true

  before_save :refresh_cooked, if: :needs_cooking?

  enum :summary_type, { complete: 0, gist: 1 }
  enum :origin, { human: 0, system: 1 }

  LEGACY_UNIQUE_INDEX_NAME = "idx_on_target_id_target_type_summary_type_3355609fbb"

  def self.store!(strategy, llm_model, summary, og_content, human:, source_sha: nil)
    attributes = {
      target_id: strategy.target.id,
      target_type: strategy.target.class.name,
      algorithm: llm_model.name,
      highest_target_number: strategy.highest_target_number,
      summarized_text: summary,
      original_content_sha: build_sha(og_content.map { |content| content[:id] }.join),
      summary_type: strategy.type,
      origin: human ? origins[:human] : origins[:system],
      locale: strategy.locale,
    }
    attributes.merge!(new(attributes).cooked_attributes)

    strategy.target.with_lock do
      if !lock_summary_writer?(strategy.target) ||
           (source_sha && source_changed?(strategy, og_content, source_sha))
        next new(attributes.merge(updated_at: Time.zone.now)).tap(&:mark_as_outdated)
      end

      stored_summary = upsert_summary!(attributes)
      remove_superseded_summaries!(strategy, stored_summary)
      stored_summary
    end
  end

  def self.drop_for_post!(post_id)
    topic_ids = Post.with_deleted.where(id: post_id).select(:topic_id)
    where(target_type: "Topic", target_id: topic_ids).delete_all
  end

  def self.drop_for_hidden_posts!(posts)
    transaction do
      locations = hidden_post_locations(posts)
      # A move or quote may own the topic row and need the post we just hid.
      # Serialize with summary writers independently of the topic row.
      DB.exec(<<~SQL, ids: locations.keys)
        SELECT pg_advisory_xact_lock(hashtext('ai_summary_topic'), id)
        FROM topics WHERE id IN (:ids) ORDER BY id
      SQL
      summaries =
        where(target_type: "Topic", target_id: locations.keys)
          .select(:id, :target_id, :updated_at, :highest_target_number)
          .order(:id)
          .lock
          .to_a
      next if summaries.empty?

      changes =
        UserHistory
          .where(
            topic_id: locations.keys,
            action: UserHistory.actions.values_at(:topic_timestamps_changed, :topic_published),
          )
          .group(:topic_id)
          .maximum(:created_at)

      stale =
        summaries.select do |summary|
          changed_at = changes[summary.target_id]
          locations
            .fetch(summary.target_id)
            .any? do |number, created_at, moved_at|
              next false if moved_at && summary.updated_at > moved_at

              # Renumbering and timestamp changes can each make one bound unreliable.
              summary.highest_target_number.zero? || summary.highest_target_number >= number ||
                summary.updated_at >= created_at || (changed_at && changed_at >= summary.updated_at)
            end
        end
      where(id: stale.map(&:id)).delete_all
    end
  end

  def self.hidden_post_locations(posts)
    locations = Hash.new { |topics, id| topics[id] = [] }
    posts.each { |post| locations[post.topic_id] << [post.post_number, post.created_at, nil] }

    # A retained summary can still contain a moved reply. Copies have separate IDs.
    posts_by_id = posts.index_by(&:id)
    moves = MovedPost.where(new_post_id: posts_by_id.keys).where("old_post_id = new_post_id")
    moves
      .pluck(:old_topic_id, :old_post_id, :old_post_number, :created_at)
      .each do |topic_id, post_id, number, moved_at|
        locations[topic_id] << [number, posts_by_id.fetch(post_id).created_at, moved_at]
      end
    locations
  end
  private_class_method :hidden_post_locations

  # Drops a topic's summaries, or only those updated since `time` when given.
  # When the block returns true, the stale summaries are kept, to be replaced in place.
  #
  # @return [Array<AiSummary>] the stale summaries that were kept
  def self.drop_since!(topic_id, time = nil)
    transaction do
      Topic.with_deleted.where(id: topic_id).lock.pick(:id)

      stale = where(target_type: "Topic", target_id: topic_id)
      stale = stale.where("updated_at >= ?", time) if time
      next stale.to_a if block_given? && stale.exists? && yield

      stale.delete_all
      []
    end
  end

  def self.build_sha(joined_ids)
    Digest::SHA256.hexdigest(joined_ids)
  end

  def self.build_source_sha(strategy, content)
    build_sha(strategy.as_llm_messages(content).to_json)
  end

  def self.lock_summary_writer?(target)
    return true unless target.is_a?(Topic)

    # The writer already holds the topic row, so it must never wait on a hide.
    DB.query_single(
      "SELECT pg_try_advisory_xact_lock(hashtext('ai_summary_topic'), ?)",
      target.id,
    ).first
  end
  private_class_method :lock_summary_writer?

  def self.source_changed?(strategy, og_content, source_sha)
    summarized_ids = og_content.map { it[:id] }
    current_content = strategy.targets_data.filter { summarized_ids.include?(it[:id]) }
    source_sha != build_source_sha(strategy, current_content)
  end
  private_class_method :source_changed?

  def self.upsert_summary!(attributes)
    upsert_summary(attributes)
  rescue ActiveRecord::RecordNotUnique => error
    raise if !legacy_unique_index_conflict?(error)

    where(attributes.slice(:target_id, :target_type, :summary_type)).delete_all
    upsert_summary(attributes)
  end
  private_class_method :upsert_summary!

  def self.upsert_summary(attributes)
    transaction(requires_new: true) do
      AiSummary
        .upsert(
          attributes,
          unique_by: %i[target_id target_type summary_type locale],
          update_only: %i[
            summarized_text
            summarized_cooked
            original_content_sha
            algorithm
            origin
            highest_target_number
          ],
        )
        .first
        .then { AiSummary.find_by(id: it["id"]) }
    end
  end
  private_class_method :upsert_summary

  def self.legacy_unique_index_conflict?(error)
    cause = error.cause
    return false if !cause.respond_to?(:result)

    constraint_name = cause.result.error_field(PG::Result::PG_DIAG_CONSTRAINT_NAME)
    constraint_name == LEGACY_UNIQUE_INDEX_NAME
  end
  private_class_method :legacy_unique_index_conflict?

  def self.remove_superseded_summaries!(strategy, stored_summary)
    other_summaries =
      where(target: strategy.target, summary_type: strategy.type)
        .where.not(id: stored_summary.id)
        .select(:id, :locale)
    ids_to_remove =
      other_summaries.filter_map do |candidate|
        if candidate.locale.present? && LocaleNormalizer.is_same?(candidate.locale, strategy.locale)
          candidate.id
        end
      end

    where(id: ids_to_remove).delete_all if ids_to_remove.present?
  end
  private_class_method :remove_superseded_summaries!

  def mark_as_outdated
    @outdated = true
  end

  def outdated
    @outdated || false
  end

  def cooked_attributes
    return { summarized_cooked: nil } if !complete? || target_type != "Topic"

    cooking_locale = LocaleNormalizer.normalize_to_i18n(locale)
    cooking_locale = SiteSetting.default_locale if !I18n.locale_available?(cooking_locale)

    I18n.with_locale(cooking_locale) do
      { summarized_cooked: PrettyText.cook(summarized_text, topic_id: target_id) }
    end
  end

  def cook_missing!
    return if !complete? || target_type != "Topic" || !summarized_cooked.nil?

    self
      .class
      .where(
        id:,
        summarized_text:,
        updated_at:,
        locale:,
        target_type:,
        target_id:,
        summary_type:,
        summarized_cooked: nil,
      )
      .update_all(cooked_attributes)
  end

  private

  def needs_cooking?
    return summarized_cooked.present? if !complete? || target_type != "Topic"

    summarized_text_changed? || locale_changed? || target_type_changed? || target_id_changed? ||
      summarized_cooked.nil?
  end

  def refresh_cooked
    assign_attributes(cooked_attributes)
  end
end

# == Schema Information
#
# Table name: ai_summaries
#
#  id                    :bigint           not null, primary key
#  algorithm             :string           not null
#  highest_target_number :integer          default(1), not null
#  locale                :string(20)
#  origin                :integer
#  original_content_sha  :string           not null
#  summarized_cooked     :text
#  summarized_text       :string           not null
#  summary_type          :integer          default("complete"), not null
#  target_type           :string           not null
#  created_at            :datetime         not null
#  updated_at            :datetime         not null
#  target_id             :integer          not null
#
# Indexes
#
#  idx_ai_summaries_on_target_type_and_locale       (target_id,target_type,summary_type,locale) UNIQUE NULLS NOT DISTINCT
#  index_ai_summaries_missing_cooked                (id) WHERE ((summarized_cooked IS NULL) AND (summary_type = 0) AND ((target_type)::text = 'Topic'::text))
#  index_ai_summaries_on_target_type_and_target_id  (target_type,target_id)
#
