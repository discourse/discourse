# frozen_string_literal: true

class FormTemplateLocalizationSerializer < ApplicationSerializer
  attributes :id, :locale, :translations
end
