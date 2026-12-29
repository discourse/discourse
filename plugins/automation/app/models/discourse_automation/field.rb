# frozen_string_literal: true

module DiscourseAutomation
  class Field < ActiveRecord::Base
    self.table_name = "discourse_automation_fields"

    belongs_to :automation,
               class_name: "DiscourseAutomation::Automation",
               foreign_key: :automation_id,
               inverse_of: :fields

    before_save :stabilize_user_binding
    around_save :on_update_callback

    # A field bound to a single account records the username that could no
    # longer be resolved, either because the account was deleted or because the
    # username was never a valid account, so a replacement account reclaiming
    # that name can never inherit the binding.
    UNRESOLVED = "unresolved"

    # Stable account references are stored alongside the display value. The
    # `user_ids` array is aligned with `value`; 0 means the entry is a legitimate
    # non-account value (email, group, or script selector).
    USER_IDS = "user_ids"
    # The admin chooser submits the account ids it selected under this separate
    # key. Its presence is an explicit selection (repair), validated apart from
    # echoed `user_ids` that a stale form can resubmit.
    SELECTED_USER_IDS = "selected_user_ids"
    USER_IDENTITY_COMPONENTS = %w[user users email_group_user]

    scope :unresolved, -> { where("metadata ? 'unresolved'") }

    def self.identity_component?(component)
      USER_IDENTITY_COMPONENTS.include?(component.to_s)
    end

    def self.unresolved_metadata?(metadata)
      return false unless metadata.is_a?(Hash)

      unresolved = metadata[UNRESOLVED]
      return unresolved.present? if unresolved.is_a?(String)

      Array(unresolved).present? && Array(metadata["value"]).blank?
    end

    def self.array_component?(component)
      %w[users email_group_user].include?(component.to_s)
    end

    def self.resolve_user_id(username)
      normalized = User.normalize_username(username.to_s)
      return if normalized.blank?

      User.where(username_lower: normalized).pick(:id)
    end

    def self.non_account_entry?(component, entry, selectors = [], group_names = nil)
      entry = entry.to_s
      return false if entry.blank?
      return true if selectors.include?(entry)
      return true if %w[users email_group_user].include?(component.to_s) && entry.include?("@")
      return false if component.to_s != "email_group_user"

      group_names ? group_names.include?(entry) : Group.exists?(name: entry)
    end

    def self.resolve_metadata(component, metadata, selectors: [], removable: false)
      return metadata if metadata.blank? || !identity_component?(component)

      md = metadata.to_h.deep_stringify_keys
      if array_component?(component)
        resolve_array_metadata(component, md, selectors)
      else
        resolve_scalar_metadata(md, selectors, removable)
      end
    end

    def self.resolve_scalar_metadata(md, selectors, removable)
      if md[UNRESOLVED].is_a?(String) && md[UNRESOLVED].present?
        return md.except("value", USER_IDS).merge(UNRESOLVED => md[UNRESOLVED])
      end

      value = md["value"]
      ids = md[USER_IDS]

      if ids.is_a?(Array)
        id = ids.first.to_i
        if id != 0
          username = User.where(id: id).pick(:username)
          if username.present?
            return md.except(UNRESOLVED).merge("value" => username, USER_IDS => [id])
          end

          return md.except("value", USER_IDS, UNRESOLVED) if removable

          return unresolved_scalar_metadata(md, value, id)
        end
      end

      return md.except(UNRESOLVED) if value.blank?
      return md.except(UNRESOLVED).merge(USER_IDS => [0]) if selectors.include?(value.to_s)

      removable ? md.except("value", USER_IDS, UNRESOLVED) : unresolved_scalar_metadata(md, value)
    end

    def self.unresolved_scalar_metadata(md, value, id = nil)
      display = value.presence || (id ? "##{id}" : "")
      md.except("value", USER_IDS).merge(UNRESOLVED => display.to_s)
    end

    def self.resolve_array_metadata(component, md, selectors)
      value = Array(md["value"])
      ids = md[USER_IDS]
      unresolved = []
      unresolved.concat(Array(md[UNRESOLVED]).map(&:to_s)) if md[UNRESOLVED].present?
      group_names = group_names_for(component, value, selectors)

      unless ids.is_a?(Array)
        kept_values = []
        value.each do |entry|
          if non_account_entry?(component, entry, selectors, group_names)
            kept_values << entry
          elsif entry.to_s.present?
            unresolved << entry.to_s
          end
        end

        md["value"] = kept_values
        md[USER_IDS] = Array.new(kept_values.length, 0)
        return finalize_array_metadata(md, unresolved)
      end

      present_ids = ids.filter_map { |id| id.to_i if id.to_i != 0 }.uniq
      users_by_id =
        if present_ids.any?
          User.where(id: present_ids).pluck(:id, :username).to_h
        else
          {}
        end

      kept_values = []
      kept_ids = []

      value.each_with_index do |entry, index|
        id = ids[index].to_i

        if id != 0
          if (username = users_by_id[id]).present?
            kept_values << username
            kept_ids << id
          elsif entry.to_s.present?
            unresolved << entry.to_s
          end
        elsif non_account_entry?(component, entry, selectors, group_names)
          kept_values << entry
          kept_ids << 0
        elsif entry.to_s.present?
          unresolved << entry.to_s
        end
      end

      md["value"] = kept_values
      md[USER_IDS] = kept_ids
      finalize_array_metadata(md, unresolved)
    end

    def self.finalize_array_metadata(md, unresolved)
      result = md.except(UNRESOLVED)
      unresolved = unresolved.compact_blank.uniq
      result[UNRESOLVED] = unresolved if unresolved.present?
      result
    end

    def self.group_names_for(component, value, selectors)
      return nil unless component.to_s == "email_group_user"

      candidates =
        value
          .map(&:to_s)
          .reject { |entry| entry.blank? || entry.include?("@") || selectors.include?(entry) }
      return [] if candidates.empty?

      Group.where(name: candidates).pluck(:name).to_set
    end

    private_class_method :resolve_scalar_metadata,
                         :unresolved_scalar_metadata,
                         :resolve_array_metadata,
                         :finalize_array_metadata

    def on_update_callback
      automation.fields.reload

      previous_fields = automation.serialized_fields

      automation.reset!

      yield

      automation.fields.reload

      automation&.triggerable&.on_update&.call(
        automation,
        automation.serialized_fields,
        previous_fields,
      )
    end

    validate :required_field
    def required_field
      if template && template[:required] && metadata && metadata["value"].blank?
        raise_required_field(name, target, targetable)
      end
    end

    validate :validator
    def validator
      if template && template[:validator]
        error = template[:validator].call(metadata["value"])
        errors.add(:base, error) if error
      end
    end

    def targetable
      target == "trigger" ? automation.triggerable : automation.scriptable
    end

    def template
      targetable&.fields&.find do |tf|
        targetable.id == target && tf[:name].to_s == name && tf[:component].to_s == component
      end
    end

    def identity_component?
      self.class.identity_component?(component)
    end

    def resolved_metadata
      return metadata unless identity_component?

      self.class.resolve_metadata(component, metadata, selectors: selectors, removable: removable?)
    end

    def selectors
      targetable = self.targetable
      return [] if targetable.blank?

      Array(targetable.fields)
        .select do |template|
          template[:name].to_s == name && template[:component].to_s == component
        end
        .flat_map { |template| Array(template[:accepted_contexts]) }
        .map(&:to_s)
    end

    def selector?(value)
      selectors.any? { |selector| selector == value.to_s }
    end

    # A field can be declared more than once for different triggers; use the
    # template that applies to the automation's current trigger.
    def binding_template
      targetable = self.targetable
      return if targetable.blank?

      templates = Array(targetable.fields)
      if target != "trigger" && automation
        templates = DiscourseAutomation.filter_by_trigger(templates, automation.trigger)
      end

      templates.find do |template|
        template[:name].to_s == name && template[:component].to_s == component
      end
    end

    def removable?
      !!binding_template&.dig(:removable)
    end

    validate :metadata_schema
    def metadata_schema
      if !targetable.components.include?(component.to_sym)
        errors.add(
          :base,
          I18n.t(
            "discourse_automation.models.fields.invalid_field",
            component: component,
            target: target,
            target_name: targetable.name,
          ),
        )
      else
        schema = SCHEMAS[component]
        if !schema ||
             !JSONSchemer.schema({ "type" => "object", "properties" => schema }).valid?(metadata)
          errors.add(
            :base,
            I18n.t(
              "discourse_automation.models.fields.invalid_metadata",
              component: component,
              field: name,
            ),
          )
        end
      end
    end

    SCHEMAS = {
      "key-value" => {
        "type" => "array",
        "uniqueItems" => true,
        "items" => {
          "type" => "object",
          "title" => "group",
          "properties" => {
            "key" => {
              "type" => "string",
            },
            "value" => {
              "type" => "string",
            },
          },
        },
      },
      "choices" => {
        "value" => {
          "type" => %w[string integer null array],
        },
      },
      "tags" => {
        "value" => {
          "type" => "array",
          "items" => [{ type: "string" }],
        },
      },
      "trust-levels" => {
        "value" => {
          "type" => "array",
          "items" => [{ type: "integer" }],
        },
      },
      "categories" => {
        "value" => {
          "type" => "array",
          "items" => [{ type: "string" }],
        },
      },
      "category" => {
        "value" => {
          "type" => %w[string integer null],
        },
      },
      "category_notification_level" => {
        "value" => {
          "type" => "integer",
        },
      },
      "custom_field" => {
        "value" => {
          "type" => "integer",
        },
      },
      "custom_fields" => {
        "value" => {
          "type" => [{ type: "string" }],
        },
      },
      "user" => {
        "value" => {
          "type" => "string",
        },
      },
      "user_profile" => {
        "value" => {
          "type" => "array",
          "items" => [{ type: "string" }],
        },
      },
      "users" => {
        "value" => {
          "type" => "array",
          "items" => [{ type: "string" }],
        },
      },
      "text" => {
        "value" => {
          "type" => %w[string integer null],
        },
      },
      "post" => {
        "value" => {
          "type" => %w[string integer null],
        },
      },
      "message" => {
        "value" => {
          "type" => %w[string integer null],
        },
      },
      "boolean" => {
        "value" => {
          "type" => ["boolean"],
        },
      },
      "text_list" => {
        "value" => {
          "type" => "array",
          "items" => [{ type: "string" }],
        },
      },
      "date_time" => {
        "value" => {
          "type" => "string",
        },
      },
      "group" => {
        "value" => {
          "type" => "integer",
        },
      },
      "groups" => {
        "value" => {
          "type" => "array",
          "items" => [{ type: "integer" }],
        },
      },
      "email_group_user" => {
        "value" => {
          "type" => "array",
          "items" => [{ type: "string" }],
        },
      },
      "pms" => {
        type: "array",
        items: [
          {
            type: "object",
            properties: {
              "raw" => {
                "type" => "string",
              },
              "title" => {
                "type" => "string",
              },
              "delay" => {
                "type" => "integer",
              },
            },
          },
        ],
      },
      "period" => {
        "type" => "object",
        "properties" => {
          "interval" => {
            "type" => "integer",
          },
          "frequency" => {
            "type" => "string",
          },
        },
      },
      "relative_time" => {
        "value" => {
          "type" => "integer",
        },
      },
    }

    private

    # Editing an automation submits every field, including one whose account was
    # deleted, so a save that leaves the binding blank cannot count as repairing
    # it, and neither can a form opened before the deletion that resubmits the
    # already-dropped username: that would silently rebind the field to whoever
    # holds the freed name now. Only an explicit selection of a different account
    # resolves the binding.
    #
    # A form that loaded the field echoes the persisted `user_ids` array when the
    # admin did not change the selection. That echo is ignored in favor of the
    # stored binding: a stale form cannot put back a username that has since been
    # released, because the account is still identified by its stable id. When
    # the selection is changed the admin UI drops `user_ids`, which turns the
    # submitted usernames into explicit new selections.
    def stabilize_user_binding
      return unless identity_component?
      return if metadata.nil?

      incoming = metadata.to_h.deep_stringify_keys
      previous = metadata_in_database&.to_h&.deep_stringify_keys

      resolved = resolve_incoming_binding(incoming, previous)
      resolved_view =
        self.class.resolve_metadata(
          component,
          resolved,
          selectors: selectors,
          removable: removable?,
        )
      if self.class.unresolved_metadata?(resolved_view) && automation&.enabled?
        automation.update_column(:enabled, false)
      end
      self.metadata = resolved
    end

    def resolve_incoming_binding(incoming, previous)
      selected_ids = incoming[SELECTED_USER_IDS]
      incoming = incoming.except(SELECTED_USER_IDS)

      previous_resolved =
        if previous.present?
          self.class.resolve_metadata(
            component,
            previous,
            selectors: selectors,
            removable: removable?,
          )
        end
      previous_unresolved = previous_resolved&.dig(UNRESOLVED)

      explicit_selection = selected_ids.is_a?(Array) && selected_ids.any? { |id| id.to_i != 0 }
      if self.class.array_component?(component)
        return(
          resolve_submitted_array(
            incoming,
            previous,
            previous_resolved,
            selected_ids:,
            explicit_selection:,
          )
        )
      end

      if explicit_selection
        return resolve_explicit_scalar_selection(incoming, selected_ids, previous_resolved)
      end

      if previous_unresolved.is_a?(String) && previous_unresolved.present?
        if incoming.key?(USER_IDS) || incoming["value"].blank? ||
             DiscourseAutomation.same_username?(incoming["value"], previous_unresolved)
          return previous_resolved
        end
      end

      if previous.present? && incoming.key?(USER_IDS)
        return reconcile_echoed_scalar(incoming, previous, previous_unresolved)
      end

      resolve_submitted_scalar(incoming, previous_resolved || previous)
    end

    def resolve_explicit_scalar_selection(incoming, selected_ids, previous_resolved)
      md = incoming.except(UNRESOLVED, USER_IDS)
      value = md["value"]
      id = selected_ids.first.to_i

      if id != 0
        username = User.where(id: id).pick(:username)
        if username.present? &&
             (value.blank? || DiscourseAutomation.same_username?(username, value))
          return md.merge("value" => username, USER_IDS => [id])
        end

        display = value.presence || previous_resolved&.dig(UNRESOLVED).to_s
        return md.except("value", USER_IDS).merge(UNRESOLVED => display.to_s) if display.present?
      end

      resolve_submitted_scalar(md, previous_resolved)
    end

    def resolve_submitted_array(
      incoming,
      previous,
      previous_resolved,
      selected_ids:,
      explicit_selection:
    )
      md = incoming.except(UNRESOLVED, USER_IDS)
      value = md["value"]
      values = Array(value)
      echoed = !explicit_selection && previous.present? && incoming.key?(USER_IDS)
      ids = selected_ids if explicit_selection
      ids = incoming[USER_IDS] if echoed

      return previous if echoed && (!ids.is_a?(Array) || ids.length != values.length)

      previous_unresolved = Array(previous_resolved&.dig(UNRESOLVED)).map(&:to_s)
      selectors = self.selectors
      group_names = self.class.group_names_for(component, values, selectors)
      usernames_by_id = users_by_id(Array(ids))
      kept_values = []
      kept_ids = []
      unresolved = []

      values.each_with_index do |entry, index|
        id = ids&.[](index).to_i
        next if entry.blank? && (!echoed || id == 0)

        if id != 0
          username = usernames_by_id[id]
          if username.present? &&
               (!explicit_selection || DiscourseAutomation.same_username?(username, entry))
            kept_values << username
            kept_ids << id
            next
          end
        elsif self.class.non_account_entry?(component, entry, selectors, group_names)
          kept_values << entry
          kept_ids << 0
          next
        elsif !previous_unresolved.include?(entry.to_s) && (id = self.class.resolve_user_id(entry))
          kept_values << (User.where(id: id).pick(:username) || entry)
          kept_ids << id
          next
        end

        if entry.to_s.present?
          kept_values << entry
          kept_ids << 0
          unresolved << entry.to_s
        end
      end

      if echoed && unchanged_array_echo?(value, ids, previous_resolved)
        unresolved.concat(previous_unresolved)
      elsif !explicit_selection && !echoed && value.is_a?(Array) &&
            value.map(&:to_s) == Array(previous_resolved&.dig("value")).map(&:to_s)
        unresolved.concat(previous_unresolved)
      end

      md["value"] = kept_values
      md[USER_IDS] = kept_ids
      md[UNRESOLVED] = unresolved.uniq if unresolved.present?
      md
    end

    def reconcile_echoed_scalar(incoming, previous, previous_unresolved)
      submitted_value = incoming["value"]
      submitted_ids = incoming[USER_IDS]
      return previous unless submitted_ids.is_a?(Array)

      id = submitted_ids.first.to_i

      if id != 0
        username = User.where(id: id).pick(:username)
        if username.present?
          return incoming.except(UNRESOLVED).merge("value" => username, USER_IDS => [id])
        end

        return previous if previous[UNRESOLVED].present? || previous["value"].blank?
        return previous.except("value", USER_IDS) if removable?

        display = submitted_value.presence || previous["value"]
        incoming.except(UNRESOLVED, "value", USER_IDS).merge(UNRESOLVED => display.to_s)
      elsif submitted_value.blank?
        previous
      elsif selector?(submitted_value)
        incoming.except(UNRESOLVED).merge(USER_IDS => [0])
      elsif Array(previous_unresolved).include?(submitted_value.to_s)
        previous
      else
        incoming.except(UNRESOLVED, "value", USER_IDS).merge(UNRESOLVED => submitted_value.to_s)
      end
    end

    def unchanged_array_echo?(submitted_value, submitted_ids, previous_resolved)
      return false unless previous_resolved.is_a?(Hash)

      previous_values = Array(previous_resolved["value"])
      previous_ids = Array(previous_resolved[USER_IDS])
      submitted_values = Array(submitted_value)

      return false unless submitted_values.length == previous_ids.length
      return false unless submitted_ids.length == previous_ids.length

      submitted_ids.each_with_index.all? do |id, index|
        if id.to_i != 0
          id.to_i == previous_ids[index].to_i
        else
          submitted_values[index].to_s == previous_values[index].to_s
        end
      end
    end

    def resolve_submitted_scalar(incoming, previous)
      md = incoming.except(UNRESOLVED, USER_IDS)
      value = md["value"]
      previous_unresolved = Array(previous&.dig(UNRESOLVED)).map(&:to_s)

      if value.blank?
        md
      elsif selector?(value) || self.class.non_account_entry?(component, value, selectors)
        md.merge("value" => value, USER_IDS => [0])
      elsif previous_unresolved.include?(value.to_s)
        md.except("value", USER_IDS).merge(UNRESOLVED => value.to_s)
      elsif (id = self.class.resolve_user_id(value))
        md.merge("value" => User.where(id: id).pick(:username) || value, USER_IDS => [id])
      else
        md.except("value", USER_IDS).merge(UNRESOLVED => value.to_s)
      end
    end

    def users_by_id(ids)
      present_ids = ids.filter_map { |id| id.to_i if id.to_i != 0 }.uniq
      return {} if present_ids.empty?

      User.where(id: present_ids).pluck(:id, :username).to_h
    end

    def raise_required_field(name, target, targetable)
      errors.add(
        :base,
        I18n.t(
          "discourse_automation.models.fields.required_field",
          name: name,
          target: target,
          target_name: targetable.name,
        ),
      )
    end
  end
end

# == Schema Information
#
# Table name: discourse_automation_fields
#
#  id            :bigint           not null, primary key
#  component     :string           not null
#  metadata      :jsonb            not null
#  name          :string           not null
#  target        :string
#  created_at    :datetime         not null
#  updated_at    :datetime         not null
#  automation_id :bigint           not null
#
