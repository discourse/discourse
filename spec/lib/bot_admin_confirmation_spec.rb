# frozen_string_literal: true

RSpec.describe BotAdminConfirmation do
  fab!(:admin)
  fab!(:bot)

  def request_confirmation
    described_class.publish!(
      bot:,
      guardian: admin.guardian,
      attributes: {
        timeframe: "week",
      },
      method: "email",
    ).last
  end

  it "invalidates even a loaded confirmation when the requesting admin changes email" do
    token = request_confirmation
    confirmation = described_class.find!(token)

    admin.primary_email.update!(email: "new-admin@example.com")

    expect(described_class.pending_for(bot)).to be_nil
    expect { described_class.find!(token) }.to raise_error(described_class::Expired)
    expect { confirmation.confirm! }.to raise_error(described_class::Expired)
    expect(bot.reload).not_to be_admin
  end

  it "preserves the confirmation if the transaction invalidating it rolls back" do
    token = request_confirmation
    bot.with_lock(requires_new: true) do
      described_class.invalidate!(bot.id)
      expect { described_class.find!(token) }.to raise_error(described_class::Expired)
      raise ActiveRecord::Rollback
    end

    expect(described_class.find!(token).token).to eq(token)
  end

  it "invalidates the old token but keeps a replacement published in the same transaction" do
    old_token = request_confirmation
    replacement = nil
    User.transaction do
      bot.with_lock do
        described_class.invalidate!(bot.id)
        expect { described_class.find!(old_token) }.to raise_error(described_class::Expired)
        replacement = request_confirmation
      end
    end

    expect { described_class.find!(old_token) }.to raise_error(described_class::Expired)
    expect(described_class.find!(replacement).token).to eq(replacement)
  end

  it "consumes a timeframe-change intent only once, even when the grant identity is unchanged" do
    bot.grant_admin!
    grant = bot.bot_role_grants.create!(role: :admin, timeframe: "forever", granted_by: admin)
    confirmation = described_class.find!(request_confirmation)

    User.transaction do
      confirmation.confirm!
      expect { confirmation.confirm! }.to raise_error(described_class::Expired)
    end

    expect(bot.bot_role_grants.sole.id).to eq(grant.id)
    expect(grant.reload.timeframe).to eq("week")
  end
end
