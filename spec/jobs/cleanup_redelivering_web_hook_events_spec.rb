# frozen_string_literal: true

RSpec.describe Jobs::CleanupRedeliveringWebHookEvents do
  subject(:job) { described_class.new }

  fab!(:redelivering_webhook_event1) do
    Fabricate(:redelivering_webhook_event, created_at: Time.now)
  end

  fab!(:redelivering_webhook_event2) do
    Fabricate(:redelivering_webhook_event, created_at: 9.hours.ago)
  end

  it "expires unstarted approvals and preserves a recent delivery attempt" do
    pending_approval =
      Fabricate(
        :redelivering_webhook_event,
        processing: true,
        approved_redelivery: {
          started: false,
        },
        created_at: 9.hours.ago,
        updated_at: 9.hours.ago,
      )
    started_approval =
      Fabricate(
        :redelivering_webhook_event,
        processing: true,
        approved_redelivery: {
          started: true,
        },
        created_at: 9.hours.ago,
      )

    expect(RedeliveringWebhookEvent.pending).not_to exist(pending_approval.id)

    job.execute({})

    expect(RedeliveringWebhookEvent.pluck(:id)).to contain_exactly(
      redelivering_webhook_event1.id,
      started_approval.id,
    )
  end
end
