# frozen_string_literal: true

Fabricator(:support_category, from: :category) do
  after_create do |category|
    category.enable_accepted_answers = true
    category.save!
  end
end
