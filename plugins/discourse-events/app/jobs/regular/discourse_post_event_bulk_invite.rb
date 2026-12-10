# frozen_string_literal: true

module Jobs
  class DiscoursePostEventBulkInvite < ::Jobs::Base
    sidekiq_options retry: false

    def initialize
      super

      @logs = []
      @processed = 0
      @failed = 0
    end

    def execute(args)
      invitees = args[:invitees]
      raise Discourse::InvalidParameters.new(:invitees) if invitees.blank?

      @current_user = User.find_by(id: args[:current_user_id])
      raise Discourse::InvalidParameters.new(:current_user_id) unless @current_user

      @event = DiscourseEvents::Events::Event.find_by(id: args[:event_id])
      raise Discourse::InvalidParameters.new(:event_id) unless @event

      @recurring = ActiveModel::Type::Boolean.new.cast(args[:recurring]) || false

      @guardian = Guardian.new(@current_user)
      @guardian.ensure_can_edit!(@event.post)

      process_invitees(invitees)
    ensure
      notify_user
    end

    private

    def process_invitees(invitees)
      invitees = invitees.map(&:with_indifferent_access)
      invitees = filter_out_unavailable_groups(invitees)

      max_bulk_invitees = SiteSetting.discourse_post_event_max_bulk_invitees

      invitees.each do |invitee|
        break if @processed >= max_bulk_invitees
        process_invitee(invitee)
      end

      if @processed > 0
        @event.publish_update!
        @event.notify_invitees!(predefined_attendance: true)
      end
    rescue Exception => e
      save_log "Bulk Invite Process Failed -- '#{e.message}'"
      @failed += 1
    end

    def process_invitee(invitee)
      if @event.public?
        users = User.where(username_lower: invitee["identifier"].downcase).pluck(:id)
      else
        group = Group.find_by(name: invitee["identifier"])
        if group
          users = group.users.pluck(:id)
          @event.update_with_params!(
            raw_invitees: (@event.raw_invitees || []).push(group.name).uniq,
          )
        end
      end

      if users.blank?
        save_log "Couldn't find user or group: '#{invitee["identifier"]}' or the groups provided contained no users. Note that public events can't bulk invite groups. And other events can't bulk invite usernames."
        @failed += 1
        return
      end

      attendance_status_name = invitee["attendance"] || "going"
      status = DiscourseEvents::Events::Invitee.statuses[attendance_status_name.to_sym]

      if status.nil?
        save_log "Skipping '#{invitee["identifier"]}' due to unknown attendance: '#{attendance_status_name}'"
        @failed += 1
        return
      end

      users.each { |user_id| invite_user(user_id, status, invitee["identifier"]) }

      @processed += 1
    rescue Exception => e
      save_log "Bulk Invite Process Failed -- '#{e.message}'"
      @failed += 1
    end

    def invite_user(user_id, status, identifier)
      @event.with_lock do
        invitee = @event.invitees.find_or_initialize_by(user_id:)
        going = status == DiscourseEvents::Events::Invitee.statuses[:going]
        if going
          if @event.registration_form
            invitee.save! if invitee.new_record?
            next
          end
          if @event.at_capacity? && !invitee.going?
            save_log "Skipping '#{identifier}' due to max attendees reached"
            @failed += 1
            next
          end
        end

        invitee.update!(notified: false, status:, recurring: @recurring && going)
        if invitee.saved_change_to_status?
          DB.after_commit { invitee.publish_status_changed!(acting_user: @current_user) }
        end
      end
    end

    def save_log(message)
      @logs << "[#{Time.zone.now}] #{message}"
    end

    def notify_user
      if @current_user
        if @processed > 0 && @failed == 0
          SystemMessage.create_from_system_user(
            @current_user,
            :discourse_post_event_bulk_invite_succeeded,
            processed: @processed,
          )
        else
          SystemMessage.create_from_system_user(
            @current_user,
            :discourse_post_event_bulk_invite_failed,
            processed: @processed,
            failed: @failed,
            logs: @logs.join("\n"),
          )
        end
      end
    end

    def invitee_groups(invitees)
      Group.where(name: invitees.map { |i| i[:identifier] })
    end

    def filter_out_unavailable_groups(invitees)
      groups = invitee_groups(invitees)
      invitees.filter do |i|
        group = groups.find { |g| g.name === i[:identifier] }

        !group || @guardian.can_see_group_and_members?(group)
      end
    end
  end
end
