# frozen_string_literal: true

RSpec.describe Topic::SetSlowMode do
  describe described_class::Contract, type: :model do
    it { is_expected.to validate_presence_of(:topic_id) }
    it { is_expected.to validate_presence_of(:seconds) }
    it { is_expected.to allow_value(0, 600).for(:seconds) }
    it { is_expected.not_to allow_value(-1).for(:seconds) }

    context "when slow mode is enabled" do
      subject(:contract) { described_class.new(topic_id: 1, seconds: 3600) }

      it { is_expected.to validate_length_of(:notice).is_at_most(TopicSlowMode::MAX_NOTICE_LENGTH) }
    end
  end

  describe ".call" do
    subject(:result) { described_class.call(params:, **dependencies) }

    fab!(:acting_user, :admin)
    fab!(:topic)
    fab!(:group)

    let(:params) { { topic_id:, seconds:, enabled_until:, allowed_group_ids:, notice: } }
    let(:dependencies) { { guardian: acting_user.guardian } }
    let(:topic_id) { topic.id }
    let(:seconds) { 3600 }
    let(:enabled_until) { 2.days.from_now.change(usec: 0).iso8601 }
    let(:allowed_group_ids) { [group.id] }
    let(:notice) { "Please **slow down**.<script>alert(1)</script>" }

    context "when contract is invalid" do
      let(:seconds) { -1 }

      it { is_expected.to fail_a_contract }
    end

    context "when topic is not found" do
      let(:topic_id) { 0 }

      it { is_expected.to fail_to_find_a_model(:topic) }
    end

    context "when acting user cannot moderate the topic" do
      fab!(:acting_user, :user)

      it { is_expected.to fail_a_policy(:can_moderate_topic) }
    end

    context "when an allowed group does not exist" do
      let(:allowed_group_ids) { [999_999] }

      it { is_expected.to fail_a_policy(:allowed_groups_valid) }
    end

    context "when an allowed group is not visible to the acting user" do
      fab!(:acting_user, :moderator)
      fab!(:owners_group) { Fabricate(:group, visibility_level: Group.visibility_levels[:owners]) }
      let(:allowed_group_ids) { [owners_group.id] }

      it { is_expected.to fail_a_policy(:allowed_groups_valid) }
    end

    context "when a non-staff moderator edits rules that include a group they can't see" do
      fab!(:acting_user) { Fabricate(:user, trust_level: TrustLevel[4]) }
      fab!(:staff_group) { Fabricate(:group, visibility_level: Group.visibility_levels[:staff]) }
      let(:allowed_group_ids) { [] }

      before { TopicSlowMode.create!(topic:, allowed_group_ids: [staff_group.id]) }

      it { is_expected.to fail_a_policy(:can_edit_existing_rules) }
    end

    context "when a moderator edits rules that include an owners-only group" do
      fab!(:acting_user, :moderator)
      fab!(:owners_group) { Fabricate(:group, visibility_level: Group.visibility_levels[:owners]) }
      let(:allowed_group_ids) { [] }

      before { TopicSlowMode.create!(topic:, allowed_group_ids: [owners_group.id]) }

      it { is_expected.to fail_a_policy(:can_edit_existing_rules) }
    end

    context "when enabling slow mode with groups, notice, and timer" do
      it "updates slow mode settings, cooks and sanitizes the notice, sets timer, logs details, and publishes reload" do
        messages =
          MessageBus.track_publish("/topic/#{topic.id}") { expect(result).to run_successfully }

        topic.reload
        slow_mode = topic.topic_slow_mode
        expect(topic.slow_mode_seconds).to eq(3600)
        expect(slow_mode.allowed_group_ids).to eq([group.id])
        expect(slow_mode.notice).to eq("Please **slow down**.<script>alert(1)</script>")
        expect(slow_mode.cooked_notice).to include("<strong>slow down</strong>")
        expect(slow_mode.cooked_notice).not_to include("<script>")
        expect(topic.slow_mode_topic_timer.execute_at).to eq_time(Time.iso8601(enabled_until))

        log = UserHistory.last
        expect(log.action).to eq(UserHistory.actions[:topic_slow_mode_set])
        expect(log.details).to include("interval: 3600")
        expect(log.details).to include("allowed_groups: #{group.name}")
        expect(log.details).to include("notice: #{slow_mode.notice}")
        expect(messages.map(&:data)).to contain_exactly(reload_topic: true)
      end
    end

    context "when topic is in a private category" do
      fab!(:category_group, :group)
      fab!(:private_category) { Fabricate(:private_category, group: category_group) }
      fab!(:private_topic) { Fabricate(:topic, category: private_category) }
      let(:topic_id) { private_topic.id }

      it "scopes the MessageBus reload to the topic's secure audience for service and ClearSlowMode" do
        messages =
          MessageBus.track_publish("/topic/#{private_topic.id}") do
            expect(result).to run_successfully
          end

        expect(messages.size).to eq(1)
        expect(messages.first.data).to eq(reload_topic: true)
        expect(messages.first.group_ids).to contain_exactly(category_group.id)

        timer = private_topic.reload.slow_mode_topic_timer
        timer.update_column(:execute_at, 1.minute.ago)
        clear_messages =
          MessageBus.track_publish("/topic/#{private_topic.id}") do
            Jobs::ClearSlowMode.new.execute(topic_timer_id: timer.id)
          end

        expect(clear_messages.size).to eq(1)
        expect(clear_messages.first.data).to eq(reload_topic: true)
        expect(clear_messages.first.group_ids).to contain_exactly(category_group.id)
      end
    end

    context "when updating settings while keeping slow_mode_seconds unchanged" do
      before do
        topic.update!(slow_mode_seconds: 3600)
        TopicSlowMode.create!(topic:, allowed_group_ids: [group.id], notice: "Old notice")
      end

      let(:allowed_group_ids) { [] }
      let(:notice) { nil }
      let(:enabled_until) { nil }

      it "touches topic.updated_at and removes the TopicSlowMode row when cleared" do
        original_updated_at = topic.updated_at
        freeze_time(1.minute.from_now) do
          expect(result).to run_successfully
          expect(topic.reload.updated_at).to be > original_updated_at
          expect(topic.topic_slow_mode).to be_nil
        end
      end
    end

    context "when disabling slow mode" do
      before do
        topic.update!(slow_mode_seconds: 3600)
        TopicSlowMode.create!(topic:, allowed_group_ids: [group.id], notice: "Active notice")
        topic.set_or_create_timer(TopicTimer.types[:clear_slow_mode], 1.day.from_now)
      end

      let(:seconds) { 0 }

      it "clears groups, notice, and timer, logs removal, and publishes reload" do
        messages =
          MessageBus.track_publish("/topic/#{topic.id}") { expect(result).to run_successfully }

        topic.reload
        expect(topic.slow_mode_seconds).to eq(0)
        expect(topic.topic_slow_mode).to be_nil
        expect(topic.slow_mode_topic_timer).to be_nil
        expect(UserHistory.last.action).to eq(UserHistory.actions[:topic_slow_mode_removed])
        expect(messages.map(&:data)).to contain_exactly(reload_topic: true)
      end
    end
  end
end
