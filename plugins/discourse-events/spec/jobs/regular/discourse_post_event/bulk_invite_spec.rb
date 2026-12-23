# frozen_string_literal: true

describe Jobs::DiscoursePostEventBulkInvite do
  let(:user_1) { Fabricate(:user, admin: true, refresh_auto_groups: true) }
  let(:topic_1) { Fabricate(:topic, user: user_1) }
  let(:post_1) { Fabricate(:post, topic: topic_1) }
  let(:post_event_1) { Fabricate(:event, post: post_1, status: "private") }

  before do
    freeze_time DateTime.parse("2018-11-10 12:00")
    Jobs.run_immediately!
    SiteSetting.discourse_events_enabled = true
    SiteSetting.discourse_post_event_enabled = true
  end

  describe "#execute" do
    context "with invalid params" do
      context "with no invitees given" do
        it "raises an invalid parameters errors" do
          expect {
            Jobs::DiscoursePostEventBulkInvite.new.execute(current_user_id: 1, event_id: 1)
          }.to raise_error(Discourse::InvalidParameters)
        end
      end

      context "with no current_user_id given" do
        it "raises an invalid parameters errors" do
          expect {
            Jobs::DiscoursePostEventBulkInvite.new.execute(
              invitees: [{ identifier: "bob", attendance: "going" }],
              event_id: 1,
            )
          }.to raise_error(Discourse::InvalidParameters)
        end
      end

      context "with no event_id given" do
        it "raises an invalid parameters errors" do
          expect {
            Jobs::DiscoursePostEventBulkInvite.new.execute(
              invitees: [{ identifier: "bob", attendance: "going" }],
              current_user_id: 1,
            )
          }.to raise_error(Discourse::InvalidParameters)
        end
      end
    end

    context "with valid params" do
      context "when current user can’t act on event" do
        let(:lurker) { Fabricate(:user) }

        it "raises an error" do
          expect {
            Jobs::DiscoursePostEventBulkInvite.new.execute(
              event_id: post_event_1.id,
              invitees: [{ identifier: "bob", attendance: "going" }],
              current_user_id: lurker.id,
            )
          }.to raise_error(Discourse::InvalidAccess)
        end
      end

      context "when current user can act on event" do
        let(:invitee_1) { Fabricate(:user) }
        let(:invitee_2) { Fabricate(:user) }
        let(:invitee_3) { Fabricate(:user) }
        let(:invitee_4) { Fabricate(:user) }
        let(:group_1) do
          Fabricate(:group).tap do |g|
            g.add(invitee_1)
            g.add(invitee_2)
            g.save!
          end
        end
        let(:valid_params) do
          {
            event_id: post_event_1.id,
            invitees: [
              { "identifier" => group_1.name, "attendance" => "not_going" },
              { "identifier" => invitee_3.username, "attendance" => "interested" },
              { "identifier" => invitee_4.username, "attendance" => "going" },
              { "identifier" => "non_existent", "attendance" => "going" },
            ],
            current_user_id: user_1.id,
          }
        end

        context "when the event is private" do
          it "creates the invitees" do
            SystemMessage
              .expects(:create_from_system_user)
              .with(
                user_1,
                :discourse_post_event_bulk_invite_failed,
                processed: 1,
                failed: 3,
                logs:
                  "[#{Time.zone.now}] Couldn't find user or group: '#{invitee_3.username}' or the groups provided contained no users. Note that public events can't bulk invite groups. And other events can't bulk invite usernames.\n[#{Time.zone.now}] Couldn't find user or group: '#{invitee_4.username}' or the groups provided contained no users. Note that public events can't bulk invite groups. And other events can't bulk invite usernames.\n[#{Time.zone.now}] Couldn't find user or group: 'non_existent' or the groups provided contained no users. Note that public events can't bulk invite groups. And other events can't bulk invite usernames.",
                # rubocop:enable Layout/LineLength
              )
              .once

            Jobs::DiscoursePostEventBulkInvite.new.execute(valid_params)

            invitee_klass = DiscourseEvents::Events::Invitee

            expect(invitee_klass.count).to eq(2)
            expect(invitee_klass.find_by(user_id: invitee_1.id).status).to eq(
              invitee_klass.statuses[:not_going],
            )
            expect(invitee_klass.find_by(user_id: invitee_2.id).status).to eq(
              invitee_klass.statuses[:not_going],
            )
            expect(invitee_klass.find_by(user_id: invitee_3)).to eq(nil)
            expect(invitee_klass.find_by(user_id: invitee_4)).to eq(nil)
          end

          it "sets the attendance to going by default" do
            SystemMessage.expects(:create_from_system_user).with(
              user_1,
              :discourse_post_event_bulk_invite_succeeded,
              processed: 1,
            )

            invitee_klass = DiscourseEvents::Events::Invitee

            Jobs::DiscoursePostEventBulkInvite.new.execute(
              event_id: post_event_1.id,
              invitees: [{ "identifier" => group_1.name }],
              current_user_id: user_1.id,
            )

            expect(invitee_klass.count).to eq(2)
            expect(invitee_klass.find_by(user_id: group_1.users[0].id).status).to eq(
              invitee_klass.statuses[:going],
            )
            expect(invitee_klass.find_by(user_id: group_1.users[1].id).status).to eq(
              invitee_klass.statuses[:going],
            )
          end
        end

        context "when the current user can't see the group's members" do
          # Moderator can edit any post but is not an admin, so member-visibility
          # checks actually apply to them.
          let(:moderator) { Fabricate(:moderator) }
          let(:mod_topic) { Fabricate(:topic, user: moderator) }
          let(:mod_post) { Fabricate(:post, topic: mod_topic) }
          let(:mod_event) { Fabricate(:event, post: mod_post, status: "private") }
          let(:hidden_member) { Fabricate(:user) }
          let(:hidden_group) do
            Fabricate(:group, members_visibility_level: Group.visibility_levels[:owners]).tap do |g|
              g.add(hidden_member)
              g.save!
            end
          end

          it "filters out the group even when invitee args use string keys" do
            Jobs::DiscoursePostEventBulkInvite.new.execute(
              event_id: mod_event.id,
              invitees: [{ "identifier" => hidden_group.name, "attendance" => "going" }],
              current_user_id: moderator.id,
            )

            expect(DiscourseEvents::Events::Invitee.where(post_id: mod_post.id)).to be_empty
          end

          it "filters out the group when the identifier is not a string" do
            numeric_group =
              Fabricate(
                :group,
                name: "20261127",
                members_visibility_level: Group.visibility_levels[:owners],
              ).tap { |g| g.add(hidden_member) }

            Jobs::DiscoursePostEventBulkInvite.new.execute(
              event_id: mod_event.id,
              invitees: [{ "identifier" => numeric_group.name.to_i, "attendance" => "going" }],
              current_user_id: moderator.id,
            )

            expect(DiscourseEvents::Events::Invitee.where(post_id: mod_post.id)).to be_empty
            expect(mod_event.reload.raw_invitees).to be_nil
          end
        end

        context "when the event is public" do
          before { post_event_1.update_with_params!(status: 1) }

          it "leaves registration to the invitee and preserves existing RSVPs" do
            post_event_1.update!(
              registration_form: {
                title: "Workshop",
                fields: [{ id: "meal", label: "Meal", type: "text", required: true }],
              },
              max_attendees: 1,
            )
            going =
              post_event_1.invitees.create!(
                user: invitee_3,
                status: DiscourseEvents::Events::Invitee.statuses[:going],
              )
            described_class.new.execute(
              event_id: post_event_1.id,
              invitees: [
                { identifier: invitee_4.username },
                { identifier: invitee_3.username, attendance: "going" },
              ],
              recurring: true,
              current_user_id: user_1.id,
            )
            expect(post_event_1.invitees.find_by!(user: invitee_4)).to have_attributes(
              status: nil,
              notified: true,
              recurring: false,
            )
            expect(going.reload).to be_going
            expect(going).not_to be_recurring
            expect(post_event_1.going_count).to eq(1)
            expect(post_event_1.registrations).to be_empty
          end

          it "creates the invitees" do
            SystemMessage
              .expects(:create_from_system_user)
              .with(
                user_1,
                :discourse_post_event_bulk_invite_failed,
                processed: 2,
                failed: 2,
                logs:
                  # rubocop:disable Layout/LineLength
                  "[#{Time.zone.now}] Couldn't find user or group: '#{group_1.name}' or the groups provided contained no users. Note that public events can't bulk invite groups. And other events can't bulk invite usernames.\n[#{Time.zone.now}] Couldn't find user or group: 'non_existent' or the groups provided contained no users. Note that public events can't bulk invite groups. And other events can't bulk invite usernames.",
                # rubocop:enable Layout/LineLength
              )
              .once

            Jobs::DiscoursePostEventBulkInvite.new.execute(valid_params)

            invitee_klass = DiscourseEvents::Events::Invitee

            expect(invitee_klass.count).to eq(2)
            expect(invitee_klass.find_by(user_id: invitee_1)).to eq(nil)
            expect(invitee_klass.find_by(user_id: invitee_2)).to eq(nil)
            expect(invitee_klass.find_by(user_id: invitee_3.id).status).to eq(
              invitee_klass.statuses[:interested],
            )
            expect(invitee_klass.find_by(user_id: invitee_4.id).status).to eq(
              invitee_klass.statuses[:going],
            )
          end

          it "skips an unrecognized attendance instead of corrupting the invitee" do
            invitee_klass = DiscourseEvents::Events::Invitee

            Jobs::DiscoursePostEventBulkInvite.new.execute(
              event_id: post_event_1.id,
              invitees: [{ "identifier" => invitee_3.username, "attendance" => "interested" }],
              current_user_id: user_1.id,
            )
            expect(invitee_klass.find_by(user_id: invitee_3.id).status).to eq(
              invitee_klass.statuses[:interested],
            )

            # An attendance value that is not a real status (e.g. a malformed CSV
            # row) is skipped: the existing invitee keeps its status rather than
            # being saved with a null status.
            Jobs::DiscoursePostEventBulkInvite.new.execute(
              event_id: post_event_1.id,
              invitees: [{ "identifier" => invitee_3.username, "attendance" => "bogus" }],
              current_user_id: user_1.id,
            )
            expect(invitee_klass.find_by(user_id: invitee_3.id).status).to eq(
              invitee_klass.statuses[:interested],
            )
          end

          it "reports a failed invite for a new going attendee at capacity" do
            post_event_1.update!(max_attendees: 1)
            Fabricate(
              :post_event_invitee,
              event: post_event_1,
              user: invitee_4,
              status: DiscourseEvents::Events::Invitee.statuses[:going],
            )

            SystemMessage.expects(:create_from_system_user).with(
              user_1,
              :discourse_post_event_bulk_invite_failed,
              processed: 1,
              failed: 1,
              logs:
                "[#{Time.zone.now}] Skipping '#{invitee_3.username}' due to max attendees reached",
            )

            Jobs::DiscoursePostEventBulkInvite.new.execute(
              event_id: post_event_1.id,
              invitees: [{ "identifier" => invitee_3.username, "attendance" => "going" }],
              current_user_id: user_1.id,
            )

            expect(post_event_1.invitees.pluck(:user_id)).to contain_exactly(invitee_4.id)
          end

          it "updates recurrence scope when a going attendee is bulk invited again at capacity" do
            post_event_1.update!(max_attendees: 1)
            invitee_klass = DiscourseEvents::Events::Invitee
            invitee_klass.create_attendance!(invitee_4.id, post_event_1.id, :going)

            job_args = {
              event_id: post_event_1.id,
              invitees: [{ "identifier" => invitee_4.username, "attendance" => "going" }],
              recurring: true,
              current_user_id: user_1.id,
            }

            Jobs::DiscoursePostEventBulkInvite.new.execute(job_args)
            expect(invitee_klass.find_by(user_id: invitee_4.id)).to be_recurring

            Jobs::DiscoursePostEventBulkInvite.new.execute(job_args.merge(recurring: false))
            expect(invitee_klass.find_by(user_id: invitee_4.id)).not_to be_recurring
          end

          it "does not mark non-going attendees as recurring" do
            Jobs::DiscoursePostEventBulkInvite.new.execute(
              event_id: post_event_1.id,
              invitees: [{ "identifier" => invitee_3.username, "attendance" => "interested" }],
              recurring: true,
              current_user_id: user_1.id,
            )

            expect(
              DiscourseEvents::Events::Invitee.find_by(user_id: invitee_3.id),
            ).not_to be_recurring
          end
        end
      end
    end
  end
end
