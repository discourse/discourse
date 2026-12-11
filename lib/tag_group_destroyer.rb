# frozen_string_literal: true

class TagGroupDestroyer
  NameMismatch = Class.new(StandardError)
  NO_EXPECTED_NAME = Object.new.freeze

  def self.destroy(guardian, tag_group, expected_name: NO_EXPECTED_NAME)
    guardian.ensure_can_admin_tag_groups!
    TagGroup.transaction do
      tag_group.lock!
      if !expected_name.equal?(NO_EXPECTED_NAME) && expected_name != tag_group.name
        raise NameMismatch
      end

      data = TagGroupSerializer.new(tag_group).to_json(root: false)
      tag_group.destroy!
      StaffActionLogger.new(guardian.user).log_tag_group_destroy(tag_group.name, data)
    end
    tag_group
  end
end
