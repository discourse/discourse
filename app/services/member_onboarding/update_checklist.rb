# frozen_string_literal: true

class MemberOnboarding::UpdateChecklist
  include Service::Base

  policy :member_onboarding_enabled
  policy :can_configure_checklist

  params do
    attribute :revision, :string
    attribute :items, :array do
      attribute :id, :integer
      attribute :title, :string
      attribute :description, :string
      attribute :link_type, :string
      attribute :url, :string
      attribute :button_text, :string

      before_validation do
        %i[title description url button_text].each do |field|
          public_send(:"#{field}=", public_send(field)&.strip)
        end
        self.description ||= ""
        self.url = MemberOnboarding::LinkTypes.settings_path(link_type) || url
      end

      validates :title, presence: true, length: { maximum: 120 }
      validates :description, length: { maximum: 1000 }
      validates :button_text, presence: true, length: { maximum: 80 }
      validates :url, length: { maximum: 2048 }
      validate :url_matches_link_type

      def fields
        attributes.slice(*MemberOnboarding::Item::EDITABLE_FIELDS)
      end

      private

      def url_matches_link_type
        errors.add(:url, :invalid) if !MemberOnboarding::LinkTypes.valid_url?(link_type, url)
      end
    end

    validates :revision, presence: true
    validates :items, length: { maximum: MemberOnboarding::Item::MAX_ITEMS }
    validate :items_given_once

    private

    def items_given_once
      return errors.add(:items, :blank) if items.nil?
      ids = items.filter_map(&:id)
      errors.add(:items, :invalid) if ids.uniq.size != ids.size
    end
  end

  lock(:member_onboarding_checklist) do
    model :current_checklist
    policy :revision_matches
    policy :items_exist
    transaction { step :save_items }
    model :checklist
  end

  private

  def member_onboarding_enabled
    SiteSetting.enable_member_onboarding
  end

  def can_configure_checklist(guardian:)
    guardian.is_admin?
  end

  def fetch_current_checklist
    MemberOnboarding::Checklist.load
  end

  def fetch_checklist
    MemberOnboarding::Checklist.load
  end

  def revision_matches(params:, current_checklist:)
    params.revision == current_checklist.revision
  end

  def items_exist(params:, current_checklist:)
    existing = current_checklist.items.map(&:id) + current_checklist.suggestions.map(&:id)
    params.items.filter_map(&:id).all? { |id| existing.include?(id) }
  end

  def save_items(params:, current_checklist:)
    records = (current_checklist.items + current_checklist.suggestions).index_by(&:id)
    kept_ids =
      params.items.each_with_index.map do |attrs, position|
        item = records[attrs.id] || MemberOnboarding::Item.new
        item.assign_fields(attrs.fields)
        item.position = position
        item.save!
        item.id
      end

    records.each_value do |item|
      next if kept_ids.include?(item.id)
      item.seeded? ? item.update!(position: nil) : item.destroy!
    end
  end
end
