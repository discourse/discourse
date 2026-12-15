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
    it "keeps membership under host-list control for current and restored reports" do
      cohost = Fabricate(:user)
      replacement = Fabricate(:user)
      group = Fabricate(:group)
      event.update!(host_user_ids: [cohost.id])
      Fabricate(:event_registration, event:)
      report!
      original = summary.topic
      original.trash!(Discourse.system_user)
      Fabricate(:event_registration, event:)
      report!
      current = summary.topic
      expect(current.id).not_to eq(original.id)

      SiteSetting.discourse_events_enabled = false
      event.update!(host_user_ids: [replacement.id])
      original.recover!(Discourse.system_user)
      [original, current].each do |topic|
        expect(topic.allowed_users.reload).to contain_exactly(
          event.post.user,
          replacement,
          Discourse.system_user,
        )
        expect(replacement.guardian.can_invite_to?(topic)).to be(false)
        expect(event.post.user.guardian.can_convert_topic?(topic)).to be(false)
        expect(event.post.user.guardian.can_invite_group_to_private_message?(group, topic)).to be(
          false,
        )
        expect(topic.topic_allowed_users.build(user: cohost)).not_to be_valid
        expect(topic.topic_allowed_groups.build(group: group)).not_to be_valid
      end
    end

    it "keeps the reports private if another event is created on the same post" do
      Fabricate(:event_registration, event:)
      report!
      original = summary.topic
      event_post = event.post
      event.destroy!
      replacement = Fabricate(:event, post: event_post)
      Fabricate(:event_registration, event: replacement)
      described_class.new.execute(event_id: replacement.id)

      original.reload.custom_fields["other"] = "value"
      original.save_custom_fields
      expect(original.reload.allowed_users).to contain_exactly(Discourse.system_user)
      expect(original.event_registration_report?).to be(true)
      expect(Topic.find(replacement.reload.registration_topic_id).allowed_users).to include(
        event_post.user,
      )
    end

    it "keeps report recipients in sync with the event category and its group membership" do
      cohost = Fabricate(:user)
      event.update!(host_user_ids: [cohost.id])
      group = Fabricate(:group)
      category = Fabricate(:private_category, group:)
      event.post.topic.change_category_to_id(category.id)
      Fabricate(:event_registration, event:)
      report!
      recipients = summary.topic.allowed_users
      expect(recipients).not_to include(cohost)
      group.add(cohost)
      expect(recipients.reload).to include(cohost)
      SiteSetting.discourse_events_enabled = false
      group.remove(cohost)
      expect(recipients.reload).not_to include(cohost)
      category.set_permissions(everyone: :full)
      category.save!
      expect(recipients.reload).to include(cohost)
      event.post.topic.change_category_to_id(Fabricate(:private_category, group:).id)
      expect(recipients.reload).not_to include(cohost)
    end

    it "updates report recipients when the event post changes owners" do
      previous = Fabricate(:admin)
      replacement = Fabricate(:user)
      post = create_post_with_event(previous, 'status="public"', 1.day.from_now)
      Fabricate(:event_registration, event: post.event)
      described_class.new.execute(event_id: post.id)
      recipients = Topic.find(post.event.reload.registration_topic_id).allowed_users
      post.set_owner(replacement, previous)
      expect(recipients.reload.pluck(:id)).to contain_exactly(
        replacement.id,
        Discourse.system_user.id,
      )
    end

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

    it "keeps the all-day calendar date west of UTC with and without local dates" do
      event.update!(
        all_day: true,
        timezone: "America/Los_Angeles",
        original_starts_at: Time.utc(2030, 7, 15),
      )

      SiteSetting.discourse_local_dates_enabled = true
      registration = Fabricate(:event_registration, event: event.reload)
      report!
      expect(Post.find(registration.reload.report_post_id).raw).to include(
        "**Event date:** [date=2030-07-15]",
      )

      SiteSetting.discourse_local_dates_enabled = false
      second = Fabricate(:event_registration, event:)
      report!
      expect(Post.find(second.reload.report_post_id).raw).to include(
        "**Event date:** July 15, 2030",
      )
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
