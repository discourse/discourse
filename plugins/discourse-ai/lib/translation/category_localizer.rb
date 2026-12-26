# frozen_string_literal: true

module DiscourseAi
  module Translation
    class CategoryLocalizer
      def self.localize(
        category,
        target_locale = I18n.locale,
        short_text_llm_model: nil,
        post_raw_llm_model: nil,
        fields: nil
      )
        return if category.blank? || target_locale.blank?

        target_locale = target_locale.to_s.sub("-", "_")
        localization =
          CategoryLocalization.find_or_initialize_by(
            category_id: category.id,
            locale: target_locale,
          )
        fields = %w[name description] if fields.blank? || localization.new_record?

        if fields.include?("name")
          localization.name =
            ShortTextTranslator.new(
              text: category.name,
              content_description: category.description_excerpt,
              target_locale:,
              llm_model: short_text_llm_model,
            ).translate
        end

        if fields.include?("description")
          source = description_source(category)
          localization.description =
            if source.present?
              PostRawTranslator.new(
                text: source,
                target_locale:,
                llm_model: post_raw_llm_model,
              ).translate
            else
              ""
            end
        end
        localization.save!
        localization
      end

      def self.description_source(category)
        if category.description_mode_simple?
          category.simple_description
        else
          category.description_excerpt
        end
      end
    end
  end
end
