# frozen_string_literal: true

module DiscourseSolved
  module AcceptedAnswersHelper
    def self.serialize(topic, guardian, for_broadcast: false)
      return nil if for_broadcast && (topic.trashed? || topic.shared_draft?)
      return nil unless topic.topic_answers&.any?

      ActiveRecord::Associations::Preloader.new(
        records: [topic.solved],
        associations: {
          topic_answers: [{ post: :user }, :accepter],
        },
      ).call

      answers =
        topic
          .topic_answers
          .select do |topic_answer|
            post = topic_answer.post
            next false if post.blank?
            next false if for_broadcast && (post.hidden? || post.trashed? || post.whisper?)

            guardian.can_see_post?(post)
          end
          .sort_by { |ta| ta.post.created_at }
          .map do |ta|
            AcceptedAnswerSerializer.new(
              ta.post,
              scope: for_broadcast ? Guardian.new : guardian,
              root: false,
              accepter: ta.accepter,
            ).as_json
          end

      answers.presence
    end
  end
end
