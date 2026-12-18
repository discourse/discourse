# frozen_string_literal: true

class AdminFormTemplateSerializer < ApplicationSerializer
  attributes :id, :name, :locale, :template, :output_template
end
