# frozen_string_literal: true

class AdminFormTemplateSerializer < ApplicationSerializer
  attributes :id, :name, :locale, :template, :output_template

  has_many :localizations, serializer: FormTemplateLocalizationSerializer, embed: :objects

  def include_localizations?
    @options[:include_localizations]
  end
end
