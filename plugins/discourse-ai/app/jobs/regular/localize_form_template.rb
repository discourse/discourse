# frozen_string_literal: true

module Jobs
  class LocalizeFormTemplate < ::Jobs::Base
    sidekiq_options retry: 3
    cluster_concurrency 1

    def execute(args)
      return if !DiscourseAi::Translation::FormTemplateLocalizer.enabled?

      form_template = FormTemplate.find_by(id: args[:form_template_id])
      return if form_template&.locale.blank?

      locale = args[:locale]
      return if !DiscourseAi::Translation.locales.include?(locale)
      return if LocaleNormalizer.is_same?(form_template.locale, locale)

      DiscourseAi::Translation::FormTemplateLocalizer.new(form_template, locale).localize!
    end
  end
end
