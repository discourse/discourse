# frozen_string_literal: true

module DiscourseTopicVoting
  module UserExtension
    extend ActiveSupport::Concern

    prepended { has_many :votes, class_name: "DiscourseTopicVoting::Vote", dependent: :destroy }

    def vote_count
      topics_with_vote.count
    end

    def alert_low_votes?
      return false unless SiteSetting.topic_voting_enable_vote_limits
      (vote_limit - vote_count) <= SiteSetting.topic_voting_alert_votes_left
    end

    def topics_with_vote
      votes.where(archive: false)
    end

    def topics_with_archived_vote
      votes.where(archive: true)
    end

    def can_vote?
      !reached_voting_limit?
    end

    def reached_voting_limit?(votes_count: nil)
      return false unless SiteSetting.topic_voting_enable_vote_limits
      (votes_count || vote_count) >= vote_limit
    end

    def vote_limit
      return nil unless SiteSetting.topic_voting_enable_vote_limits
      SiteSetting.public_send("topic_voting_tl#{trust_level}_vote_limit")
    end

    def votes_left(votes_count: nil)
      return nil unless SiteSetting.topic_voting_enable_vote_limits
      [vote_limit - (votes_count || vote_count), 0].max
    end
  end
end
