# frozen_string_literal: true

class CategoryCreator
  MAX_DESCRIPTION_LENGTH = 1_000

  def self.create(guardian, attributes)
    new(guardian, attributes).create
  end

  def self.prepare(user, attributes)
    attributes = attributes.with_indifferent_access
    category = Category.new
    begin
      category.assign_attributes(attributes.merge(user:))
    rescue ArgumentError => error
      category.errors.add(:base, error.message)
      return category
    end

    if attributes[:description].present? && attributes[:description].length > MAX_DESCRIPTION_LENGTH
      category.errors.add(
        :base,
        I18n.t("category.errors.description_too_long", count: MAX_DESCRIPTION_LENGTH),
      )
    end

    category
  end

  def initialize(guardian, attributes)
    @guardian = guardian
    @attributes = attributes.to_h.with_indifferent_access
  end

  def create
    guardian.ensure_can_create!(Category)
    category = self.class.prepare(guardian.user, attributes)
    guardian.ensure_can_edit!(category.parent_category) if category.parent_category
    return category if category.errors.present?

    Category.transaction do
      if category.save
        StaffActionLogger.new(guardian.user).log_category_creation(category)
        AdminOnboarding.complete_step("create_category", guardian.user)
      end
    end

    category
  end

  private

  attr_reader :guardian, :attributes
end
