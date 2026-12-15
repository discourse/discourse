# frozen_string_literal: true

require "json"
require "open3"

class BackportBranch
  def initialize(branch:, release:, source:)
    @ref = "refs/heads/#{branch}"
    @release = release
    @source = source
  end

  def synchronize(main:, previous:)
    head = previous || git("ls-remote", "origin", @ref).split.first
    fetch(main, @source, @release, head)
    old = record(head) if head
    validate_orphan!(head: head, old: old) if head && !previous
    return if old && current?(old)

    base = git("merge-base", main, @source)
    tree, initial_conflicts = merge(base: base, target: @release, source: @source)
    tracked = initial_conflicts
    parents = ["-p", head || @release]
    if old
      generated = git("commit-tree", tree, "-p", @release, "-m", "Apply the current source diff")
      parents.push("-p", generated)
      original = old.fetch("initial") ? old.fetch("sha") : "#{old.fetch("sha")}^2"
      tree, collisions = merge(base: original, target: head, source: generated)
      tracked = initial_conflicts | collisions | old.fetch("inputs").keys | old.fetch("conflicts")
    end

    inputs = conflict_inputs(paths: tracked, base: base)
    conflicts = initial_conflicts
    if old
      pending = unresolved(record: old, head: head)
      conflicts =
        tracked.select do |path|
          next true if collisions.include?(path)
          next pending.include?(path) if inputs[path] == old.fetch("inputs")[path]
          next true if initial_conflicts.include?(path)
          fresh = file_at(revision: generated, path: path)
          fresh != file_at(revision: tree, path: path) ||
            (pending.include?(path) && fresh != file_at(revision: @release, path: path))
        end
    end

    metadata =
      JSON.generate(
        release: @release,
        base: base,
        initial: !old,
        conflicts: conflicts,
        inputs: inputs,
      )
    commit = git("commit-tree", tree, *parents, "-m", "Backport source: #{@source}", "-m", metadata)
    git("push", "origin", "#{commit}:#{@ref}")
    nil
  end

  def problem(head)
    fetch(@release, head)
    latest = record(head)
    unless current?(latest) && git("merge-base", @release, head) == @release
      return "needs the current source and release"
    end

    paths = unresolved(record: latest, head: head)
    markers =
      git("diff", "--no-color", "--unified=0", @release, head).b.match?(/^\+(?:<{7} |>{7} )/)
    separators = latest.fetch("inputs").keys | latest.fetch("conflicts")
    if separators.any?
      diff =
        git(
          "--literal-pathspecs",
          "diff",
          "--no-color",
          "--unified=0",
          @release,
          head,
          "--",
          *separators,
        )
      markers ||= diff.b.match?(/^\+={7}\r?$/)
    end
    return "contains conflict markers" if markers
    return if paths.empty?

    "needs a decision for #{paths.join(", ")}. To keep the current files, run " +
      %Q(\`git commit --allow-empty -m 'Resolve backport conflicts: #{latest.fetch("sha")}'\`)
  end

  private

  def git(*args)
    output, error, status = Open3.capture3("git", *args)
    raise "git #{args.first} failed: #{error}" unless status.success?
    output.chomp
  end

  def fetch(*revisions)
    options = git("rev-parse", "--is-shallow-repository") == "true" ? ["--unshallow"] : []
    git("fetch", "--no-tags", *options, "origin", *revisions.compact.uniq)
  end

  def merge(base:, target:, source:)
    git("update-ref", "refs/backport/target", target)
    git("update-ref", "refs/backport/source", source)
    output, error, status =
      Open3.capture3(
        "git",
        "merge-tree",
        "--write-tree",
        "--name-only",
        "-z",
        "--merge-base=#{base}",
        "refs/backport/target",
        "refs/backport/source",
      )
    tree, *paths = output.partition("\0\0").first.split("\0")
    conflicted = status.exitstatus == 1 && paths.any?
    raise "Could not merge backport: #{error}" unless status.success? || conflicted
    raise "Missing merge tree" unless tree&.match?(/\A[a-f0-9]{40}\z/)
    [tree, paths]
  end

  def record(head)
    history = git("log", "--topo-order", "--format=%H %s", "#{@release}..#{head}")
    match = history.match(/^([a-f0-9]{40}) Backport source: ([a-f0-9]{40})$/)
    raise "Unmanaged backport branch" unless match
    JSON.parse(git("show", "-s", "--format=%b", match[1])).merge(
      "sha" => match[1],
      "source" => match[2],
    )
  end

  def current?(record)
    record.fetch("source") == @source && record.fetch("release") == @release
  end

  def validate_orphan!(head:, old:)
    unless old["initial"] && old["sha"] == head && git("rev-parse", "#{head}^@") == old["release"]
      raise "Unexpected existing branch"
    end
    revisions = old.values_at("source", "base", "release")
    unless revisions.all? { |sha| /\A[a-f0-9]{40}\z/.match?(sha) }
      raise "Invalid backport revisions"
    end
    fetch(*revisions)
    tree, paths = merge(base: old["base"], target: old["release"], source: old["source"])
    unless tree == git("rev-parse", "#{head}^{tree}") && paths == old["conflicts"]
      raise "Unexpected existing tree"
    end
  end

  def conflict_inputs(paths:, base:)
    return {} if paths.empty?

    release_names = renames(base: base, revision: @release)
    source_names = renames(base: base, revision: @source)
    paths.to_h do |path|
      original = release_names.key(path) || source_names.key(path) || path
      files = [
        file_at(revision: base, path: original),
        file_at(revision: @release, path: release_names.fetch(original, original)),
        file_at(revision: @source, path: source_names.fetch(original, original)),
      ]
      files << @source if files[0].empty? && files[2].empty?
      files << @release if files[0].empty? && files[1].empty?
      [path, files]
    end
  end

  def renames(base:, revision:)
    git("diff", "--name-status", "--find-renames", "--diff-filter=R", "-z", base, revision)
      .split("\0")
      .each_slice(3)
      .to_h { |_, previous, current| [previous, current] }
  end

  def file_at(revision:, path:)
    git("--literal-pathspecs", "ls-tree", revision, "--", path)
  end

  def unresolved(record:, head:)
    sha = record.fetch("sha")
    subjects = git("log", "--ancestry-path", "--format=%s", "#{sha}..#{head}")
    return [] if subjects.lines(chomp: true).include?("Resolve backport conflicts: #{sha}")
    record
      .fetch("conflicts")
      .select { |path| file_at(revision: sha, path: path) == file_at(revision: head, path: path) }
  end
end
