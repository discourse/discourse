# frozen_string_literal: true

require "json"
require "open3"

class BackportBranch
  def initialize(branch:, release:, source:)
    @ref = "refs/heads/#{branch}"
    @release = release
    @source = source
  end

  def main_before_merge(merge, before:)
    fetch(merge, @release)
    return if git("merge-base", merge, @release) == merge
    if merge == @source
      raise "Invalid previous main revision" unless git("merge-base", before, merge) == before
      return before
    end
    git("rev-parse", "#{merge}^1")
  end

  def synchronize(previous:, main:, approved: nil, current_release: true)
    head = previous || git("ls-remote", "origin", @ref).split.first
    fetch(main, @source, @release, head)
    old = record(head) if head
    validate_orphan!(head: head, old: old) if head && !previous
    if approved
      raise "Backport history changed" unless git("merge-base", approved, head) == approved
      checked = record(approved)
      raise "Unexpected source revision" unless checked.fetch("source") == @source
    end
    base = git("merge-base", main, @source)
    raise "Source already merged into main" if base == @source
    return if old && current?(old, current_release: current_release) && old.fetch("base") == base

    tree, stages = merge(base: base, target: @release, source: @source)
    inputs = stages.dup
    conflicts = stages.keys
    confirmations = []
    deletions = []
    manual = []
    parents = ["-p", head || @release]
    if old
      generated = git("commit-tree", tree, "-p", @release, "-m", "Apply the current source diff")
      parents.push("-p", generated)
      original = old.fetch("initial") ? old.fetch("sha") : "#{old.fetch("sha")}^2"
      tree, collisions = merge(base: original, target: head, source: generated)
      tracked = conflicts | collisions.keys | old.fetch("inputs").keys
      tracked.each do |path|
        inputs[path] ||= [
          file_at(revision: generated, path: path),
          file_at(revision: @release, path: path),
        ]
      end
      pending, previous_confirmations = unresolved(record: old, head: head)
      confirmations =
        previous_confirmations | collisions.keys |
          tracked.select { |path| inputs[path] != old.fetch("inputs")[path] }
      manual = collisions.keys | (pending & old.fetch("manual", []))
      conflicts =
        tracked.select do |path|
          next true if manual.include?(path)
          next pending.include?(path) if inputs[path] == old.fetch("inputs")[path]
          next true if stages.key?(path)
          fresh = file_at(revision: generated, path: path)
          if fresh != file_at(revision: tree, path: path)
            manual << path
            next true
          end
          pending.include?(path) && fresh != file_at(revision: @release, path: path)
        end
      confirmations.select! do |path|
        conflicts.include?(path) ||
          (
            (pending.include?(path) || previous_confirmations.include?(path)) &&
              file_at(revision: old.fetch("sha"), path: path) == file_at(revision: tree, path: path)
          )
      end
      deletions =
        (confirmations - conflicts).select do |path|
          old.fetch("deletions", []).include?(path) ||
            old
              .fetch("inputs")
              .fetch(path, [])
              .filter_map { |stage| stage[/\A\d+ [a-f0-9]{40} ([123])\z/, 1] } == %w[1 2]
        end
    end

    metadata =
      JSON.generate(
        release: @release,
        base: base,
        initial: !old,
        conflicts: conflicts,
        confirmations: confirmations,
        deletions: deletions,
        manual: manual,
        inputs: inputs,
      )
    commit = git("commit-tree", tree, *parents, "-m", "Backport source: #{@source}", "-m", metadata)
    yield if block_given?
    git("push", "origin", "#{commit}:#{@ref}")
    nil
  end

  def generated?(head)
    fetch(@release, head)
    !record(head, required: false).nil?
  end

  def problem(head, current_release: true)
    fetch(@release, head)
    latest = record(head)
    target = current_release ? @release : latest.fetch("release")
    unless current?(latest, current_release: current_release) &&
             git("merge-base", target, head) == target
      return "needs the current source and release"
    end

    paths, confirmations = unresolved(record: latest, head: head)
    markers = git("diff", "--no-color", "--unified=0", target, head).b.match?(/^\+(?:<{7} |>{7} )/)
    separators = latest.fetch("inputs").keys | latest.fetch("conflicts")
    if separators.any?
      diff =
        git(
          "--literal-pathspecs",
          "diff",
          "--no-color",
          "--unified=0",
          target,
          head,
          "--",
          *separators,
        )
      markers ||= diff.b.match?(/^\+={7}\r?$/)
    end
    return if !markers && paths.empty?

    message = markers ? "contains conflict markers" : ""
    message += " and " if markers && paths.any?
    message += "needs a decision for #{paths.join(", ")}" if paths.any?
    return message if markers && (confirmations.empty? || paths.empty?)

    message += ". Resolve the markers and stage your changes" if markers
    message + ". Review every listed path, including deletions. Confirm all listed paths with " +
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
        "-z",
        "--merge-base=#{base}",
        "refs/backport/target",
        "refs/backport/source",
      )
    header, _, messages = output.partition("\0\0")
    tree, *entries = header.split("\0")
    conflicted = status.exitstatus == 1 && entries.any?
    raise "Could not merge backport: #{error}" unless status.success? || conflicted
    raise "Missing merge tree" unless tree&.match?(/\A[a-f0-9]{40}\z/)
    stages = {}
    entries.each do |entry|
      stage, _, path = entry.partition("\t")
      raise "Missing conflict path" if path.empty?
      (stages[path] ||= []) << stage
    end
    fields = messages.split("\0")
    until fields.empty?
      paths = fields.shift(Integer(fields.shift))
      fields.shift(2)
      next if paths.size < 2

      versions =
        paths.flat_map do |path|
          [base, target, source].map { |revision| file_at(revision: revision, path: path) }
        end
      paths.each { |path| stages[path]&.concat(versions) }
    end
    [tree, stages]
  end

  def record(head, required: true)
    history = git("log", "--topo-order", "--format=%H %s", "#{@release}..#{head}")
    match = history.match(/^([a-f0-9]{40}) Backport source: ([a-f0-9]{40})$/)
    return if !match && !required
    raise "Unmanaged backport branch" unless match
    data = JSON.parse(git("show", "-s", "--format=%b", match[1]))
    return if !required && !data.is_a?(Hash)
    data.merge("sha" => match[1], "source" => match[2])
  rescue JSON::ParserError
    raise if required
    nil
  end

  def current?(record, current_release: true)
    return false unless record.fetch("source") == @source && record.fetch("base") != @source
    release = record.fetch("release")
    return release == @release if current_release

    /\A[a-f0-9]{40}\z/.match?(release) && git("merge-base", release, @release) == release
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
    tree, stages = merge(base: old["base"], target: old["release"], source: old["source"])
    unless tree == git("rev-parse", "#{head}^{tree}") && stages.keys == old["conflicts"] &&
             stages == old["inputs"]
      raise "Unexpected existing tree"
    end
  end

  def file_at(revision:, path:)
    git("--literal-pathspecs", "ls-tree", revision, "--", path)
  end

  def unresolved(record:, head:)
    sha = record.fetch("sha")
    subjects = git("log", "--ancestry-path", "--format=%s", "#{sha}..#{head}")
    return [], [] if subjects.lines(chomp: true).include?("Resolve backport conflicts: #{sha}")
    conflicts = record.fetch("conflicts")
    confirmations = record.fetch("confirmations", [])
    pending =
      (conflicts | confirmations).select do |path|
        file = file_at(revision: head, path: path)
        if !file.empty? && record.fetch("deletions", []).include?(path)
          range = "#{sha}..#{head}"
          if git("rev-list", "--count", range) ==
               git("rev-list", "--count", "--ancestry-path", range)
            next false
          end
        end
        changed = file_at(revision: sha, path: path) != file
        changed ? confirmations.include?(path) : conflicts.include?(path)
      end
    [pending, confirmations]
  end
end
