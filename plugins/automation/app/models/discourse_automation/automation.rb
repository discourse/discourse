# frozen_string_literal: true

module DiscourseAutomation
  class Automation < ActiveRecord::Base
    self.table_name = "discourse_automation_automations"

    belongs_to :last_updated_by, class_name: "User", foreign_key: "last_updated_by_id"

    has_many :fields,
             class_name: "DiscourseAutomation::Field",
             dependent: :delete_all,
             foreign_key: "automation_id",
             inverse_of: :automation
    has_many :pending_automations,
             class_name: "DiscourseAutomation::PendingAutomation",
             dependent: :delete_all,
             foreign_key: "automation_id"
    has_many :pending_pms,
             class_name: "DiscourseAutomation::PendingPm",
             dependent: :delete_all,
             foreign_key: "automation_id"
    has_many :stats, class_name: "DiscourseAutomation::Stat", dependent: :delete_all

    validates :script, presence: true
    validate :validate_trigger_fields
    validate :required_fields_complete, if: :perform_required_fields_validation?
    validate :no_unresolved_bindings, if: :enabled?

    after_destroy do |automation|
      UserCustomField.where(name: automation.new_user_custom_field_name).destroy_all
    end

    attr_accessor :running_in_background
    attr_accessor :perform_required_fields_validation

    def trigger=(new_trigger)
      @triggerable = nil
      super
    end

    def script=(new_script)
      @scriptable = nil
      super
    end

    def running_in_background!
      @running_in_background = true
    end

    MAX_NAME_LENGTH = 100
    validates :name, length: { maximum: MAX_NAME_LENGTH }

    def add_id_to_custom_field(target, custom_field_key)
      if ![Topic, Post, User].any? { |m| target.is_a?(m) }
        raise "Expected an instance of Topic/Post/User."
      end

      change_automation_ids_custom_field_in_mutex(target, custom_field_key) do
        target.reload
        ids = Array(target.custom_fields[custom_field_key])
        if !ids.include?(id)
          ids << id
          ids = ids.compact.uniq
          target.custom_fields[custom_field_key] = ids
          target.save_custom_fields
        end
      end
    end

    def remove_id_from_custom_field(target, custom_field_key)
      if ![Topic, Post, User].any? { |m| target.is_a?(m) }
        raise "Expected an instance of Topic/Post/User."
      end

      change_automation_ids_custom_field_in_mutex(target, custom_field_key) do
        target.reload
        ids = Array(target.custom_fields[custom_field_key])
        if ids.include?(id)
          ids = ids.compact.uniq
          ids.delete(id)
          target.custom_fields[custom_field_key] = ids
          target.save_custom_fields
        end
      end
    end

    def trigger_field(name)
      field = fields.find_by(target: "trigger", name: name)
      field ? field.resolved_metadata : {}
    end

    def has_trigger_field?(name)
      !!fields.find_by(target: "trigger", name: name)
    end

    def script_field(name)
      field = fields.find_by(target: "script", name: name)
      field ? field.resolved_metadata : {}
    end

    def upsert_field!(name, component, metadata, target: "script")
      field = fields.find_or_initialize_by(name: name, component: component, target: target)
      field.update!(metadata: metadata)
      field
    end

    def self.deserialize_context(context)
      new_context = ActiveSupport::HashWithIndifferentAccess.new

      context.each do |key, value|
        if key.start_with?("_serialized_")
          new_key = key[12..-1]
          found = nil
          if value["class"] == "Symbol"
            found = value["value"].to_sym
          else
            found = value["class"].constantize.find_by(id: value["id"])
          end
          new_context[new_key] = found
        else
          new_context[key] = value
        end
      end
      new_context
    end

    def self.serialize_context(context)
      new_context = {}
      context.each do |k, v|
        if v.is_a?(Symbol)
          new_context["_serialized_#{k}"] = { "class" => "Symbol", "value" => v.to_s }
        elsif v.is_a?(ActiveRecord::Base)
          new_context["_serialized_#{k}"] = { "class" => v.class.name, "id" => v.id }
        elsif v.is_a?(Date) || v.is_a?(Time)
          new_context[k] = v.iso8601
        else
          new_context[k] = v
        end
      end
      new_context
    end

    def trigger_in_background!(context = {})
      Jobs.enqueue(
        Jobs::DiscourseAutomation::Trigger,
        automation_id: id,
        context: self.class.serialize_context(context),
      )
    end

    def trigger!(context = {})
      return if !enabled
      return if DiscourseAutomation.triggers_suppressed?

      return if DiscourseAutomation.recursion_depth >= DiscourseAutomation.max_recursion_depth

      # The unresolved check and the fields handed to the trigger and the script
      # have to come from the same snapshot. Reading them separately lets a
      # deletion commit in between, so the script would run with a cleared
      # binding (and, for a scalar actor, fall back to the system account).
      snapshot = fields_snapshot
      return if unresolved_binding?(snapshot)

      begin
        DiscourseAutomation.increment_recursion_depth
        if scriptable.background && !running_in_background
          trigger_in_background!(context)
        else
          Stat.log(id) do
            triggerable&.on_call&.call(self, snapshot)
            scriptable.script.call(context, snapshot, self)
          end
        end
      ensure
        DiscourseAutomation.decrement_recursion_depth
      end
    end

    def triggerable
      return @triggerable if @triggerable.present?
      return nil if trigger.blank? || @loading_triggerable

      @loading_triggerable = true
      begin
        @triggerable = DiscourseAutomation::Triggerable.new(trigger, self)
      ensure
        @loading_triggerable = false
      end
      @triggerable
    end

    def scriptable
      return @scriptable if @scriptable.present?
      return nil if script.blank? || @loading_scriptable

      @loading_scriptable = true
      begin
        @scriptable = DiscourseAutomation::Scriptable.new(script, self)
      ensure
        @loading_scriptable = false
      end
      @scriptable
    end

    def serialized_fields
      fields_snapshot
    end

    # A single persisted snapshot for one execution. The unresolved check and the
    # fields handed to the trigger and the script have to come from the same read.
    # Identity fields keep their stable account ids and resolve usernames for
    # display only; scripts resolve users by id so a rename cannot redirect them.
    def fields_snapshot
      DiscourseAutomation::Field
        .where(automation_id: id)
        .each_with_object({}) do |field, acc|
          field.association(:automation).target = self
          acc[field.name] = field.resolved_metadata
        end
    end

    def reset!
      pending_pms.delete_all
      scriptable&.on_reset&.call(self)
    end

    def new_user_custom_field_name
      "automation_#{id}_new_user"
    end

    def unresolved_binding?(snapshot)
      snapshot.any? { |_name, metadata| DiscourseAutomation::Field.unresolved_metadata?(metadata) }
    end

    private

    def validate_trigger_fields
      !triggerable || triggerable.valid?(self)
    end

    # A binding whose configured account was deleted cannot run: a blank actor
    # would fall back to the system account, a blank restriction would widen
    # the automation, and a required recipient list emptied by unresolved
    # accounts would silently deliver nothing. It stays disabled until an admin
    # selects a replacement.
    def no_unresolved_bindings
      unresolved =
        DiscourseAutomation::Field
          .where(automation_id: id)
          .filter_map do |field|
            field.association(:automation).target = self
            field.name if DiscourseAutomation::Field.unresolved_metadata?(field.resolved_metadata)
          end
      return if unresolved.empty?

      errors.add(
        :base,
        I18n.t(
          "discourse_automation.models.automations.validations.unresolved_bindings",
          fields: unresolved.join(", "),
        ),
      )
    end

    def change_automation_ids_custom_field_in_mutex(target, key)
      DistributedMutex.synchronize(
        "automation_custom_field_#{key}_#{target.class.table_name}_#{target.id}",
        validity: 5.seconds,
      ) { yield }
    end

    def perform_required_fields_validation?
      !!@perform_required_fields_validation && enabled?
    end

    def required_fields_complete
      if scriptable.blank?
        errors.add(
          :base,
          I18n.t("discourse_automation.models.automations.validations.script_blank"),
        )
        return
      end

      if triggerable.blank?
        errors.add(
          :base,
          I18n.t("discourse_automation.models.automations.validations.trigger_blank"),
        )
        return
      end

      if missing_fields = scriptable.missing_required_fields.presence
        errors.add(
          :base,
          I18n.t(
            "discourse_automation.models.automations.validations.script_missing_required_fields",
            fields: missing_fields.join(", "),
          ),
        )
        return
      end

      if missing_fields = triggerable.missing_required_fields.presence
        errors.add(
          :base,
          I18n.t(
            "discourse_automation.models.automations.validations.trigger_missing_required_fields",
            fields: missing_fields.join(", "),
          ),
        )
      end
    end
  end
end

# == Schema Information
#
# Table name: discourse_automation_automations
#
#  id                 :bigint           not null, primary key
#  enabled            :boolean          default(FALSE), not null
#  name               :string
#  script             :string           not null
#  trigger            :string
#  created_at         :datetime         not null
#  updated_at         :datetime         not null
#  last_updated_by_id :integer          not null
#
