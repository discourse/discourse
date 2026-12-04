# frozen_string_literal: true

RSpec.describe Jobs::ReportEventRegistrations do
  fab!(:event)
  fab!(:member, :user)

  before do
    SiteSetting.discourse_events_enabled = true
    SiteSetting.discourse_post_event_enabled = true
  end

  def report!
    described_class.new.execute(event_id: event.id)
  end

  def summary
    Topic.find(event.reload.registration_topic_id).first_post
  end

  describe "#execute" do
    it "posts a withdrawal to a new thread when the hosts deleted the PM" do
      registration = Fabricate(:event_registration, event:, member:)
      report!
      old_topic = summary.topic
      old_topic.trash!(Discourse.system_user)
      registration.update!(withdrawn_at: Time.current)

      report!

      expect(event.reload.registration_topic_id).not_to eq(old_topic.id)
      action = Post.find(registration.reload.withdrawal_post_id)
      expect(action).to have_attributes(
        topic_id: event.registration_topic_id,
        action_code: "event_registration_withdrawn_unlinked",
      )
      expect(action.custom_fields).to include("action_code_who" => member.username)
      expect(action.custom_fields).not_to have_key("action_code_path")
      expect(summary.raw).to include("**Withdrawn:** 1")
    end

    it "records submissions without a host PM when notifications are off" do
      event.update!(registration_notify: false)
      registration = Fabricate(:event_registration, event:, member:)

      report!

      expect(event.reload.registration_topic_id).to be_nil
      expect(registration.reload).to have_attributes(report_post_id: nil, report_skipped: true)
    end

    it "keeps an existing PM current without backfilling it when notifications are toggled" do
      reported = Fabricate(:event_registration, event:, member:)
      report!
      event.update!(registration_notify: false)
      skipped = Fabricate(:event_registration, event:)
      reported.update!(withdrawn_at: Time.current)

      report!
      event.update!(registration_notify: true)
      report!

      expect(reported.reload.withdrawal_post_id).to be_present
      expect(skipped.reload).to have_attributes(report_post_id: nil, report_skipped: true)
      expect(summary.raw).to include("**Registered:** 1", "**Withdrawn:** 1")
    end

    it "counts each member once in the summary" do
      Fabricate.times(2, :event_registration, event:, member:)
      report!
      expect(summary.raw).to include("**Registered:** 1")

      event.registrations.update_all(withdrawn_at: Time.current)
      report!
      expect(summary.raw).to include("**Registered:** 0", "**Withdrawn:** 1")
    end

    it "leaves the first post alone in a thread that began with a submission" do
      Fabricate(:event_registration, event:, member:)
      report!
      first_post = summary
      PostCustomField.where(
        post_id: first_post.id,
        name: DiscourseEvents::Events::Registration::SUMMARY_FIELD,
      ).delete_all
      original = first_post.raw

      Fabricate(:event_registration, event:)
      report!

      expect(first_post.reload.raw).to eq(original)
    end

    it "names the timezone of each time when local dates are disabled" do
      SiteSetting.discourse_local_dates_enabled = false
      event.update!(timezone: "America/New_York")
      registration = Fabricate(:event_registration, event:, member:)

      report!

      reply = Post.find(registration.reload.report_post_id)
      expect(reply.raw).to match(/\*\*Event date:\*\* .+ E[SD]T$/).and match(
              /\*\*Submitted:\*\* .+ UTC$/,
            )
    end
  end
end
