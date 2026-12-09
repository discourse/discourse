# frozen_string_literal: true

class User::PenaltyReasonContract < Service::ContractBase
  attribute :reason, :string
  attribute :reason_key, :string
  attribute :message, :string

  # Also checks preset texts, because the staff log can't store longer reasons.
  validates :reason, presence: true, length: { maximum: 300 }
  validate :reason_key_is_preset

  # API clients may send an empty key alongside a custom reason.
  def reason_key = super.presence

  # A preset wins over the text so the stored reason always matches the key.
  def reason
    preset_reason? ? StaffMessageFormat.preset_reason(reason_key) : super
  end

  private

  def preset_reason? = StaffMessageFormat.preset_reason?(reason_key)

  def reason_key_is_preset
    errors.add(:reason_key, :inclusion) if reason_key && !preset_reason?
  end
end
