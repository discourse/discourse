# frozen_string_literal: true

require_relative "branch"
require "uri"

class SecurityBackports
  class SkipBackports < StandardError
  end

  class ReleaseChanged < StandardError
  end

  class ChecksPending < StandardError
  end

  REPOSITORY = "discourse/discourse"
  MAIN = "main"
  RELEASE = "release/"
  CHECK = "Backport Readiness"
  SKIP = "skip-automated-backport"
  CLOSED_BY_SKIP = "<!-- Closed by #{SKIP} -->"
  IN_FLIGHT = %w[requested queued pending waiting in_progress]
  BACKPORT = %r{\Abackport/(\d{4}\.\d{1,2})/([1-9]\d*)\z}
  private_constant :BACKPORT,
                   :REPOSITORY,
                   :MAIN,
                   :RELEASE,
                   :CHECK,
                   :SKIP,
                   :CLOSED_BY_SKIP,
                   :IN_FLIGHT

  def initialize
    @payload = JSON.parse(File.read(ENV.fetch("GITHUB_EVENT_PATH")))
    @event = @payload["pull_request"]
    @branch = @event&.dig("head", "ref") || @payload.dig("workflow_run", "head_branch")
    @backport = @branch.to_s.match(BACKPORT) unless @event&.dig("base", "ref") == MAIN
    @errors = []
  end

  def list_sources
    numbers =
      (
        if ENV.fetch("GITHUB_REPOSITORY") == REPOSITORY
          source_numbers.select do |n|
            source = api("pulls/#{n}")
            eligible?(source) && (!release_event? || source["merged"])
          end
        else
          []
        end
      )
    File.write(ENV.fetch("GITHUB_OUTPUT"), "sources=#{JSON.generate(numbers)}\n", mode: "a")
  end

  def run
    return unless ENV.fetch("GITHUB_REPOSITORY") == REPOSITORY
    number = Integer(ENV.fetch("SOURCE"))
    begin
      source = api("pulls/#{number}")
      process(source) if eligible?(source)
    rescue StandardError => e
      @errors << "Source ##{number}: #{e.message}"
      fail_unfinished_check
    end
    raise @errors.join("\n") if @errors.any?
  end

  private

  def api(path, method: "GET", bot: false, paginate: false, **params)
    endpoint = path.start_with?("/") ? path : "repos/#{REPOSITORY}/#{path}"
    args = ["gh", "api", endpoint, "--method", method]
    args.push("--paginate", "--slurp") if paginate
    args.push("--input", "-") if params.any?
    env = bot ? { "GH_TOKEN" => ENV.fetch("GH_PUSH_TOKEN") } : {}
    output, error, status =
      Open3.capture3(env, *args, stdin_data: params.any? ? JSON.generate(params) : "")
    raise "#{method} #{path} failed: #{error}" unless status.success?
    result = JSON.parse(output)
    paginate ? result.flatten(1) : result
  end

  def source_numbers
    if @event&.dig("base", "ref") == MAIN
      return [] unless eligible?(@event)
      [@event.fetch("number")]
    elsif @backport
      [@backport[2].to_i]
    elsif ENV["GITHUB_EVENT_NAME"] == "push"
      pulls = api("pulls?state=open&per_page=100", paginate: true)
      pulls
        .filter_map do |pr|
          next pr.fetch("number") if eligible?(pr)
          managed_source_number(pr)
        end
        .uniq
    elsif release_event?
      pulls = api("pulls?state=open&per_page=100", paginate: true)
      open_numbers = pulls.each_with_object({}) { |pr, set| set[pr.fetch("number")] = true }
      pulls
        .filter_map do |pr|
          number = managed_source_number(pr)
          number if number && !open_numbers[number]
        end
        .uniq
    else
      []
    end
  end

  def release_event?
    !@event && !@backport && @branch.to_s.start_with?(RELEASE)
  end

  def managed_source_number(pr)
    match = pr.dig("head", "ref").to_s.match(BACKPORT)
    return unless match
    version, number = match.captures
    number.to_i if managed?(pr: pr, version: version, number: number)
  end

  def eligible?(pr)
    !pr["draft"] && pr.dig("user", "login") == "tgxworld" &&
      pr.fetch("title").start_with?("SECURITY:") && pr.dig("base", "ref") == MAIN &&
      pr.dig("head", "repo", "full_name") == REPOSITORY
  end

  def versions
    @versions ||=
      begin
        versions =
          JSON
            .parse(File.read("versions.json"))
            .select { |_, v| v["supported"] == true && v["released"] == true }
            .keys
        if versions.empty? || versions.any? { |v| !/\A\d{4}\.\d{1,2}\z/.match?(v) }
          raise "Invalid release list"
        end
        versions
      end
  end

  def tip(branch)
    api("git/ref/heads/#{branch}").fetch("object").fetch("sha")
  end

  def bot_login
    @bot_login ||= api("/user", bot: true).fetch("login")
  end

  def skip?(pr)
    pr.fetch("labels", []).any? { |label| label.fetch("name").casecmp?(SKIP) }
  end

  def check_label!
    raise SkipBackports if skip?(api("pulls/#{@number}"))
  end

  def report_closing
    report(
      title: "Closing backports",
      summary: "Closing drafts for the `#{SKIP}` label.",
      pending: true,
    )
  end

  def skip_backports(already_skipped: false)
    report_closing if !@source["merged"] && @check && !already_skipped
    published = Array(@recovery).filter_map { |entry| verify_published(entry) }
    pulls = api("pulls?state=open&per_page=100", paginate: true)
    pulls.each do |pr|
      match = pr.dig("head", "ref").to_s.match(BACKPORT)
      next unless match && match[2] == @number.to_s
      next unless pr["draft"] || @recovery&.any? { |entry| entry["number"] == pr["number"] }
      next unless versions.include?(match[1]) && managed?(pr: pr, version: match[1])
      branch =
        BackportBranch.new(
          branch: pr.dig("head", "ref"),
          release: tip(pr.dig("base", "ref")),
          source: @sha,
        )
      next unless branch.generated?(pr.dig("head", "sha"))
      if already_skipped
        report_closing
        already_skipped = false
      end
      api(
        "pulls/#{pr.fetch("number")}",
        method: "PATCH",
        bot: true,
        state: "closed",
        body: "#{pr["body"]}\n\n#{CLOSED_BY_SKIP}",
      )
    end
    unless @source["merged"] || skip?(api("pulls/#{@number}"))
      return(
        report(
          title: "Backports need verification",
          summary: "The `#{SKIP}` label was removed. Wait for the next readiness check.",
          pending: true,
        )
      )
    end
    return if already_skipped
    summary = "The `#{SKIP}` label disables automatic backports."
    summary += " Already published to #{published.join(", ")}." if published.any?
    report(
      title:
        published.empty? ? "Backports skipped by label" : "Remaining backports skipped by label",
      summary: summary,
      skipped: @source["merged"] ? "merged" : "open",
    )
  rescue StandardError
    raise if already_skipped
    report(
      title: "Could not skip backports",
      summary:
        (
          if @source["merged"]
            "Rerun the Security Backports job triggered when source PR ##{@number} closed to finish skipping backports."
          else
            "Rerun the job to close remaining drafts."
          end
        ),
      skipped: "failed",
    )
    raise
  end

  def process(source)
    @source = source
    @number = source.fetch("number")
    @sha = source.fetch("head").fetch("sha")
    @id = "security-backports-#{@number}"
    merge_event = @payload["action"] == "closed" && @event&.fetch("number") == @number
    return unless source["state"] == "open" || source["merged"]

    @check = check_runs("all").max_by { |c| c.fetch("id") }
    @hidden = @check && check_runs("latest").none? { |c| c["id"] == @check["id"] }
    @before = nil
    @recovery = nil
    @mismatches = {}
    saved = @check&.dig("output", "text")
    state = JSON.parse(saved) unless saved.to_s.empty?
    skipped = state.is_a?(Hash) && state["skipped"]
    if source["merged"]
      return if state.is_a?(Hash) && (state["published"] || skipped == "merged")
      @before = state["before"] if state.is_a?(Hash)
      if state.is_a?(Hash) && state["mismatches"]
        return unless state["recover"] || state["closing"]
        @mismatches = state.fetch("mismatches")
      end
      if state.is_a?(Hash) && state["closing"]
        @recovery = state["closing"]
        return skip_backports
      end
      @recovery = state["recover"] if state.is_a?(Hash)
      return skip_backports if (merge_event && skip?(@event)) || skip?(source)
      unless @recovery
        if skipped
          return unless merge_event
          report(
            title: "Backports were not verified",
            summary:
              "The source merged before backports passed after removing `#{SKIP}`. Backport manually.",
          )
          raise "Missing passing readiness check"
        end
        if state.is_a?(Hash) && state["rechecking"]
          @recovery = state.fetch("rechecking")
        elsif state.is_a?(Array) && @check&.fetch("conclusion") == "success"
          @recovery = state
        elsif @check&.fetch("status") == "in_progress"
          @recovery = []
        else
          return unless merge_event
          raise "Missing passing readiness check"
        end
        report(
          title: "Publishing backports",
          summary: "Verifying the merged source and release revisions.",
          pending: true,
        )
      end
      @before ||= previous_main if source.fetch("merge_commit_sha") == @sha
    elsif skipped == "open" && skip?(source)
      return skip_backports(already_skipped: true)
    elsif @check&.fetch("conclusion") == "success" || state.is_a?(Hash) && state["rechecking"]
      approved = state.is_a?(Hash) ? state["rechecking"] : state
      if @check&.fetch("conclusion") == "success"
        report(
          title: "Rechecking backports",
          summary: "Checking current revisions.",
          rechecking: approved,
          pending: true,
        )
      end
      current = api("pulls/#{@number}")
      return unless eligible?(current) && current.dig("head", "sha") == @sha
      return unless current["state"] == "open"
      return skip_backports if skip?(current)
    elsif skip?(source)
      return skip_backports
    end
    check_backports(approved: approved)
  rescue ReleaseChanged
    check_backports
  end

  def check_runs(filter)
    api(
      "commits/#{@sha}/check-runs?check_name=#{URI.encode_www_form_component(CHECK)}&filter=#{filter}&per_page=100",
      paginate: true,
    )
      .flat_map { |page| page.fetch("check_runs") }
      .select { |c| c.dig("app", "slug") == "github-actions" && c["external_id"] == @id }
  end

  def previous_main
    events =
      api("activity?ref=main&per_page=100").select do |event|
        event["ref"] == "refs/heads/main" && event["after"] == @sha
      end
    event = events.first
    if events.one? && %w[push pr_merge].include?(event["activity_type"]) &&
         event["before"].to_s.match?(/\A[0-9a-f]{40}\z/) && event["before"] != @sha &&
         event["before"] != "0" * 40
      return event.fetch("before")
    end
    raise "Missing or ambiguous main update for #{@sha}"
  rescue StandardError
    report(
      title: "Cannot verify the fast forward",
      summary:
        "Rerun the job once the main push appears in repository activity. If it remains unclear, verify the source diff manually.",
    )
    raise
  end

  def check_backports(approved: nil)
    @results = []
    @waiting = 0
    retired = verified_retired_backports
    plan =
      versions.filter_map do |version|
        @recovery ? rebuild(version) : verify(version)
      rescue SkipBackports
        return skip_backports
      rescue StandardError => e
        @errors << "##{@number} #{version}: #{e.message}"
        @results << "#{version} failed. See the Security Backports job log."
        nil
      end
    if @recovery && plan.size == versions.size
      @recovery = plan + retired
      return publish_backports(plan, summary: @results.join("\n\n"))
    end
    report(
      title: "#{plan.size} of #{versions.size} backports ready",
      summary: @results.join("\n\n"),
      plan: plan,
      rechecking: approved,
      pending: plan.size + @waiting == versions.size,
    )
  end

  def report(title:, summary:, plan: nil, rechecking: nil, skipped: nil, pending: false)
    ready = plan && plan.size == versions.size
    state = ready ? plan : @recovery && { recover: @recovery }
    state[:before] = @before if @before && @recovery && !ready
    state = { rechecking: rechecking } if rechecking && !ready
    if skipped
      state = { skipped: skipped }
      ready = skipped != "failed"
      state[:closing] = @recovery || [] if !ready && @source["merged"]
    end
    if @mismatches.any?
      state = ready && !skipped ? {} : state || {}
      state[:mismatches] = @mismatches
      title = "Published backports need investigation" if ready
      summary = [*@mismatches.values, summary].join("\n\n")
      ready = false
      pending = false
    end
    state = { published: plan } if ready && @recovery && !skipped
    text = state ? JSON.generate(state) : ""
    in_progress = pending && !ready
    result = { name: CHECK, output: { title: title, summary: summary, text: text } }
    if in_progress
      result[:status] = "in_progress"
    else
      result.merge!(status: "completed", conclusion: ready ? "success" : "failure")
    end
    if @check && !@hidden && !(in_progress && @check["status"] == "completed")
      @check = api("check-runs/#{@check.fetch("id")}", method: "PATCH", **result)
    else
      @check = api("check-runs", method: "POST", head_sha: @sha, external_id: @id, **result)
      @hidden = false
    end
  end

  def fail_unfinished_check
    return unless @check&.fetch("status") == "in_progress"
    api(
      "check-runs/#{@check.fetch("id")}",
      method: "PATCH",
      status: "completed",
      conclusion: "failure",
    )
  rescue StandardError => e
    @errors << "Source ##{@number}: #{e.message}"
  end

  def managed?(pr:, version:, number: @number)
    pr.dig("user", "login") == bot_login && pr.dig("head", "repo", "full_name") == REPOSITORY &&
      pr.dig("head", "ref") == "backport/#{version}/#{number}" &&
      pr.dig("base", "ref") == "#{RELEASE}#{version}"
  end

  def synchronize(branch:, pr:, version:, head:, base:, main:, approved: nil, current_release: true)
    branch.synchronize(
      main: main,
      previous: pr&.dig("head", "sha"),
      approved: approved,
      current_release: current_release,
    ) { check_label! }
    title = "#{@source.fetch("title")} [backport #{version}]"
    body =
      "Backport of ##{@number} to #{base}.\n\n---\n\n#{@source["body"].to_s.gsub(CLOSED_BY_SKIP, "")}"
    if !pr
      check_label!
      api(
        "pulls",
        method: "POST",
        bot: true,
        head: head,
        base: base,
        title: title,
        body: body,
        draft: true,
      )
    elsif pr["title"] != title || pr["body"].to_s.strip != body.strip
      api("pulls/#{pr.fetch("number")}", method: "PATCH", bot: true, title: title, body: body)
    else
      api("pulls/#{pr.fetch("number")}")
    end
  end

  def verify(version)
    base = "#{RELEASE}#{version}"
    head = "backport/#{version}/#{@number}"
    release = tip(base)
    branch = BackportBranch.new(branch: head, release: release, source: @sha)
    main =
      if @recovery
        branch.main_before_merge(@source.fetch("merge_commit_sha"), before: @before)
      else
        tip(MAIN)
      end
    return included_release(version, release) unless main
    query =
      URI.encode_www_form(base: base, head: "#{REPOSITORY.split("/").first}:#{head}", state: "all")
    existing = api("pulls?#{query}", paginate: true)
    pr = existing.find { |p| p["state"] == "open" }
    if !pr && !@recovery
      closed =
        existing.find do |p|
          p["state"] == "closed" && p["body"].to_s.rstrip.end_with?(CLOSED_BY_SKIP) &&
            managed?(pr: p, version: version)
        end
      if closed && closed["draft"] && branch.generated?(closed.dig("head", "sha"))
        check_label!
        pr =
          api(
            "pulls/#{closed.fetch("number")}",
            method: "PATCH",
            bot: true,
            state: "open",
            body: closed.fetch("body").rstrip.delete_suffix(CLOSED_BY_SKIP).rstrip,
          )
      end
    end
    if existing.any? && (!pr || !managed?(pr: pr, version: version))
      raise "Expected an open bot backport"
    end

    pr =
      synchronize(
        branch: branch,
        pr: pr,
        version: version,
        head: head,
        base: base,
        main: main,
        current_release: !@recovery.nil?,
      )
    raise "Missing bot backport" unless pr && managed?(pr: pr, version: version)
    verify_revision(pr: pr, branch: branch, version: version, release: release)
  end

  def included_release(version, release)
    @results << "#{version} already contains the source merge"
    { "version" => version, "included" => release }
  end

  def rebuild(version)
    entry = @recovery.find { |item| item.fetch("version") == version }
    return verify(version) if !entry || entry["included"]
    pr = api("pulls/#{entry.fetch("number")}")
    raise "Unexpected backport" unless managed?(pr: pr, version: version)
    if pr["merged"]
      candidate(entry)
      @results << "#{version} already merged"
      return entry
    end
    base = pr.dig("base", "ref")
    head = pr.dig("head", "ref")
    release = tip(base)
    branch = BackportBranch.new(branch: head, release: release, source: @sha)
    main = branch.main_before_merge(@source.fetch("merge_commit_sha"), before: @before)
    return included_release(version, release) unless main
    raise "Closed backport" unless pr["state"] == "open"
    pr =
      synchronize(
        branch: branch,
        pr: pr,
        version: version,
        head: head,
        base: base,
        main: main,
        approved: entry.fetch("head"),
      )
    verify_revision(pr: pr, branch: branch, version: version, release: release)
  end

  def verify_revision(pr:, branch:, version:, release:)
    number = pr.fetch("number")
    revision = pr.fetch("head").fetch("sha")
    label = "[#{version} · ##{number}](#{pr.fetch("html_url")})"
    current_release = !@recovery.nil?
    required_release = current_release ? release : nil
    return wait_for_change(label) if moved?(pr: pr, release: required_release)
    problem = branch.problem(revision, current_release: current_release)
    if problem
      @results << "#{label} #{problem}. Check out the backport with \`gh pr checkout #{number}\`."
      return
    end
    blocking = blocking_workflows(pr: pr, release: required_release)
    if blocking.any?
      @waiting += 1 if waiting_on_ci?(blocking)
      statuses =
        blocking.map do |name, run|
          status = run && (run["conclusion"] || run["status"])
          "#{name} #{status&.tr("_", " ") || "pending"}"
        end
      @results << "#{label} · #{statuses.join(", ")}"
      return
    end
    return wait_for_change(label) if moved?(pr: pr, release: required_release)
    tree = api("git/commits/#{revision}").fetch("tree").fetch("sha")
    @results << "#{label} passed"
    {
      "number" => number,
      "version" => version,
      "head" => revision,
      "base" => release,
      "tree" => tree,
    }
  end

  def moved?(pr:, release: nil)
    tip(pr.dig("head", "ref")) != pr.dig("head", "sha") ||
      (release && tip(pr.dig("base", "ref")) != release)
  end

  def wait_for_change(label)
    @waiting += 1
    @results << "#{label} changed during verification"
    nil
  end

  def blocking_workflows(pr:, release: nil)
    sha = pr.dig("head", "sha")
    runs =
      api("actions/runs?head_sha=#{sha}&event=pull_request&per_page=100").fetch("workflow_runs")
    %w[tests linting].each_with_object({}) do |name, blocking|
      run =
        runs.find do |r|
          r["path"] == ".github/workflows/#{name}.yml" &&
            r["head_branch"] == pr.dig("head", "ref") &&
            r
              .fetch("pull_requests")
              .any? do |p|
                p["number"] == pr["number"] && (!release || p.dig("base", "sha") == release)
              end
        end
      next if run && run["status"] == "completed" && run["conclusion"] == "success"
      blocking[name.capitalize] = run
    end
  end

  def waiting_on_ci?(blocking)
    blocking.values.all? do |run|
      run.nil? || IN_FLIGHT.include?(run["status"]) || run["conclusion"] == "cancelled"
    end
  end

  def publish_backports(plan, summary:)
    report(title: "Publishing backports", summary: summary, pending: true)
    raise ReleaseChanged unless plan.map { |entry| entry.fetch("version") }.sort == versions.sort
    plan.each { |entry| candidate(entry) }
    plan.each do |entry|
      pr = candidate(entry)
      next unless pr
      if pr["draft"]
        check_label!
        result =
          api(
            "/graphql",
            method: "POST",
            bot: true,
            query:
              "mutation($id:ID!){markPullRequestReadyForReview(input:{pullRequestId:$id}){pullRequest{isDraft}}}",
            variables: {
              id: pr.fetch("node_id"),
            },
          )
        unless result.dig("data", "markPullRequestReadyForReview", "pullRequest", "isDraft") ==
                 false
          raise "Could not mark backport ready"
        end
        next unless candidate(entry)
      end
      check_label!
      merge =
        api(
          "pulls/#{entry.fetch("number")}/merge",
          method: "PUT",
          bot: true,
          sha: entry.fetch("head"),
          merge_method: "squash",
          commit_title: "#{pr.fetch("title")} (##{entry.fetch("number")})",
          commit_message: pr["body"].to_s,
        )
      raise "Backport merge failed" unless merge["merged"]
      verify_tree(entry: entry, sha: merge.fetch("sha"))
    end
    report(
      title: "#{plan.size} of #{versions.size} backports published",
      summary: summary,
      plan: plan,
    )
  rescue SkipBackports
    skip_backports
  rescue ChecksPending
    report(
      title: "Waiting for backport CI",
      summary: "Publication resumes when backport Tests and Linting pass.",
      pending: true,
    )
  rescue ReleaseChanged
    message =
      "The release changed during publication. The next release event will retry outstanding backports."
    report(title: "Release changed", summary: message, pending: true)
    raise ReleaseChanged, message
  rescue StandardError
    publication_failed
  end

  def verified_retired_backports
    Array(@recovery).select do |entry|
      next if versions.include?(entry.fetch("version"))
      verify_published(entry)
    end
  rescue StandardError
    publication_failed
  end

  def publication_failed
    report(
      title: "Backport publication failed",
      summary:
        "Rerun the Security Backports job triggered when source PR ##{@number} closed to verify published backports and retry the rest.",
    )
    raise
  end

  def candidate(entry)
    if entry["included"]
      unless tip("#{RELEASE}#{entry.fetch("version")}") == entry.fetch("included")
        raise ReleaseChanged
      end
      return
    end
    pr = api("pulls/#{entry.fetch("number")}")
    unless managed?(pr: pr, version: entry.fetch("version")) &&
             pr.dig("head", "sha") == entry.fetch("head")
      raise "Unexpected backport revision or target"
    end
    if pr["merged"]
      verify_tree(entry: entry, sha: pr.fetch("merge_commit_sha"))
      return
    end
    raise "Closed backport" unless pr["state"] == "open"
    blocking = blocking_workflows(pr: pr, release: entry.fetch("base"))
    raise ReleaseChanged unless tip(pr.dig("base", "ref")) == entry.fetch("base")
    raise ChecksPending if blocking.any? && waiting_on_ci?(blocking)
    raise "Backport checks changed" if blocking.any?
    pr
  end

  def verify_published(entry)
    number = entry["number"]
    return unless number
    pr = api("pulls/#{number}")
    return unless pr["merged"]
    verify_tree(entry: entry, sha: pr.fetch("merge_commit_sha"))
    "#{entry.fetch("version")} (##{number})"
  end

  def verify_tree(entry:, sha:)
    tree = api("git/commits/#{sha}").fetch("tree").fetch("sha")
    version = entry.fetch("version")
    return if tree == entry.fetch("tree") || @mismatches.key?(version)

    message =
      "#{version} (##{entry.fetch("number")}) merged as `#{sha}` with different files than CI tested. Inspect the published commit."
    @mismatches[version] = message
    @errors << "Source ##{@number}: #{message}"
  end
end

if $PROGRAM_NAME == __FILE__
  ARGV.first == "sources" ? SecurityBackports.new.list_sources : SecurityBackports.new.run
end
