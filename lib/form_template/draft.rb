# frozen_string_literal: true

class FormTemplate::Draft
  def self.prepare(data, guardian:)
    return unless data.is_a?(Hash) && !data.key?("reply")
    form = data["formTemplateDraft"]
    return unless form.is_a?(Hash) && form["answers"].is_a?(Hash)
    return unless (form.keys - %w[id answers]).empty? && form["id"].to_s.match?(/\A[0-9]+\z/)
    return if JSON.generate(data.except("formTemplateDraft")).size > SiteSetting.max_draft_length

    payload = JSON.generate(form)
    return if payload.bytesize > FormTemplate::RenderSubmission::MAX_PAYLOAD_SIZE

    case data["action"]
    when "createTopic"
      result =
        FormTemplate::RenderSubmission.call(
          guardian:,
          params: {
            category_id: data["categoryId"],
            form_template_data: payload,
          },
          options: {
            allow_incomplete_answers: true,
          },
        )
      return unless result.success? && result.raw.length <= SiteSetting.max_post_length
      # The form may be removed before the draft is reopened. Only recover public output.
      data["reply"] = result.raw
    when "edit"
      return unless data["postId"].is_a?(Integer)
      post = Post.find_by(id: data["postId"])
      return unless post && guardian.can_edit_form_submission?(post)
      submission = post.form_submission
      return unless submission && submission.template_id.to_s == form["id"].to_s
      draft = submission.with_answers(form["answers"], validate: false)
      return if draft.render.length > SiteSetting.max_post_length
    else
      return
    end
    JSON.generate(data)
  rescue JSON::JSONError, ArgumentError, FormTemplate::InvalidAnswers
    nil
  end
end
