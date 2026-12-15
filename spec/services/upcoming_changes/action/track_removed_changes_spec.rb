# frozen_string_literal: true

RSpec.describe UpcomingChanges::Action::TrackRemovedChanges do
  fab!(:admin_1) { Fabricate(:admin, last_seen_at: 1.minute.ago) }
  fab!(:admin_2) { Fabricate(:admin, last_seen_at: 1.minute.ago) }

  let(:scoped_events) do
    UpcomingChangeEvent.where(
      upcoming_change_name: %i[enable_upload_debug_mode show_user_menu_avatars old_removed_change],
    )
  end

  before do
    mock_upcoming_change_metadata(
      {
        enable_upload_debug_mode: {
          impact: "other,developers",
          status: :experimental,
          impact_type: "other",
          impact_role: "developers",
        },
        show_user_menu_avatars: {
          impact: "feature,all_members",
          status: :beta,
          impact_type: "feature",
          impact_role: "all_members",
        },
      },
    )
  end

  describe ".call" do
    subject(:result) { described_class.call(all_admins: [admin_1, admin_2]) }

    before do
      UpcomingChangeEvent.create!(event_type: :added, upcoming_change_name: :old_removed_change)
      scoped_events.where(event_type: :removed).delete_all
    end

    it "creates a removed event for changes no longer in site settings" do
      expect { result }.to change {
        UpcomingChangeEvent.where(
          event_type: :removed,
          upcoming_change_name: :old_removed_change,
        ).count
      }.by(1)
    end

    it "returns the removed changes" do
      expect(result).to include(:old_removed_change)
    end

    it "does not create a removed event for current changes" do
      expect { result }.not_to change {
        scoped_events.where(
          event_type: :removed,
          upcoming_change_name: :enable_upload_debug_mode,
        ).count
      }
    end

    context "when admin notifications reference removed changes" do
      def create_upcoming_change_notification(user:, type:, data:, read: false)
        Notification.create!(
          user: user,
          notification_type: Notification.types[type],
          read: read,
          data: data.to_json,
          skip_send_email: true,
        )
      end

      it "deletes single-change notifications (both read and unread) and shelved records, and publishes only for affected admins" do
        promoted_notification =
          create_upcoming_change_notification(
            user: admin_1,
            type: :upcoming_change_automatically_promoted,
            read: false,
            data: {
              upcoming_change_names: ["old_removed_change"],
              upcoming_change_humanized_names: ["Old Removed Change"],
              count: 1,
            },
          )
        available_notification =
          create_upcoming_change_notification(
            user: admin_1,
            type: :upcoming_change_available,
            read: true,
            data: {
              upcoming_change_names: ["old_removed_change"],
              upcoming_change_humanized_names: ["Old Removed Change"],
              count: 1,
            },
          )
        ShelvedNotification.create!(notification: promoted_notification)

        messages = MessageBus.track_publish { result }

        notification_channels = messages.map(&:channel)
        expect(notification_channels).to include("/notification/#{admin_1.id}")
        expect(notification_channels).not_to include("/notification/#{admin_2.id}")
        expect(Notification.exists?(promoted_notification.id)).to eq(false)
        expect(Notification.exists?(available_notification.id)).to eq(false)
        expect(ShelvedNotification.exists?(notification_id: promoted_notification.id)).to eq(false)
      end

      it "deletes legacy singular-format notifications for removed changes" do
        legacy_notification =
          create_upcoming_change_notification(
            user: admin_1,
            type: :upcoming_change_automatically_promoted,
            data: {
              upcoming_change_name: "old_removed_change",
              upcoming_change_humanized_name: "Old Removed Change",
            },
          )

        result

        expect(Notification.exists?(legacy_notification.id)).to eq(false)
      end

      it "prunes removed changes from consolidated notifications while keeping active ones" do
        merged_notification =
          create_upcoming_change_notification(
            user: admin_1,
            type: :upcoming_change_automatically_promoted,
            data: {
              upcoming_change_names: %w[enable_upload_debug_mode old_removed_change],
              upcoming_change_humanized_names: ["Enable upload debug mode", "Old Removed Change"],
              count: 2,
            },
          )

        result

        parsed = JSON.parse(merged_notification.reload.data)
        expect(parsed["upcoming_change_names"]).to eq(["enable_upload_debug_mode"])
        expect(parsed["upcoming_change_humanized_names"]).to eq(["Enable upload debug mode"])
        expect(parsed["count"]).to eq(1)
      end

      it "deletes a consolidated notification when all of its changes are removed" do
        UpcomingChangeEvent.create!(
          event_type: :added,
          upcoming_change_name: :another_removed_change,
        )
        merged_notification =
          create_upcoming_change_notification(
            user: admin_1,
            type: :upcoming_change_available,
            data: {
              upcoming_change_names: %w[old_removed_change another_removed_change],
              upcoming_change_humanized_names: ["Old Removed Change", "Another Removed Change"],
              count: 2,
            },
          )

        result

        expect(Notification.exists?(merged_notification.id)).to eq(false)
      end

      it "updates overflowed consolidated notification counts accurately" do
        UpcomingChangeEvent.create!(event_type: :added, upcoming_change_name: :removed_change_2)
        UpcomingChangeEvent.create!(event_type: :added, upcoming_change_name: :removed_change_3)
        UpcomingChangeEvent.create!(event_type: :added, upcoming_change_name: :removed_change_4)

        overflow_several_remaining =
          create_upcoming_change_notification(
            user: admin_1,
            type: :upcoming_change_automatically_promoted,
            data: {
              upcoming_change_names: %w[
                enable_upload_debug_mode
                show_user_menu_avatars
                change_three
                change_four
                old_removed_change
              ],
              upcoming_change_humanized_names: [
                "Enable upload debug mode",
                "Show user menu avatars",
                "Change three",
                "Change four",
                "Old Removed Change",
              ],
              count: 7,
            },
          )

        overflow_one_remaining =
          create_upcoming_change_notification(
            user: admin_2,
            type: :upcoming_change_automatically_promoted,
            data: {
              upcoming_change_names: %w[
                enable_upload_debug_mode
                old_removed_change
                removed_change_2
                removed_change_3
                removed_change_4
              ],
              upcoming_change_humanized_names: [
                "Enable upload debug mode",
                "Old Removed Change",
                "Removed Change 2",
                "Removed Change 3",
                "Removed Change 4",
              ],
              count: 7,
            },
          )

        result

        parsed_several = JSON.parse(overflow_several_remaining.reload.data)
        expect(parsed_several["upcoming_change_names"]).to eq(
          %w[enable_upload_debug_mode show_user_menu_avatars change_three change_four],
        )
        expect(parsed_several["count"]).to eq(6)

        parsed_one = JSON.parse(overflow_one_remaining.reload.data)
        expect(parsed_one["upcoming_change_names"]).to eq(["enable_upload_debug_mode"])
        expect(parsed_one["upcoming_change_humanized_names"]).to eq(["Enable upload debug mode"])
        expect(parsed_one["count"]).to eq(1)
      end

      it "leaves unrelated upcoming change notifications and other notification types untouched" do
        active_uc_notification =
          create_upcoming_change_notification(
            user: admin_1,
            type: :upcoming_change_available,
            data: {
              upcoming_change_names: ["enable_upload_debug_mode"],
              upcoming_change_humanized_names: ["Enable upload debug mode"],
              count: 1,
            },
          )
        mentioned_notification =
          Fabricate(:notification, user: admin_1, notification_type: Notification.types[:mentioned])

        result

        expect(Notification.exists?(active_uc_notification.id)).to eq(true)
        expect(Notification.exists?(mentioned_notification.id)).to eq(true)
      end
    end

    context "when there are previously removed changes" do
      before do
        UpcomingChangeEvent.create!(event_type: :removed, upcoming_change_name: :old_removed_change)
      end

      it "does not re-record previously removed changes" do
        expect { result }.not_to change {
          UpcomingChangeEvent.where(
            event_type: :removed,
            upcoming_change_name: :old_removed_change,
          ).count
        }
      end

      it "does not include previously removed changes in result" do
        expect(result).not_to include(:old_removed_change)
      end
    end
  end
end
