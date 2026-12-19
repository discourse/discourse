# frozen_string_literal: true

RSpec.describe Jobs::RetryEventRegistrationReports do
  fab!(:event)
  fab!(:submission) { Fabricate(:event_registration, event:, created_at: 1.hour.ago) }

  before do
    SiteSetting.discourse_events_enabled = true
    SiteSetting.discourse_post_event_enabled = true
  end

  it "holds queued reports until both Events settings are enabled" do
    %i[discourse_events_enabled discourse_post_event_enabled].each do |setting|
      Jobs.enqueue(:report_event_registrations, event_id: event.id)
      SiteSetting.public_send("#{setting}=", false)
      Jobs::ReportEventRegistrations.drain
      described_class.new.execute({})

      expect(event.reload.registration_topic_id).to be_nil
      expect(submission.reload).to have_attributes(report_post_id: nil, report_skipped: false)
      expect(Jobs::ReportEventRegistrations.jobs).to be_empty

      SiteSetting.public_send("#{setting}=", true)
    end

    described_class.new.execute({})
    Jobs::ReportEventRegistrations.drain
    expect(submission.reload.report_post_id).to be_present
  end

  it "requeues a withdrawal that was not reported" do
    Jobs::ReportEventRegistrations.new.execute(event_id: event.id)
    submission.update!(withdrawn_at: 1.hour.ago)
    Jobs::ReportEventRegistrations.clear

    described_class.new.execute({})
    Jobs::ReportEventRegistrations.drain

    expect(submission.reload.withdrawal_post_id).to be_present
  end

  it "settles submissions on events whose hosts turned notifications off" do
    event.update!(registration_notify: false)
    Jobs::ReportEventRegistrations.clear

    described_class.new.execute({})
    Jobs::ReportEventRegistrations.drain
    described_class.new.execute({})

    expect(submission.reload).to have_attributes(report_post_id: nil, report_skipped: true)
    expect(Jobs::ReportEventRegistrations.jobs).to be_empty
  end

  shared_examples "reports after restoration" do
    it "skips scheduled and already-queued reports until the source is restored" do
      record.trash!(Discourse.system_user)
      Jobs::ReportEventRegistrations.clear
      described_class.new.execute({})
      expect(Jobs::ReportEventRegistrations.jobs).to be_empty
      Jobs::ReportEventRegistrations.new.execute(event_id: event.id)
      expect(submission.reload.report_post_id).to be_nil
      expect(event.reload.registration_topic_id).to be_nil

      record.recover!
      described_class.new.execute({})
      Jobs::ReportEventRegistrations.drain
      expect(submission.reload.report_post_id).to be_present
    end
  end

  context "when the event post is trashed" do
    let(:record) { event.post }

    include_examples "reports after restoration"
  end

  context "when the event topic is trashed" do
    let(:record) { event.post.topic }

    include_examples "reports after restoration"
  end
end
