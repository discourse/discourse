# frozen_string_literal: true

RSpec.describe "Assignment publishing across transactions" do
  fab!(:admin)
  fab!(:topic, :topic_with_op)
  fab!(:private_category) { Fabricate(:private_category, group: Fabricate(:group)) }

  let(:assignment_channel) { "/staff/topic-assignment" }
  let(:topic_channel) { "/topic/#{topic.id}" }

  before { SiteSetting.assign_enabled = true }

  it "discards assignment and unassignment broadcasts and email on rollback" do
    SiteSetting.assign_mailer = AssignMailer.levels[:always]
    original = Fabricate(:topic_assignment, topic:, assigned_to: admin)
    reply = Fabricate(:post, topic:)

    messages =
      MessageBus.track_publish(assignment_channel) do
        Topic.transaction(requires_new: true) do
          Assigner.new(topic, admin).unassign
          expect(Assigner.new(reply, admin).assign(admin)).to eq(success: true)
          raise ActiveRecord::Rollback
        end
      end

    expect(messages).to be_empty
    expect(Jobs::SendAssignmentEmail.jobs).to be_empty
    expect(topic.reload.assignment).to eq(original)
    expect(reply.reload.assignment).to be_nil
  end

  it "uses the committed topic permissions for assignment updates and email" do
    recipient = Fabricate(:user)
    assignable_group = Fabricate(:group)
    assignable_group.add(recipient)
    SiteSetting.assign_allowed_on_groups = assignable_group.id
    SiteSetting.assign_mailer = AssignMailer.levels[:always]
    note = "Follow up"

    messages =
      MessageBus.track_publish do
        Topic.transaction(requires_new: true) do
          expect(Assigner.new(topic, admin).assign(recipient, note:)).to eq(success: true)
          Topic.find(topic.id).update!(category: private_category)
        end
      end

    update = messages.select { |message| message.channel == assignment_channel }.sole
    expect(update.data).to include(type: "assigned", assignment_note: note)
    expect(update.user_ids & [admin.id, recipient.id]).to eq([admin.id])
    expect(
      messages.select { |message| message.channel == topic_channel && message.data[:reload_topic] },
    ).to contain_exactly(have_attributes(group_ids: private_category.secure_group_ids))

    expect_job_enqueued(
      job: :send_assignment_email,
      args: {
        assignment_id: topic.reload.assignment.id,
      },
    )
    expect { Jobs::SendAssignmentEmail.drain }.not_to change { ActionMailer::Base.deliveries.size }
  end

  it "skips the unassignment broadcast when the post moves before commit" do
    reply = Fabricate(:post, topic:)
    Fabricate(:post_assignment, post: reply, assigned_to: admin)
    destination = Fabricate(:topic_with_op, category: private_category)

    messages =
      MessageBus.track_publish(assignment_channel) do
        Topic.transaction(requires_new: true) do
          Assigner.new(reply, admin).unassign
          topic.move_posts(admin, [reply.id], destination_topic_id: destination.id)
        end
      end

    expect(reply.reload.topic).to eq(destination)
    expect(messages).to be_empty
  end

  it "refreshes a closed topic once for the committed category's audience" do
    SiteSetting.unassign_on_close = true
    Fabricate(:topic_assignment, topic:, assigned_to: admin)
    Fabricate(:post_assignment, post: Fabricate(:post, topic:), assigned_to: admin)

    messages =
      MessageBus.track_publish(topic_channel) do
        Topic.transaction(requires_new: true) do
          topic.update_status("closed", true, admin)
          Topic.find(topic.id).update!(category: private_category)
        end
      end

    expect(messages.select { |message| message.data[:reload_topic] }).to contain_exactly(
      have_attributes(
        data: {
          reload_topic: true,
          refresh_stream: true,
        },
        group_ids: private_category.secure_group_ids,
        user_ids: nil,
      ),
    )
    expect(Assignment.active.where(topic:)).to be_empty
  end
end
