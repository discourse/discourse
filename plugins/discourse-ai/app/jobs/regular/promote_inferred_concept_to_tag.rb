# frozen_string_literal: true

module Jobs
  class PromoteInferredConceptToTag < ::Jobs::Base
    sidekiq_options queue: "low"

    def execute(args)
      return unless SiteSetting.tagging_enabled?

      concept = InferredConcept.find_by(id: args[:concept_id])
      tag = Tag.find_by(id: args[:tag_id])
      user = User.find_by(id: args[:user_id])
      return if concept.nil? || tag.nil? || user.nil? || concept.retired?

      DiscourseAi::InferredConcepts::TagPromoter.new.apply_tag_to_topics!(
        concept: concept,
        tag: tag,
        guardian: user.guardian,
      )
    end
  end
end
