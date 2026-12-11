# frozen_string_literal: true

require "yaml"

module AuthoringGuides
  Unavailable = Class.new(StandardError)

  ROOTS = %w[.skills docs/developer-guides].freeze
  MAX_BYTES = 256 * 1024

  module_function

  def available?
    ROOTS.any? { |directory| Rails.root.join(directory).directory? }
  end

  def read_path(path)
    raise Unavailable if Pathname.new(path).absolute?

    root = Rails.root.realpath
    file = root.join(path).realpath
    allowed = ROOTS.any? { |directory| file.to_s.start_with?(root.join(directory).to_s + "/") }
    unless allowed && file.file? && file.extname == ".md" && file.size <= MAX_BYTES
      raise Unavailable
    end

    file
  rescue Errno::ENOENT, Errno::ENOTDIR, Errno::EACCES, Errno::ELOOP, ArgumentError
    raise Unavailable
  end

  def metadata(content)
    frontmatter = content.match(/\A---\s*\n(.*?)\n---/m)&.[](1)
    value = frontmatter ? YAML.safe_load(frontmatter) : nil
    value.is_a?(Hash) ? value : {}
  rescue Psych::Exception
    {}
  end

  def list(guardian:)
    guardian.ensure_is_admin!
    skills =
      Rails
        .root
        .glob(".skills/*/SKILL.md")
        .sort
        .filter_map do |file|
          path = file.relative_path_from(Rails.root).to_s
          content = read_path(path).read
          metadata = metadata(content)
          {
            name: metadata["name"] || file.parent.basename.to_s,
            description: metadata["description"].to_s,
            path: path,
          }
        rescue Unavailable
          nil
        end
    theme_guides =
      Rails
        .root
        .glob("docs/developer-guides/docs/*theme*/*.md")
        .sort
        .map { |file| file.relative_path_from(Rails.root).to_s }
    { skills:, theme_guides:, roots: ROOTS }
  end

  def read(guardian:, path:, start_line: 1, max_lines: 200)
    guardian.ensure_is_admin!
    start_line = Discourse::Utils.exact_integer(start_line)
    max_lines = Discourse::Utils.exact_integer(max_lines)
    unless path.is_a?(String) && path.length.between?(1, 1_000) && start_line&.positive? &&
             max_lines&.between?(1, 400)
      raise Discourse::InvalidParameters
    end

    file = read_path(path)
    lines = file.readlines
    selected = start_line <= lines.length ? lines.slice(start_line - 1, max_lines) : []
    next_line = start_line + selected.length
    {
      path: file.relative_path_from(Rails.root.realpath).to_s,
      content: selected.join,
      start_line:,
      total_lines: lines.length,
      next_line: next_line <= lines.length ? next_line : nil,
    }
  end

  private_class_method :read_path, :metadata
end
