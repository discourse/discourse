# frozen_string_literal: true

RSpec.describe WebHookAdministration do
  fab!(:admin)
  fab!(:web_hook)
  fab!(:event) { Fabricate(:web_hook_event, web_hook:) }

  let(:arguments) do
    {
      guardian: admin.guardian,
      webhook_id: web_hook.id,
      event_id: event.id,
      fingerprint: web_hook.destination_fingerprint,
      expected_event_status: event.status,
      confirmations: {
        "confirm_redelivery" => true,
      },
    }
  end

  it "waits for a committed redelivery to be picked up by the scheduler" do
    delivery = stub_request(:post, web_hook.payload_url).to_return(status: 202)

    WebHookEvent.transaction do
      described_class.redeliver(**arguments)
      raise ActiveRecord::Rollback
    end
    expect(delivery).not_to have_been_requested

    result =
      WebHookEvent.transaction do
        DiscourseMcp::Tools::RedeliverWebhookEvent.call(
          arguments: {
            "webhook_id" => web_hook.id,
            "event_id" => event.id,
            "expected_event_status" => event.status,
            "expected_destination_fingerprint" => web_hook.destination_fingerprint,
            "confirm_redelivery" => true,
          },
          request_context: instance_double(DiscourseMcp::RequestContext, guardian: admin.guardian),
        )
      end
    expect(result[:structuredContent]).to include(
      pending: true,
      attempted: false,
      delivery_succeeded: false,
    )
    output_schema =
      DiscourseMcp.registry.find(:tool, "discourse_redeliver_webhook_event").output_schema
    expect(
      JSONSchemer.schema(output_schema).valid?(result[:structuredContent].deep_stringify_keys),
    ).to eq(true)
    expect(delivery).not_to have_been_requested

    Jobs::RedeliverWebHookEvents.new.execute({})
    expect(delivery).to have_been_requested.once
    expect(event.reload.status).to eq(202)
  end

  it "discards a pending approval when the signing key changes" do
    delivery = stub_request(:post, web_hook.payload_url).to_return(status: 202)

    WebHookEvent.transaction { described_class.redeliver(**arguments) }
    web_hook.update!(secret: "a replacement webhook signing key")

    Jobs::RedeliverWebHookEvents.new.execute({})

    expect(delivery).not_to have_been_requested
    expect(event.reload.redelivering_webhook_event).to be_nil
  end

  it "returns an event-not-found error and clears the claim when retention purges the event" do
    delivery = stub_request(:post, web_hook.payload_url).to_return(status: 202)
    event.update!(created_at: (SiteSetting.retain_web_hook_events_period_days + 1).days.ago)
    allow(RedeliveringWebhookEvent).to receive(
      :reserve,
    ).and_wrap_original do |reserve, *args, **options, &block|
      reserve.call(*args, **options, &block).tap { WebHookEvent.purge_old }
    end

    expect do described_class.redeliver(**arguments) end.to raise_error(
      WebHookAdministration::Failure,
    ) { |error| expect(error.code).to eq(:webhook_event_not_found) }
    expect(RedeliveringWebhookEvent).not_to exist(web_hook_event_id: event.id)
    expect(delivery).not_to have_been_requested
  end
end
