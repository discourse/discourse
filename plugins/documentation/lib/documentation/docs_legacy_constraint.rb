# frozen_string_literal: true

class ::Documentation::DocsLegacyConstraint
  def matches?(_request)
    ::Documentation.legacy_mode?
  end
end
