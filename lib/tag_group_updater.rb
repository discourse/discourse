# frozen_string_literal: true

class TagGroupUpdater
  TOOL_ATTRIBUTES = %w[name tags parent_tag one_per_topic permissions].freeze
  InvalidToolAttributes = Class.new(StandardError)

  def self.resolve_tool_attributes!(arguments, allow_tag_creation:)
    attributes = arguments.deep_stringify_keys.slice(*TOOL_ATTRIBUTES).deep_dup
    attributes["parent_tag"] = Array.wrap(attributes["parent_tag"]) if attributes.key?("parent_tag")
    selectors = Array(attributes["tags"]) + Array(attributes["parent_tag"])
    named_selectors = selectors.select { |selector| selector.key?("name") }
    if named_selectors.present? && !allow_tag_creation
      raise InvalidToolAttributes, I18n.t("mcp.errors.tag_group_tag_creation_confirmation")
    end
    ids = selectors.filter_map { |selector| selector["id"] }.uniq
    tags = Tag.where(id: ids)
    if named_selectors.present?
      names =
        named_selectors.flat_map do |selector|
          [selector["name"], DiscourseTagging.clean_tag(selector["name"])]
        end
      tags = tags.or(Tag.where_name(names.uniq))
    end
    tags = tags.pluck(:id, :name, :target_tag_id)
    canonical_ids = tags.to_h { |id, _name, target_id| [id, target_id || id] }
    if (ids - canonical_ids.keys).present?
      raise InvalidToolAttributes, I18n.t("mcp.errors.tag_group_unknown_tags")
    end
    canonical_ids_by_name = tags.to_h { |id, name, target_id| [name.downcase, target_id || id] }
    if named_selectors.any? { |selector|
         !canonical_ids_by_name.key?(selector["name"].downcase) &&
           DiscourseTagging.clean_tag(selector["name"]).blank?
       }
      raise InvalidToolAttributes, I18n.t("mcp.errors.tag_group_tags_unresolved")
    end
    resolved_tag_ids =
      selectors
        .filter_map do |selector|
          resolved_id =
            if selector.key?("id")
              canonical_ids.fetch(selector["id"])
            else
              canonical_ids_by_name.fetch(selector["name"].downcase) do
                canonical_ids_by_name[DiscourseTagging.clean_tag(selector["name"]).downcase]
              end
            end
          next unless resolved_id
          selector.replace("id" => resolved_id)
          resolved_id
        end
        .uniq
    if resolved_tag_ids.present? &&
         Tag.base_tags.where(id: resolved_tag_ids).count != resolved_tag_ids.length
      raise InvalidToolAttributes, I18n.t("mcp.errors.tag_group_unknown_tags")
    end
    if attributes["permissions"]
      ids = attributes["permissions"].keys.map(&:to_i) - [Group::AUTO_GROUPS[:everyone]]
      if Group.where(id: ids).count != ids.length
        raise InvalidToolAttributes, I18n.t("mcp.errors.tag_group_unknown_permission_groups")
      end
    end
    attributes
  end

  def self.update(guardian, tag_group, attributes, partial: false)
    guardian.ensure_can_admin_tag_groups!
    TagGroup.transaction do
      tag_group.lock!
      old_data = TagGroupSerializer.new(tag_group).to_json(root: false)
      updated = tag_group.update(parameters(attributes, partial:))
      raise ActiveRecord::Rollback unless updated
      StaffActionLogger.new(guardian.user).log_tag_group_change(
        tag_group.name,
        old_data,
        TagGroupSerializer.new(tag_group).to_json(root: false),
      )
      true
    end || false
  end

  def self.parameters(attributes, partial: false)
    params = ActionController::Parameters.new(attributes.to_h)
    result =
      params.permit(
        :name,
        :one_per_topic,
        tags: %i[id name slug],
        tag_names: [],
        parent_tag: %i[id name slug],
        parent_tag_name: [],
        permissions: {
        },
      )

    if result[:tags].present?
      result[:tag_ids] = result[:tags].filter_map { |t| t["id"] }

      new_tag_names = result[:tags].filter_map { |t| t["name"] if t["id"].blank? }

      if new_tag_names.present?
        result[:tag_ids].concat(
          DiscourseTagging.find_or_create_tags!(
            new_tag_names,
            Guardian.new(Discourse.system_user),
            unlimited: true,
          ).map(&:id),
        )
      end
    elsif result[:tag_names].present?
      Discourse.deprecate(
        "the tag_names param is deprecated, use tags instead",
        since: "2026.01",
        drop_from: "2026.07",
      )
    elsif !partial || params.key?(:tags) || params.key?(:tag_names)
      result[:tag_names] = []
    end
    result.delete(:tags)

    if result[:parent_tag].present?
      parent = result[:parent_tag].first

      if parent&.dig("id").present?
        result[:parent_tag_id] = parent["id"]
      elsif parent&.dig("name").present?
        tag =
          DiscourseTagging.find_or_create_tags!(
            [parent["name"]],
            Guardian.new(Discourse.system_user),
            unlimited: true,
          ).first

        result[:parent_tag_id] = tag.id if tag
      end
    elsif result[:parent_tag_name].present?
      Discourse.deprecate(
        "the parent_tag_name param is deprecated, use parent_tag instead",
        since: "2026.01",
        drop_from: "2026.07",
      )
    elsif !partial || params.key?(:parent_tag) || params.key?(:parent_tag_name)
      result[:parent_tag_name] = []
    end
    result.delete(:parent_tag)

    if !partial || params.key?(:one_per_topic)
      result[:one_per_topic] = params[:one_per_topic].in?([true, "true"])
    end

    result
  end
end
