# frozen_string_literal: true

module DiscourseTopicVoting
  class Vote < ActiveRecord::Base
    def self.set_for_topic(guardian:, topic_id:, voted:)
      service = voted ? Votes::Cast : Votes::Remove
      service.call(guardian:, params: { topic_id: })
    end

    self.table_name = "topic_voting_votes"

    belongs_to :user
    belongs_to :topic, -> { with_deleted }

    scope :active, -> { where(archive: false) }
    scope :archived, -> { where(archive: true) }

    alias_attribute :archived, :archive
  end
end

# == Schema Information
#
# Table name: topic_voting_votes
#
#  id         :bigint           not null, primary key
#  archive    :boolean          default(FALSE)
#  created_at :datetime         not null
#  updated_at :datetime         not null
#  topic_id   :integer
#  user_id    :integer
#
# Indexes
#
#  index_topic_voting_votes_on_topic_id_and_created_at  (topic_id,created_at)
#  topic_voting_votes_user_id_topic_id_idx              (user_id,topic_id) UNIQUE
#
