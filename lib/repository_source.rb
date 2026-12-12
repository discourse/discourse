# frozen_string_literal: true

require "open3"

module RepositorySource
  ROOTS = %w[
    app
    frontend
    lib
    plugins
    spec
    docs
    .skills
    config/initializers
    config/environments
    config/locales
  ].freeze
  FILES = %w[config/routes.rb config/site_settings.yml].freeze
  EXTENSIONS = %w[
    .rb
    .js
    .ts
    .gjs
    .gts
    .mjs
    .cjs
    .scss
    .css
    .hbs
    .md
    .yml
    .yaml
    .json
    .erb
    .html
  ].freeze
  MAX_BYTES = 256 * 1024
  MAX_FILE_BYTES = 2 * 1024 * 1024
  COMMAND_TIMEOUT_SECONDS = 5
  SEARCH_PATHS =
    (
      ROOTS.flat_map { |root| EXTENSIONS.map { |extension| ":(glob)#{root}/**/*#{extension}" } } +
        FILES
    ).freeze

  MODES = %w[committed working_tree].freeze

  class Error < StandardError
    attr_reader :reason

    def initialize(reason)
      @reason = reason
      super(reason.to_s)
    end
  end

  module_function

  def available?
    return true if @available && @availability_root == Rails.root

    @available =
      begin
        Rails.root.join(".git").exist? &&
          git("rev-parse", "--is-inside-work-tree").first.strip == "true"
      rescue Error
        false
      end
    @availability_root = Rails.root
    @available
  end

  def git(*arguments, truncate: false, max_bytes: MAX_BYTES, literal_pathspecs: true)
    Open3.popen3(
      {
        "GIT_NO_LAZY_FETCH" => "1",
        "GIT_OPTIONAL_LOCKS" => "0",
        "GIT_LITERAL_PATHSPECS" => literal_pathspecs ? "1" : "0",
      },
      "git",
      "-C",
      Rails.root.to_s,
      *arguments,
      pgroup: true,
    ) do |input, output, errors, process|
      input.close
      reader =
        Thread.new do
          data = output.read(max_bytes + 1).to_s
          kill(process.pid) if data.bytesize > max_bytes
          data
        end
      reader.name = "mcp-source-stdout"
      error_reader =
        Thread.new do
          data = errors.read(MAX_BYTES + 1).to_s
          kill(process.pid) if data.bytesize > MAX_BYTES
        end
      error_reader.name = "mcp-source-stderr"
      unless process.join(COMMAND_TIMEOUT_SECONDS)
        kill(process.pid)
        process.join
        raise Error.new(:source_unavailable)
      end
      data = reader.value
      error_reader.value
      if data.bytesize > max_bytes
        raise Error.new(:source_too_large) unless truncate
        return data.byteslice(0, max_bytes).force_encoding(Encoding::UTF_8).scrub, true
      end
      succeeded =
        process.value.success? || (arguments.first == "grep" && process.value.exitstatus == 1)
      raise Error.new(:source_unavailable) unless succeeded
      [data.dup.force_encoding(Encoding::UTF_8).scrub, false]
    ensure
      [reader, error_reader].compact.each do |thread|
        thread.kill if thread.alive?
        thread.join
      end
    end
  rescue Errno::ENOENT
    raise Error.new(:source_unavailable)
  end

  def kill(pid)
    begin
      Process.kill("KILL", -pid)
    rescue Errno::EPERM
      Process.kill("KILL", pid)
    end
  rescue Errno::ESRCH
    nil
  end

  def version(guardian:, require_working_tree_status: true)
    guardian.ensure_is_admin!

    reported = Discourse.git_version
    head = git("rev-parse", "HEAD").first.strip
    revision =
      if reported.to_s.match?(/\A[0-9a-f]{40}\z/)
        git("rev-parse", "--verify", "#{reported}^{commit}").first.strip
      else
        head
      end
    {
      site_version: Discourse::VERSION::STRING,
      server_reported_revision: reported,
      source_revision: revision,
      revision_basis: revision == reported ? "server_reported_revision" : "checkout_head_fallback",
      checkout_revision: head,
      working_tree_changed: working_tree_changed(required: require_working_tree_status),
      public_repository: "https://github.com/discourse/discourse",
      public_permalink_verified: false,
      runtime_snapshot_verified: false,
      note:
        "Committed mode reads the reported revision, not latest main. Working-tree mode reads tracked files currently on disk, which may include unpublished edits. Neither verifies what every running process has loaded. Separately checked-out plugin repositories are not included. Links use the public core repository; unpublished local commits may not exist there.",
    }
  end

  def working_tree_changed(required:)
    git("status", "--porcelain", "--untracked-files=no").first.present?
  rescue Error
    raise if required
  end

  def path(value)
    candidate = Pathname.new(value.to_s)
    raise Error.new(:source_path_unavailable) if candidate.absolute?
    normalized = candidate.cleanpath.to_s
    allowed = FILES.include?(normalized) || ROOTS.any? { |root| normalized.start_with?(root + "/") }
    unless allowed && EXTENSIONS.include?(File.extname(normalized)) && !normalized.include?("\0")
      raise Error.new(:source_path_unavailable)
    end
    normalized
  rescue ArgumentError
    raise Error.new(:source_path_unavailable)
  end

  def read(path, mode, revision)
    if mode == "working_tree"
      git("ls-files", "--error-unmatch", "--", path)
      file = working_tree_file(path)
      raise Error.new(:source_too_large) if file.size > MAX_FILE_BYTES
      content = file.read(MAX_FILE_BYTES + 1)
      return "" if content.nil?

      raise Error.new(:source_too_large) if content.bytesize > MAX_FILE_BYTES
      content.force_encoding(Encoding::UTF_8).scrub
    else
      entry = git("ls-tree", revision, "--", path).first
      raise Error.new(:source_path_unavailable) unless entry.start_with?("100644 ", "100755 ")
      git("show", "#{revision}:#{path}", max_bytes: MAX_FILE_BYTES).first
    end
  rescue Errno::ENOENT, Errno::EACCES, Errno::ELOOP
    raise Error.new(:source_path_unavailable)
  end

  def working_tree_file(path)
    file = Rails.root.join(path)
    raise Error.new(:source_path_unavailable) unless file.file? && !file.symlink?

    root = Rails.root.realpath
    resolved = file.realpath
    raise Error.new(:source_path_unavailable) unless resolved.to_s.start_with?(root.to_s + "/")
    self.path(resolved.relative_path_from(root).to_s)
    file
  rescue Errno::ENOENT, Errno::EACCES, Errno::ELOOP
    raise Error.new(:source_path_unavailable)
  end

  def public_url(revision, path, line)
    encoded_path = path.split("/").map { |segment| URI.encode_uri_component(segment) }.join("/")
    "https://github.com/discourse/discourse/blob/#{revision}/#{encoded_path}#L#{line}"
  end

  def read_page(guardian:, path:, mode: "committed", start_line: 1, max_lines: 150)
    guardian.ensure_is_admin!
    start_line = Discourse::Utils.exact_integer(start_line)
    max_lines = Discourse::Utils.exact_integer(max_lines)
    if !path.is_a?(String) || !path.length.between?(1, 1_000) || MODES.exclude?(mode) ||
         !start_line&.positive? || !max_lines&.between?(1, 400)
      raise Discourse::InvalidParameters
    end

    path = self.path(path)
    source = version(guardian:, require_working_tree_status: false)
    lines = read(path, mode, source[:source_revision]).lines
    selected = start_line <= lines.size ? lines.slice(start_line - 1, max_lines) : []
    content = selected.join
    raise Error.new(:source_too_large) if content.bytesize > MAX_BYTES

    next_line = start_line + selected.size
    {
      source:,
      path:,
      mode:,
      content:,
      start_line:,
      total_lines: lines.size,
      next_line: (next_line if next_line <= lines.size),
      public_url: (public_url(source[:source_revision], path, start_line) if mode == "committed"),
    }
  end

  def search(guardian:, query:, mode: "committed", max_results: 20)
    guardian.ensure_is_admin!
    limit = Discourse::Utils.exact_integer(max_results)
    if !query.is_a?(String) || !query.length.between?(3, 200) || query.match?(/[\0\r\n]/) ||
         !limit&.between?(1, 50) || MODES.exclude?(mode)
      raise Discourse::InvalidParameters
    end

    source = version(guardian:, require_working_tree_status: false)
    command = ["grep", "-n", "-I", "-F", "--no-color", "-e", query]
    command << source[:source_revision] if mode == "committed"
    output, truncated = git(*command, "--", *SEARCH_PATHS, truncate: true, literal_pathspecs: false)
    lines = output.lines
    lines.pop if truncated && !lines.last&.end_with?("\n")
    matches =
      lines.filter_map do |line|
        line = line.delete_prefix("#{source[:source_revision]}:") if mode == "committed"
        path, number, content = line.split(":", 3)
        next unless number&.match?(/\A\d+\z/)

        self.path(path)
        working_tree_file(path) if mode == "working_tree"
        {
          path:,
          line: number.to_i,
          content: content.to_s.chomp.truncate(1000),
          public_url: (public_url(source[:source_revision], path, number) if mode == "committed"),
        }
      rescue Error
        nil
      end

    { source:, mode:, matches: matches.first(limit), truncated: truncated || matches.size > limit }
  end

  private_class_method :git,
                       :kill,
                       :working_tree_changed,
                       :path,
                       :read,
                       :working_tree_file,
                       :public_url
end
